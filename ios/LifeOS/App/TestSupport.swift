#if DEBUG
import Foundation
import LifeOSCore

/// Только для отладочной сборки и UI-тестов: сброс и тестовые (вымышленные) данные.
/// В Release-сборку (.ipa) этот код не попадает.
@MainActor
enum TestSupport {
    static func value(_ name: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static func applyLaunchArguments(_ model: AppModel, store: LifeStore) {
        let args = ProcessInfo.processInfo.arguments
        if let clock = value("-uitest-clock") {
            let p = clock.split(separator: ":").compactMap { Int($0) }
            if p.count == 2 { Clock.overrideMin = p[0] * 60 + p[1] }
        }
        if args.contains("-uitest-reset") {
            try? store.wipe()
            PhotoStore(cipher: AESGCMCipher(keyData: (try? Keychain.databaseKey()) ?? Data())).deleteAll()
        }
        if let seed = value("-uitest-seed") {
            try? store.wipe()
            var s = AppSettings()
            s.onboardingDone = true
            s.disclaimerAccepted = true
            s.userName = "Алекс"
            if seed == "filled" {
                s.recoveryEnabled = true
                s.recoveryLabel = "Алкоголь"
                s.recoveryStart = Days.add(Days.today(), days: -23)
                try? seedFilled(store)
            }
            try? store.saveSettings(s)
        }
        if let theme = value("-uitest-theme"), let t = ThemeChoice(rawValue: theme.uppercased()), var s = try? store.loadSettings() {
            s.theme = t
            try? store.saveSettings(s)
        }
        if args.contains("-uitest-safety") {
            try? store.save(RecoveryLog(date: Days.today(), craving: 7, symptoms: "SEIZURE,SWEATING"))
        }
    }

    /// Вымышленные данные для скриншотов и UI-тестов.
    static func seedFilled(_ s: LifeStore) throws {
        let today = Days.today()
        for i in (1...30).reversed() {
            let d = Days.add(today, days: -i)
            let sleep = [6.0, 7.5, 5.5, 8.0, 7.0, 6.5, 8.5][i % 7]
            let mood = sleep < 6.5 ? 4 + i % 2 : 6 + i % 3
            try s.save(CheckIn(date: d, sleepHours: sleep, sleepQuality: Int(sleep), energy: mood, mood: mood, stress: 9 - mood,
                               morningDone: true, dayRating: mood, wins: i % 3 == 0 ? "Закрыл квартальный отчёт" : "",
                               lessons: i % 5 == 0 ? "Сложное — до обеда" : "", eveningDone: i % 2 == 0))
            try s.save(TaskItem(title: "Тренировка", date: d, priority: 2, estimateMin: 45, energy: 3, done: i % 3 != 0))
            try s.save(TaskItem(title: "Разобрать почту", date: d, priority: 1, estimateMin: 20, energy: 1, done: true))
            if i % 2 == 0 { try s.save(JournalEntry(date: d, text: ["Спокойный день, много успел до обеда.", "Устал к вечеру, лёг раньше.", "Хорошая прогулка, голова ясная."][i % 3], mood: mood)) }
            try s.save(HealthMetric(date: d, type: "STEPS", value: Double(4000 + (i * 733) % 7000)))
            try s.save(RecoveryLog(date: d, craving: (i * 3) % 6, triggers: i % 4 == 0 ? "усталость" : ""))
        }
        try s.save(CheckIn(date: today, sleepHours: 7, sleepQuality: 7, energy: 7, mood: 8, stress: 3, focus: 7,
                           morningIntention: "Спокойно закрыть главное до обеда", morningDone: true))
        let goal = try s.save(Goal(title: "Запустить новый продукт", description: "Первая версия к марту", horizon: "QUARTER", progress: 40))
        try s.save(Goal(title: "Пробежать 10 км", horizon: "YEAR", progress: 65))
        try s.save(TaskItem(title: "Подготовить коммерческое предложение", date: today, priority: 3, estimateMin: 90, energy: 3, goalId: goal.id))
        try s.save(TaskItem(title: "Созвон с командой", date: today, priority: 2, estimateMin: 30, energy: 2, startMin: 15 * 60, fixed: true))
        try s.save(TaskItem(title: "Позвонить клиенту", date: today, priority: 2, estimateMin: 20, energy: 1))
        try s.save(TaskItem(title: "Ответить на письма", date: today, priority: 1, estimateMin: 30, energy: 1, done: true))
        try s.save(TaskItem(title: "Обновить презентацию", date: today, priority: 2, estimateMin: 60, energy: 2))
        try s.save(TaskItem(title: "Купить подарок", date: Days.add(today, days: 1), estimateMin: 30, energy: 1))
        try s.save(TaskItem(title: "Записаться к врачу", date: Days.add(today, days: 9), priority: 2, estimateMin: 15, energy: 1, startMin: 10 * 60, fixed: true))
        try s.save(TaskItem(title: "Прочитать книгу о привычках", estimateMin: 45, energy: 1))
        try s.save(MemoryItem(category: "PREFERENCE", content: "Лучше всего работаю с 9 до 12", pinned: true))
        try s.save(MemoryItem(category: "LESSON", content: "Сложное — до обеда", source: "EVENING"))
        try s.save(MemoryItem(category: "FACT", content: "Не назначать звонки после 19:00", sensitive: true))
        try s.save(JournalEntry(date: today, text: "Утро началось с прогулки. Настроение ровное."))
        try s.save(RecoveryLog(date: today, craving: 2, triggers: ""))
        for r in ["Главную задачу — до 12:00, пока энергия высокая.", "Перерыв каждые 90 минут: 10 минут без экрана.", "Прогулка 20 минут после обеда."] {
            try s.save(Recommendation(date: today, text: r))
        }
        try s.save(ChatMessage(role: "user", text: "Как я сегодня?"))
        try s.save(ChatMessage(role: "assistant", text: "Индекс готовности: 74/100 — средняя готовность. Ровный день: главные задачи до обеда, перерывы по расписанию."))
        var st = AppSettings(); st.recoveryEnabled = true
        try s.generateDueSummaries(today: today, settings: st, current: try s.load())
    }
}
#endif
