import Foundation

public enum ReminderType: String, CaseIterable, Codable, Sendable {
    case morning = "MORNING", breakTime = "BREAK", meal = "MEAL", walk = "WALK", evening = "EVENING"
    case sleepPrep = "SLEEP_PREP", weekly = "WEEKLY", taskStart = "TASK_START"

    public var title: String {
        switch self {
        case .morning: "Утренний опрос"
        case .breakTime: "Перерыв"
        case .meal: "Приём пищи"
        case .walk: "Прогулка"
        case .evening: "Вечерний отчёт"
        case .sleepPrep: "Подготовка ко сну"
        case .weekly: "Недельный анализ (вс)"
        case .taskStart: "Начало задач из плана"
        }
    }
    public var defaultMin: Int {
        switch self {
        case .morning: 8 * 60
        case .breakTime: 11 * 60 + 30
        case .meal: 13 * 60
        case .walk: 15 * 60 + 30
        case .evening: 21 * 60
        case .sleepPrep: 22 * 60 + 30
        case .weekly: 19 * 60
        case .taskStart: 0
        }
    }
    /// Нейтральный текст для экрана блокировки — без личных данных.
    public var notificationBody: String {
        switch self {
        case .morning: "Время утреннего опроса"
        case .breakTime: "Пора сделать перерыв"
        case .meal: "Время поесть"
        case .walk: "Время короткой прогулки"
        case .evening: "Время вечернего отчёта"
        case .sleepPrep: "Пора готовиться ко сну"
        case .weekly: "Готов недельный анализ"
        case .taskStart: "Начинается запланированная задача"
        }
    }
}

public enum DataCategory: String, CaseIterable, Codable, Sendable {
    case checkins = "CHECKINS", tasksGoals = "TASKS_GOALS", memory = "MEMORY", summaries = "SUMMARIES"
    case journal = "JOURNAL", health = "HEALTH", recovery = "RECOVERY"

    public var title: String {
        switch self {
        case .checkins: "Опросы и самочувствие"
        case .tasksGoals: "Задачи, план и цели"
        case .memory: "Память (несекретные факты)"
        case .summaries: "Сводки и закономерности"
        case .journal: "Дневник и личные факты"
        case .health: "Здоровье: сон, пульс, HRV, вес"
        case .recovery: "Трекер восстановления"
        }
    }
    public var sensitive: Bool { self == .journal || self == .health || self == .recovery }
}

public enum ThemeChoice: String, CaseIterable, Codable, Sendable {
    case system = "SYSTEM", dark = "DARK", light = "LIGHT"
    public var title: String {
        switch self {
        case .system: "Как в системе"
        case .dark: "Тёмная"
        case .light: "Светлая"
        }
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var onboardingDone = false
    public var disclaimerAccepted = false
    public var userName = ""
    public var biometricLock = false
    public var theme: ThemeChoice = .system
    public var dayStartMin = 9 * 60
    public var dayEndMin = 19 * 60
    public var lunchMin = 13 * 60
    public var quietStartMin = 22 * 60 + 45
    public var quietEndMin = 7 * 60 + 30
    public var reminderOn: [String: Bool] = Dictionary(uniqueKeysWithValues: ReminderType.allCases.map { ($0.rawValue, true) })
    public var reminderTime: [String: Int] = Dictionary(uniqueKeysWithValues: ReminderType.allCases.map { ($0.rawValue, $0.defaultMin) })
    // ИИ
    public var aiProvider: AiProvider = .local
    public var aiModel = ""
    public var aiBaseUrl = ""
    public var cloudConsent = false
    public var allowedCategories: Set<DataCategory> = [.checkins, .tasksGoals, .summaries]
    public var freeTier = false
    public var sensitiveOnFreeTierConsent = false
    public var monthlyBudgetEur = 2.0
    public var pricePerMTokensEur = 1.0
    public var tokensThisMonth: Int64 = 0
    public var usageMonth = ""
    // прочее
    public var widgetShowTasks = true
    public var recoveryEnabled = false
    public var recoveryLabel = "Алкоголь"
    public var recoveryStart = ""
    public var healthKitEnabled = false
    public var lastWeeklySummary = ""
    public var lastMonthlySummary = ""

    public init() {}

    public func isOn(_ r: ReminderType) -> Bool { reminderOn[r.rawValue] ?? true }
    public func time(_ r: ReminderType) -> Int { reminderTime[r.rawValue] ?? r.defaultMin }

    /// Попадает ли минута суток в тихие часы (с учётом перехода через полночь).
    public func isQuiet(_ m: Int) -> Bool {
        if quietStartMin == quietEndMin { return false }
        if quietStartMin < quietEndMin { return m >= quietStartMin && m < quietEndMin }
        return m >= quietStartMin || m < quietEndMin
    }

    // Терпимое чтение: новые поля в будущих версиях не ломают сохранённые настройки.
    enum CodingKeys: String, CodingKey {
        case onboardingDone, disclaimerAccepted, userName, biometricLock, theme, dayStartMin, dayEndMin, lunchMin
        case quietStartMin, quietEndMin, reminderOn, reminderTime, aiProvider, aiModel, aiBaseUrl, cloudConsent
        case allowedCategories, freeTier, sensitiveOnFreeTierConsent, monthlyBudgetEur, pricePerMTokensEur
        case tokensThisMonth, usageMonth, widgetShowTasks, recoveryEnabled, recoveryLabel, recoveryStart
        case healthKitEnabled, lastWeeklySummary, lastMonthlySummary
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        func v<T: Decodable>(_ k: CodingKeys, _ def: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? def }
        onboardingDone = v(.onboardingDone, d.onboardingDone)
        disclaimerAccepted = v(.disclaimerAccepted, d.disclaimerAccepted)
        userName = v(.userName, d.userName)
        biometricLock = v(.biometricLock, d.biometricLock)
        theme = v(.theme, d.theme)
        dayStartMin = v(.dayStartMin, d.dayStartMin)
        dayEndMin = v(.dayEndMin, d.dayEndMin)
        lunchMin = v(.lunchMin, d.lunchMin)
        quietStartMin = v(.quietStartMin, d.quietStartMin)
        quietEndMin = v(.quietEndMin, d.quietEndMin)
        reminderOn = d.reminderOn.merging(v(.reminderOn, [String: Bool]())) { $1 }
        reminderTime = d.reminderTime.merging(v(.reminderTime, [String: Int]())) { $1 }
        aiProvider = v(.aiProvider, d.aiProvider)
        aiModel = v(.aiModel, d.aiModel)
        aiBaseUrl = v(.aiBaseUrl, d.aiBaseUrl)
        cloudConsent = v(.cloudConsent, d.cloudConsent)
        allowedCategories = v(.allowedCategories, d.allowedCategories)
        freeTier = v(.freeTier, d.freeTier)
        sensitiveOnFreeTierConsent = v(.sensitiveOnFreeTierConsent, d.sensitiveOnFreeTierConsent)
        monthlyBudgetEur = v(.monthlyBudgetEur, d.monthlyBudgetEur)
        pricePerMTokensEur = v(.pricePerMTokensEur, d.pricePerMTokensEur)
        tokensThisMonth = v(.tokensThisMonth, d.tokensThisMonth)
        usageMonth = v(.usageMonth, d.usageMonth)
        widgetShowTasks = v(.widgetShowTasks, d.widgetShowTasks)
        recoveryEnabled = v(.recoveryEnabled, d.recoveryEnabled)
        recoveryLabel = v(.recoveryLabel, d.recoveryLabel)
        recoveryStart = v(.recoveryStart, d.recoveryStart)
        healthKitEnabled = v(.healthKitEnabled, d.healthKitEnabled)
        lastWeeklySummary = v(.lastWeeklySummary, d.lastWeeklySummary)
        lastMonthlySummary = v(.lastMonthlySummary, d.lastMonthlySummary)
    }
}
