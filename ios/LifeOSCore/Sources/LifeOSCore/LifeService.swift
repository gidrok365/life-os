import Foundation

/// Бизнес-операции поверх хранилища (порт Android `LifeRepository` и действий веб-версии).
public extension LifeStore {

    func toggleTask(_ t: TaskItem) throws {
        var t = t
        t.done.toggle()
        t.completedAt = t.done ? nowMillis() : nil
        try save(t)
    }

    /// Перенос задач на дату (или в «без даты»). Принятое время сбрасывается, закреплённое — тоже.
    func move(_ tasks: [TaskItem], to date: String?) throws {
        for var t in tasks {
            t.date = date
            t.startMin = nil
            t.fixed = false
            try save(t)
        }
    }

    /// «Принять план»: время начала из плана записывается в задачи (кроме закреплённых).
    /// Возвращает задачи с назначенным временем — для уведомлений о начале.
    @discardableResult
    func accept(_ plan: PlanResult, tasks: [TaskItem]) throws -> [TaskItem] {
        var out: [TaskItem] = []
        let byId = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for b in plan.blocks {
            guard let id = b.taskId, var t = byId[id] else { continue }
            if b.kind == .task && !t.fixed {
                t.startMin = b.start
                try save(t)
            }
            out.append(t)
        }
        return out
    }

    struct EveningOptions: Sendable {
        public var moveUnfinishedIds: Set<Int64>
        public var focusAsTask: Bool
        public var lessonsToMemory: Bool
        public init(moveUnfinishedIds: Set<Int64>, focusAsTask: Bool, lessonsToMemory: Bool) {
            self.moveUnfinishedIds = moveUnfinishedIds; self.focusAsTask = focusAsTask; self.lessonsToMemory = lessonsToMemory
        }
    }

    /// Вечерний отчёт: сохранить, перенести невыполненное, фокус завтра → главная задача, уроки → память.
    func saveEvening(_ c: CheckIn, options o: EveningOptions, tasks: [TaskItem]) throws {
        var c = c
        c.eveningDone = true
        try save(c)
        let tomorrow = Days.add(c.date, days: 1)
        try move(tasks.filter { o.moveUnfinishedIds.contains($0.id) && !$0.done }, to: tomorrow)
        if o.focusAsTask && !c.tomorrowFocus.isBlank {
            try save(TaskItem(title: c.tomorrowFocus.trimmingCharacters(in: .whitespacesAndNewlines), date: tomorrow,
                              priority: 3, estimateMin: 60, energy: 2))
        }
        if o.lessonsToMemory && !c.lessons.isBlank {
            try save(MemoryItem(category: "LESSON", content: c.lessons.trimmingCharacters(in: .whitespacesAndNewlines), source: "EVENING"))
        }
    }

    /// Применить разобранную фразу (голос или текст): показатели → опрос, задачи → сегодня, текст → дневник.
    func applyParsed(_ p: ParsedInput, acceptedTasks: [String], saveJournal: Bool, recoveryEnabled: Bool,
                     today: String, current: LifeData) throws {
        if p.hasMetrics {
            var c = current.checkIn(today) ?? CheckIn(date: today)
            c.sleepHours = p.sleepHours ?? c.sleepHours
            c.sleepQuality = p.sleepQuality ?? c.sleepQuality
            c.mood = p.mood ?? c.mood
            c.energy = p.energy ?? c.energy
            c.stress = p.stress ?? c.stress
            c.focus = p.focus ?? c.focus
            try save(c)
            if let cr = p.craving, recoveryEnabled {
                var r = current.recoveryLog(today) ?? RecoveryLog(date: today)
                r.craving = cr
                try save(r)
            }
        }
        for t in acceptedTasks { try save(TaskItem(title: t, date: today)) }
        if saveJournal && !p.raw.isBlank {
            try save(JournalEntry(date: today, text: p.raw, mood: p.mood, source: "VOICE"))
        }
    }

    /// Заменяет неоценённые рекомендации дня новыми.
    func replaceRecommendations(_ lines: [String], source: String, date: String, current: LifeData) throws {
        for r in current.recommendations(for: date) where r.reaction == nil { try delete(.recommendation, key: String(r.id)) }
        for l in lines { try save(Recommendation(date: date, text: l, source: source)) }
    }

    /// Недельная (за прошлую неделю) и месячная (за прошлый месяц) сводки, если их ещё нет.
    @discardableResult
    func generateDueSummaries(today: String, settings: AppSettings, current d: LifeData) throws -> [Summary] {
        var made: [Summary] = []
        let weekStart = Days.add(Days.weekStart(today), days: -7)
        let monthStart = Days.monthStart(Days.add(Days.monthStart(today), days: -1))
        for (period, start) in [("WEEK", weekStart), ("MONTH", monthStart)] {
            guard !d.summaries.contains(where: { $0.period == period && $0.periodStart == start }) else { continue }
            let s = LifeLogic.summary(period: period, start: start, data: d, recoveryEnabled: settings.recoveryEnabled)
            // Пустую сводку (нет ни одного опроса и записи за период) не сохраняем.
            if d.checkIns.contains(where: { $0.date >= start && $0.date <= s.end }) || d.journal.contains(where: { $0.date >= start && $0.date <= s.end }) {
                made.append(try save(s.summary))
            }
        }
        return made
    }
}

/// Чистые функции поверх снимка данных.
public enum LifeLogic {

    public static func summary(period: String, start: String, data d: LifeData, recoveryEnabled: Bool) -> (summary: Summary, end: String) {
        let end: String
        if period == "WEEK" { end = Days.add(start, days: 6) } else {
            let nextMonth = Days.monthStart(Days.add(start, days: 32))
            end = Days.add(nextMonth, days: -1)
        }
        let inRange: (String) -> Bool = { $0 >= start && $0 <= end }
        let title = period == "WEEK" ? "Неделя \(Days.short(start))–\(Days.short(end))" : "Месяц с \(Days.short(start))"
        let text = LocalEngine.summary(title: title, checkIns: d.checkIns.filter { inRange($0.date) },
                                       tasks: d.tasks.filter { inRange($0.date ?? "") },
                                       journalCount: d.journal.filter { inRange($0.date) }.count,
                                       recovery: d.recovery.filter { inRange($0.date) }, recoveryEnabled: recoveryEnabled)
        let existing = d.summaries.first { $0.period == period && $0.periodStart == start }
        return (Summary(id: existing?.id ?? 0, period: period, periodStart: start, text: text), end)
    }

    public static func dayContext(_ d: LifeData, settings s: AppSettings, today: String, nowMin: Int) -> DayContext {
        let lastJournal = d.journal.map(\.date).max()
        return DayContext(checkIn: d.checkIn(today), health: d.health(for: today), recovery: d.recoveryLog(today),
                          recoveryEnabled: s.recoveryEnabled, tasksToday: d.tasks(for: today),
                          daysSinceJournal: lastJournal.flatMap { Days.daysBetween($0, today) }, nowMin: nowMin)
    }

    public static func patterns(_ d: LifeData, today: String) -> [String] {
        let from = Days.add(today, days: -90)
        return LocalEngine.patterns(d.checkIns.filter { $0.date >= from }, tasks: d.tasks.filter { ($0.date ?? "") >= from })
    }

    public static func contextData(_ d: LifeData, settings s: AppSettings, today: String) -> ContextData {
        var c = ContextData()
        let week = Days.add(today, days: -7)
        c.userName = s.userName
        c.checkIns = d.checkIns.filter { $0.date >= week }
        c.tasksToday = d.tasks(for: today)
        c.goals = d.goals.filter { !$0.archived }
        c.memories = d.memories
        c.summaries = Array(d.summaries.prefix(3))
        c.recommendations = Array(d.recommendations.suffix(20).reversed())
        c.journal = Array(d.journal.prefix(5))
        c.health = d.health.filter { $0.date >= Days.add(today, days: -5) }
        c.recovery = s.recoveryEnabled ? d.recovery.filter { $0.date >= week } : []
        c.recoveryLabel = s.recoveryLabel
        c.patterns = patterns(d, today: today)
        return c
    }

    public struct SearchResults: Sendable {
        public var journal: [JournalEntry] = []
        public var tasks: [TaskItem] = []
        public var memories: [MemoryItem] = []
        public var checkIns: [CheckIn] = []
        public var isEmpty: Bool { journal.isEmpty && tasks.isEmpty && memories.isEmpty && checkIns.isEmpty }
    }

    public static func search(_ d: LifeData, _ q: String) -> SearchResults {
        let query = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2 else { return SearchResults() }
        func has(_ s: String) -> Bool { s.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        var r = SearchResults()
        r.journal = d.journal.filter { has($0.text) || has($0.tags) }
        r.tasks = d.tasks.filter { has($0.title) || has($0.notes) }.reversed()
        r.memories = d.memories.filter { has($0.content) }
        r.checkIns = d.checkIns.filter { has($0.morningIntention) || has($0.wins) || has($0.lessons) || has($0.gratitude) || has($0.tomorrowFocus) }.reversed()
        return r
    }

    /// Счётчик дней восстановления: с даты старта или с последнего срыва.
    public static func recoveryDays(_ d: LifeData, settings s: AppSettings, today: String) -> Int? {
        let lastLapse = d.recovery.filter(\.lapse).map(\.date).max()
        let start = [lastLapse, s.recoveryStart.isBlank ? nil : s.recoveryStart].compactMap { $0 }.max()
        guard let start, let n = Days.daysBetween(start, today) else { return nil }
        return max(n, 0)
    }

    /// Активная угроза безопасности за сегодня (симптомы восстановления).
    public static func safetyAlert(_ d: LifeData, settings s: AppSettings, today: String) -> SafetyAlert? {
        guard let r = d.recoveryLog(today) else { return nil }
        return Safety.checkSymptoms(r.symptomCodes) ?? Safety.checkText(r.note)
    }
}
