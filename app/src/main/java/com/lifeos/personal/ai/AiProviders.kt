package com.lifeos.personal.ai

import org.json.JSONArray
import org.json.JSONObject
import java.net.URI

enum class AiProvider(
    val title: String,
    val defaultModel: String,
    val needsKey: Boolean,
    val cloud: Boolean,
    val note: String,
) {
    LOCAL("Локальный алгоритм (без API)", "", false, false,
        "Работает офлайн, данные не покидают телефон."),
    ANTHROPIC("Anthropic Claude", "claude-haiku-5-5", true, true,
        "Платный API: постоянного бесплатного тарифа нет. Ключ: console.anthropic.com."),
    OPENAI("OpenAI", "gpt-4.1-mini", true, true,
        "Платный API: постоянного бесплатного тарифа нет. Ключ: platform.openai.com."),
    GEMINI("Google Gemini", "gemini-2.5-flash", true, true,
        "Есть бесплатная квота. Для пользователей в ЕЭЗ Google применяет к ней правила платного тарифа (без обучения на данных), но лимиты запросов ниже. Ключ: aistudio.google.com."),
    COMPATIBLE("Совместимая локальная модель (OpenAI API)", "llama3.2", false, true,
        "Ollama / LM Studio в домашней сети, например http://192.168.1.10:11434/v1. Ключ не обязателен."),
}

data class AiMessage(val role: String, val text: String)

data class AiReply(val text: String, val inputTokens: Long, val outputTokens: Long)

/** Построение запросов и разбор ответов. Чистые функции — покрыты unit-тестами. */
object AiProtocol {

    fun anthropicBody(model: String, system: String, messages: List<AiMessage>, maxTokens: Int = 900): String {
        val arr = JSONArray()
        messages.forEach { arr.put(JSONObject().put("role", if (it.role == "assistant") "assistant" else "user").put("content", it.text)) }
        return JSONObject().put("model", model).put("max_tokens", maxTokens).put("system", system).put("messages", arr).toString()
    }

    fun parseAnthropic(body: String): AiReply {
        val o = JSONObject(body)
        val content = o.getJSONArray("content")
        val sb = StringBuilder()
        for (i in 0 until content.length()) {
            val part = content.getJSONObject(i)
            if (part.optString("type") == "text") sb.append(part.optString("text"))
        }
        val usage = o.optJSONObject("usage")
        return AiReply(sb.toString().trim(), usage?.optLong("input_tokens") ?: 0, usage?.optLong("output_tokens") ?: 0)
    }

    fun openAiBody(model: String, system: String, messages: List<AiMessage>, maxTokens: Int = 900): String {
        val arr = JSONArray()
        arr.put(JSONObject().put("role", "system").put("content", system))
        messages.forEach { arr.put(JSONObject().put("role", if (it.role == "assistant") "assistant" else "user").put("content", it.text)) }
        return JSONObject().put("model", model).put("messages", arr).put("max_tokens", maxTokens).toString()
    }

    fun parseOpenAi(body: String): AiReply {
        val o = JSONObject(body)
        val text = o.getJSONArray("choices").getJSONObject(0).getJSONObject("message").optString("content")
        val usage = o.optJSONObject("usage")
        return AiReply(text.trim(), usage?.optLong("prompt_tokens") ?: 0, usage?.optLong("completion_tokens") ?: 0)
    }

    fun geminiBody(system: String, messages: List<AiMessage>, maxTokens: Int = 900): String {
        val contents = JSONArray()
        messages.forEach {
            contents.put(JSONObject()
                .put("role", if (it.role == "assistant") "model" else "user")
                .put("parts", JSONArray().put(JSONObject().put("text", it.text))))
        }
        return JSONObject()
            .put("systemInstruction", JSONObject().put("parts", JSONArray().put(JSONObject().put("text", system))))
            .put("contents", contents)
            .put("generationConfig", JSONObject().put("maxOutputTokens", maxTokens))
            .toString()
    }

    fun parseGemini(body: String): AiReply {
        val o = JSONObject(body)
        val cands = o.optJSONArray("candidates") ?: throw IllegalStateException("Пустой ответ Gemini")
        val parts = cands.getJSONObject(0).getJSONObject("content").getJSONArray("parts")
        val sb = StringBuilder()
        for (i in 0 until parts.length()) sb.append(parts.getJSONObject(i).optString("text"))
        val u = o.optJSONObject("usageMetadata")
        return AiReply(sb.toString().trim(), u?.optLong("promptTokenCount") ?: 0, u?.optLong("candidatesTokenCount") ?: 0)
    }

    /** http:// разрешён только для адресов домашней сети; в интернет — только https. */
    fun isAllowedBaseUrl(url: String): Boolean {
        val uri = runCatching { URI(url.trim()) }.getOrNull() ?: return false
        val host = uri.host ?: return false
        return when (uri.scheme?.lowercase()) {
            "https" -> true
            "http" -> host == "localhost" || host.endsWith(".local") || host.startsWith("127.") ||
                host.startsWith("10.") || host.startsWith("192.168.") ||
                Regex("^172\\.(1[6-9]|2\\d|3[01])\\.").containsMatchIn(host)
            else -> false
        }
    }
}
