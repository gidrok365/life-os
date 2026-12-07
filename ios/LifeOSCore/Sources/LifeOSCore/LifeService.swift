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
    /// `why` — причина для каждой задачи (id → текст), видна в плане.
    func move(_ tasks: [TaskItem], to date: String?, why: [Int64: String] = [:]) throws {
        for var t in tasks {
            t.date = date
            t.startMin = nil
            t.fixed = false
            if let w = why[t.id] { t.why = w }
            try save(t)
        }
    }

    /// Записывает изменения плана с причиной; хранится 30 дней.
    func logPlan(_ texts: [String], date: String) throws {
        for t in texts { try save(PlanLogEntry(date: date, text: t)) }
        let cutoff = Days.add(date, days: -30)
        let old: [PlanLogEntry] = try load().planLog.filter { $0.date < cutoff }
        for e in old { try delete(.planlog, key: String(e.id)) }
    }

    /// Создаёт или ужимает задачи из ежедневных действий целей по состоянию дня. Возвращает изменения.
    @discardableResult
    func syncGoalActions(date: String, current: LifeData, recoveryEnabled: Bool) throws -> [String] {
        let r = DayCycle.syncGoalActions(current, recoveryEnabled: recoveryEnabled, date: date)
        for t in r.save { try save(t) }
        if !r.changes.isEmpty { try logPlan(r.changes, date: date) }
        return r.changes
    }

    /// Импорт строк здоровья (экспорт Apple Health, CSV, HealthKit). Ручные значения не перезаписываются.
    @discardableResult
    func importHealth(_ rows: [String: HealthRow], source: String, note: String = "", current: LifeData) throws -> (values: Int, kept: Int) {
        let (list, kept) = HealthImport.metrics(rows, source: source, existing: current.health)
        try save(health: list)
        try save(HealthSync(source: source, days: rows.count, values: list.count, kept: kept, note: note))
        return (list.count, kept)
    }

    /// Сохраняет отмеченные пункты проверки: цели — в «Цели», остальное — в «Память». Очередь очищается.
    func applyReview(_ items: [ReviewItem]) throws -> MemoryImport.Applied {
        let a = MemoryImport.apply(items)
        for g in a.goals { try save(g) }
        for m in a.memories { try save(m) }
        try save(ReviewBatch())
        return a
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
        /// Сделано сегодня по недельным целям: id цели → id недельной цели → сколько.
        public var weeklyAdds: [Int64: [Int64: Double]]
        /// Новые значения показателей целей: id цели → значение.
        public var metricValues: [Int64: Double]
        public init(moveUnfinishedIds: Set<Int64>, focusAsTask: Bool, lessonsToMemory: Bool,
                    weeklyAdds: [Int64: [Int64: Double]] = [:], metricValues: [Int64: Double] = [:]) {
            self.moveUnfinishedIds = moveUnfinishedIds; self.focusAsTask = focusAsTask; self.lessonsToMemory = lessonsToMemory
            self.weeklyAdds = weeklyAdds; self.metricValues = metricValues
        }
    }

    /// Вечерний отчёт: итог дня, отметки по целям, перенос невыполненного с причиной,
    /// фокус завтра → главная задача, уроки → память. Завтрашний план учитывает итог.
    func saveEvening(_ c: CheckIn, options o: EveningOptions, tasks: [TaskItem], goals: [Goal] = []) throws {
        var c = c
        c.eveningDone = true
        let today = tasks.filter { $0.date == c.date }
        c.resultPlanned = today.count
        c.resultDone = today.filter(\.done).count
        try save(c)
        let tomorrow = Days.add(c.date, days: 1)
        let ws = Days.weekStart(c.date)
        for var g in goals {
            var changed = false
            for (wid, v) in o.weeklyAdds[g.id] ?? [:] where v > 0 {
                g.weekLog[ws, default: [:]][String(wid), default: 0] += v
                changed = true
            }
            if let v = o.metricValues[g.id], var m = g.metric, m.current != v {
                m.current = v
                m.updatedAt = nowMillis()
                g.metric = m
                if let t = m.target, t > 0 { g.progress = min(100, Int((v / t * 100).rounded())) }
                changed = true
            }
            if changed { try save(g) }
        }
        let moved = tasks.filter { o.moveUnfinishedIds.contains($0.id) && !$0.done }
        let why = "перенесено с \(Days.short(c.date)) — не выполнено"
        try move(moved, to: tomorrow, why: Dictionary(uniqueKeysWithValues: moved.map { ($0.id, why) }))
        if !moved.isEmpty {
            try logPlan(["Перенесено с вечера \(Days.short(c.date)): " + moved.map(\.title).joined(separator: ", ") + " — не выполнено."], date: tomorrow)
        }
        if o.focusAsTask && !c.tomorrowFocus.isBlank {
            try save(TaskItem(title: c.tomorrowFocus.trimmingCharacters(in: .whitespacesAndNewlines), date: tomorrow,
                              priority: 3, estimateMin: 60, energy: 2, why: "главный фокус из вечерней отметки"))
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
