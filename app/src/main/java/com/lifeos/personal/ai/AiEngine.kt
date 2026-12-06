package com.lifeos.personal.ai

import android.content.Context
import com.lifeos.personal.data.prefs.AppSettings
import com.lifeos.personal.data.prefs.DataCategory
import com.lifeos.personal.data.prefs.SettingsStore
import com.lifeos.personal.security.KeyManager
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.time.YearMonth
import java.util.concurrent.TimeUnit

data class AiResult(
    val text: String,
    val provider: AiProvider,
    /** Не пусто, если пришлось переключиться на локальный алгоритм — показывается пользователю. */
    val notice: String = "",
    val memorySuggestions: List<String> = emptyList(),
)

/**
 * Универсальный AI Engine. Ключи разработчика в APK отсутствуют: используется только
 * персональный ключ пользователя, зашифрованный мастер-ключом Android Keystore.
 */
class AiEngine(private val context: Context, private val settings: SettingsStore) {

    private val http = OkHttpClient.Builder()
        .connectTimeout(20, TimeUnit.SECONDS)
        .readTimeout(90, TimeUnit.SECONDS)
        .writeTimeout(30, TimeUnit.SECONDS)
        .build()

    fun provider(s: AppSettings): AiProvider = AiProvider.entries.firstOrNull { it.name == s.aiProvider } ?: AiProvider.LOCAL

    /** Категории, которые реально можно отправить с учётом бесплатного тарифа и согласий. */
    fun effectiveCategories(s: AppSettings): Set<DataCategory> {
        val base = s.allowedCategories
        return if (s.freeTier && !s.sensitiveOnFreeTierConsent) base.filter { !it.sensitive }.toSet() else base
    }

    fun estimatedSpendEur(s: AppSettings): Double = s.tokensThisMonth / 1_000_000.0 * s.pricePerMTokensEur

    fun keyName(p: AiProvider) = "ai_key_${p.name}"

    /** Проверка, можно ли сейчас обращаться к облаку. Возвращает причину отказа или null. */
    fun cloudBlockReason(s: AppSettings, p: AiProvider): String? {
        if (!p.cloud) return null
        if (!s.cloudConsent) return "нет согласия на облачную обработку (Настройки → ИИ)"
        if (p.needsKey && KeyManager.getSecret(context, keyName(p)).isNullOrBlank()) return "не задан API-ключ"
        if (p == AiProvider.COMPATIBLE && !AiProtocol.isAllowedBaseUrl(s.aiBaseUrl)) return "адрес модели не задан или небезопасен (http разрешён только в домашней сети)"
        val month = YearMonth.now().toString()
        if (s.monthlyBudgetEur > 0 && s.usageMonth == month && estimatedSpendEur(s) >= s.monthlyBudgetEur)
            return "достигнут месячный лимит расходов (%.2f €)".format(s.monthlyBudgetEur)
        return null
    }

    /**
     * Отправляет запрос выбранному провайдеру. При любой ошибке возвращает null и причину —
     * вызывающая сторона показывает ответ локального алгоритма и уведомление.
     */
    suspend fun complete(system: String, messages: List<AiMessage>): Pair<AiReply?, String> = withContext(Dispatchers.IO) {
        val s = settings.current()
        val p = provider(s)
        if (p == AiProvider.LOCAL) return@withContext null to ""
        cloudBlockReason(s, p)?.let { return@withContext null to it }
        val model = s.aiModel.ifBlank { p.defaultModel }
        val key = KeyManager.getSecret(context, keyName(p)).orEmpty()
        val json = "application/json".toMediaType()
        try {
            val req = when (p) {
                AiProvider.ANTHROPIC -> Request.Builder().url("https://api.anthropic.com/v1/messages")
                    .header("x-api-key", key).header("anthropic-version", "2023-06-01")
                    .post(AiProtocol.anthropicBody(model, system, messages).toRequestBody(json)).build()
                AiProvider.OPENAI -> Request.Builder().url("https://api.openai.com/v1/chat/completions")
                    .header("Authorization", "Bearer $key")
                    .post(AiProtocol.openAiBody(model, system, messages).toRequestBody(json)).build()
                AiProvider.GEMINI -> Request.Builder()
                    .url("https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent")
                    .header("x-goog-api-key", key)
                    .post(AiProtocol.geminiBody(system, messages).toRequestBody(json)).build()
                AiProvider.COMPATIBLE -> {
                    val b = Request.Builder().url(s.aiBaseUrl.trimEnd('/') + "/chat/completions")
                    if (key.isNotBlank()) b.header("Authorization", "Bearer $key")
                    b.post(AiProtocol.openAiBody(model, system, messages).toRequestBody(json)).build()
                }
                AiProvider.LOCAL -> error("unreachable")
            }
            http.newCall(req).execute().use { resp ->
                val body = resp.body?.string().orEmpty()
                if (!resp.isSuccessful) {
                    val reason = when (resp.code) {
                        401, 403 -> "ключ API отклонён (${resp.code})"
                        429 -> "превышен лимит запросов провайдера (429)"
                        in 500..599 -> "сервер ИИ недоступен (${resp.code})"
                        else -> "ошибка API (${resp.code})"
                    }
                    return@withContext null to reason
                }
                val reply = when (p) {
                    AiProvider.ANTHROPIC -> AiProtocol.parseAnthropic(body)
                    AiProvider.GEMINI -> AiProtocol.parseGemini(body)
                    else -> AiProtocol.parseOpenAi(body)
                }
                recordUsage(reply.inputTokens + reply.outputTokens)
                if (reply.text.isBlank()) null to "пустой ответ модели" else reply to ""
            }
        } catch (e: java.net.UnknownHostException) {
            null to "нет подключения к интернету"
        } catch (e: java.net.SocketTimeoutException) {
            null to "превышено время ожидания"
        } catch (e: Exception) {
            null to "ошибка соединения (${e.javaClass.simpleName})"
        }
    }

    private suspend fun recordUsage(tokens: Long) {
        val month = YearMonth.now().toString()
        settings.update { s ->
            if (s.usageMonth != month) s.copy(usageMonth = month, tokensThisMonth = tokens)
            else s.copy(tokensThisMonth = s.tokensThisMonth + tokens)
        }
    }
}
