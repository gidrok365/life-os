package com.lifeos.personal.data.prefs

import android.content.Context
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.floatPreferencesKey
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.datastore.preferences.core.longPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map

private val Context.dataStore by preferencesDataStore(name = "lifeos_settings")

enum class ReminderType(val title: String, val defaultMin: Int, val defaultOn: Boolean) {
    MORNING("Утренний опрос", 8 * 60, true),
    BREAK("Перерыв", 11 * 60 + 30, true),
    MEAL("Приём пищи", 13 * 60, true),
    WALK("Прогулка", 15 * 60 + 30, true),
    EVENING("Вечерний отчёт", 21 * 60, true),
    SLEEP_PREP("Подготовка ко сну", 22 * 60 + 30, true),
    WEEKLY("Еженедельный анализ (вс)", 19 * 60, true),
    TASK_START("Начало запланированных задач", 0, true),
}

enum class DataCategory(val title: String, val sensitive: Boolean) {
    CHECKINS("Опросы и показатели самочувствия", false),
    TASKS_GOALS("Задачи, план и цели", false),
    MEMORY("Память (несекретные факты)", false),
    SUMMARIES("Сводки и закономерности", false),
    JOURNAL("Дневник (личные записи)", true),
    HEALTH("Здоровье: сон, пульс, HRV, вес", true),
    RECOVERY("Трекер восстановления", true),
}

data class AppSettings(
    val onboardingDone: Boolean = false,
    val userName: String = "",
    val biometricLock: Boolean = false,
    val secureScreen: Boolean = true,
    /** SYSTEM, DARK, LIGHT */
    val theme: String = "DARK",
    val dayStartMin: Int = 9 * 60,
    val dayEndMin: Int = 19 * 60,
    val lunchMin: Int = 13 * 60,
    val quietStartMin: Int = 22 * 60 + 45,
    val quietEndMin: Int = 7 * 60 + 30,
    val reminderOn: Map<ReminderType, Boolean> = ReminderType.entries.associateWith { it.defaultOn },
    val reminderTime: Map<ReminderType, Int> = ReminderType.entries.associateWith { it.defaultMin },
    // ИИ
    val aiProvider: String = "LOCAL",
    val aiModel: String = "",
    val aiBaseUrl: String = "",
    val cloudConsent: Boolean = false,
    val allowedCategories: Set<DataCategory> = setOf(DataCategory.CHECKINS, DataCategory.TASKS_GOALS, DataCategory.SUMMARIES),
    val freeTier: Boolean = false,
    val sensitiveOnFreeTierConsent: Boolean = false,
    val monthlyBudgetEur: Float = 2f,
    val pricePerMTokensEur: Float = 1f,
    val tokensThisMonth: Long = 0,
    val usageMonth: String = "",
    // прочее
    val widgetShowTasks: Boolean = true,
    val recoveryEnabled: Boolean = false,
    val recoveryLabel: String = "Алкоголь",
    val recoveryStart: String = "",
    val healthConnectEnabled: Boolean = false,
    val lastWeeklySummary: String = "",
)

class SettingsStore(private val context: Context) {
    private object K {
        val onboarding = booleanPreferencesKey("onboarding_done")
        val userName = stringPreferencesKey("user_name")
        val biometric = booleanPreferencesKey("biometric_lock")
        val secureScreen = booleanPreferencesKey("secure_screen")
        val theme = stringPreferencesKey("theme")
        val dayStart = intPreferencesKey("day_start")
        val dayEnd = intPreferencesKey("day_end")
        val lunch = intPreferencesKey("lunch")
        val quietStart = intPreferencesKey("quiet_start")
        val quietEnd = intPreferencesKey("quiet_end")
        fun remOn(t: ReminderType) = booleanPreferencesKey("rem_on_${t.name}")
        fun remTime(t: ReminderType) = intPreferencesKey("rem_time_${t.name}")
        val aiProvider = stringPreferencesKey("ai_provider")
        val aiModel = stringPreferencesKey("ai_model")
        val aiBaseUrl = stringPreferencesKey("ai_base_url")
        val cloudConsent = booleanPreferencesKey("cloud_consent")
        val categories = stringPreferencesKey("ai_categories")
        val freeTier = booleanPreferencesKey("free_tier")
        val sensitiveFree = booleanPreferencesKey("sensitive_free_consent")
        val budget = floatPreferencesKey("budget_eur")
        val price = floatPreferencesKey("price_per_m")
        val tokens = longPreferencesKey("tokens_month")
        val usageMonth = stringPreferencesKey("usage_month")
        val widgetTasks = booleanPreferencesKey("widget_tasks")
        val recoveryEnabled = booleanPreferencesKey("recovery_enabled")
        val recoveryLabel = stringPreferencesKey("recovery_label")
        val recoveryStart = stringPreferencesKey("recovery_start")
        val hcEnabled = booleanPreferencesKey("hc_enabled")
        val lastWeekly = stringPreferencesKey("last_weekly")
    }

    val flow: Flow<AppSettings> = context.dataStore.data.map { p -> read(p) }

    suspend fun current(): AppSettings = flow.first()

    private fun read(p: Preferences): AppSettings {
        val d = AppSettings()
        return AppSettings(
            onboardingDone = p[K.onboarding] ?: d.onboardingDone,
            userName = p[K.userName] ?: d.userName,
            biometricLock = p[K.biometric] ?: d.biometricLock,
            secureScreen = p[K.secureScreen] ?: d.secureScreen,
            theme = p[K.theme] ?: d.theme,
            dayStartMin = p[K.dayStart] ?: d.dayStartMin,
            dayEndMin = p[K.dayEnd] ?: d.dayEndMin,
            lunchMin = p[K.lunch] ?: d.lunchMin,
            quietStartMin = p[K.quietStart] ?: d.quietStartMin,
            quietEndMin = p[K.quietEnd] ?: d.quietEndMin,
            reminderOn = ReminderType.entries.associateWith { p[K.remOn(it)] ?: it.defaultOn },
            reminderTime = ReminderType.entries.associateWith { p[K.remTime(it)] ?: it.defaultMin },
            aiProvider = p[K.aiProvider] ?: d.aiProvider,
            aiModel = p[K.aiModel] ?: d.aiModel,
            aiBaseUrl = p[K.aiBaseUrl] ?: d.aiBaseUrl,
            cloudConsent = p[K.cloudConsent] ?: d.cloudConsent,
            allowedCategories = p[K.categories]?.let { s ->
                s.split(",").filter { it.isNotBlank() }
                    .mapNotNull { n -> DataCategory.entries.firstOrNull { it.name == n } }.toSet()
            } ?: d.allowedCategories,
            freeTier = p[K.freeTier] ?: d.freeTier,
            sensitiveOnFreeTierConsent = p[K.sensitiveFree] ?: d.sensitiveOnFreeTierConsent,
            monthlyBudgetEur = p[K.budget] ?: d.monthlyBudgetEur,
            pricePerMTokensEur = p[K.price] ?: d.pricePerMTokensEur,
            tokensThisMonth = p[K.tokens] ?: d.tokensThisMonth,
            usageMonth = p[K.usageMonth] ?: d.usageMonth,
            widgetShowTasks = p[K.widgetTasks] ?: d.widgetShowTasks,
            recoveryEnabled = p[K.recoveryEnabled] ?: d.recoveryEnabled,
            recoveryLabel = p[K.recoveryLabel] ?: d.recoveryLabel,
            recoveryStart = p[K.recoveryStart] ?: d.recoveryStart,
            healthConnectEnabled = p[K.hcEnabled] ?: d.healthConnectEnabled,
            lastWeeklySummary = p[K.lastWeekly] ?: d.lastWeeklySummary,
        )
    }

    suspend fun update(transform: (AppSettings) -> AppSettings) {
        context.dataStore.edit { p ->
            val s = transform(read(p))
            p[K.onboarding] = s.onboardingDone
            p[K.userName] = s.userName
            p[K.biometric] = s.biometricLock
            p[K.secureScreen] = s.secureScreen
            p[K.theme] = s.theme
            p[K.dayStart] = s.dayStartMin
            p[K.dayEnd] = s.dayEndMin
            p[K.lunch] = s.lunchMin
            p[K.quietStart] = s.quietStartMin
            p[K.quietEnd] = s.quietEndMin
            ReminderType.entries.forEach { t ->
                p[K.remOn(t)] = s.reminderOn[t] ?: t.defaultOn
                p[K.remTime(t)] = s.reminderTime[t] ?: t.defaultMin
            }
            p[K.aiProvider] = s.aiProvider
            p[K.aiModel] = s.aiModel
            p[K.aiBaseUrl] = s.aiBaseUrl
            p[K.cloudConsent] = s.cloudConsent
            p[K.categories] = s.allowedCategories.joinToString(",") { it.name }
            p[K.freeTier] = s.freeTier
            p[K.sensitiveFree] = s.sensitiveOnFreeTierConsent
            p[K.budget] = s.monthlyBudgetEur
            p[K.price] = s.pricePerMTokensEur
            p[K.tokens] = s.tokensThisMonth
            p[K.usageMonth] = s.usageMonth
            p[K.widgetTasks] = s.widgetShowTasks
            p[K.recoveryEnabled] = s.recoveryEnabled
            p[K.recoveryLabel] = s.recoveryLabel
            p[K.recoveryStart] = s.recoveryStart
            p[K.hcEnabled] = s.healthConnectEnabled
            p[K.lastWeekly] = s.lastWeeklySummary
        }
    }

    suspend fun clearAll() {
        context.dataStore.edit { it.clear() }
    }
}
