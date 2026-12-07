import Foundation

// Ежедневный цикл (порт веб-версии): утро → план с учётом сна, пульса, вчерашнего итога и свободного времени →
// выполнение → вечерняя отметка → поправка на завтра. Каждое изменение плана записывается с причиной.

// MARK: - Записи журнала плана, синхронизаций здоровья и проверки

/// Строка «Изменения за день»: что поменялось в плане и почему.
public struct PlanLogEntry: DictCodable, Equatable, Hashable, Identifiable {
    public var id: Int64 = 0
    public var date: String
    public var at: Int64 = nowMillis()
    public var text: String
    public init(id: Int64 = 0, date: String, at: Int64 = nowMillis(), text: String) {
        self.id = id; self.date = date; self.at = at; self.text = text
    }
    public init(dict o: JSONDict) throws {
        self.init(id: o.int64("id"), date: try o.req("date"), at: o.int64("at"), text: o.str("text"))
    }
    public var dict: JSONDict { ["id": id, "date": date, "at": at, "text": text] }
}

/// Одна синхронизация или импорт здоровья: откуда, когда, сколько значений.
public struct HealthSync: DictCodable, Equatable, Hashable, Identifiable {
    public var id: Int64 = 0
    public var source: String
    public var at: Int64 = nowMillis()
    public var days: Int = 0
    public var values: Int = 0
    public var kept: Int = 0
    public var note: String = ""
    public init(id: Int64 = 0, source: String, at: Int64 = nowMillis(), days: Int = 0, values: Int = 0, kept: Int = 0, note: String = "") {
        self.id = id; self.source = source; self.at = at; self.days = days; self.values = values; self.kept = kept; self.note = note
    }
    public init(dict o: JSONDict) throws {
        self.init(id: o.int64("id"), source: try o.req("source"), at: o.int64("at"), days: o.int("days"), values: o.int("values"),
                  kept: o.int("kept"), note: o.str("note"))
    }
    public var dict: JSONDict { ["id": id, "source": source, "at": at, "days": days, "values": values, "kept": kept, "note": note] }
}

public enum ReviewKind: String, CaseIterable, Sendable {
    case goal, habit, constraint, fact
    public var title: String {
        switch self {
        case .goal: "Цель"
        case .habit: "Привычка"
        case .constraint: "Ограничение"
        case .fact: "Факт"
        }
    }
    public var groupTitle: String {
        switch self {
        case .goal: "Цели"
        case .habit: "Привычки"
        case .constraint: "Ограничения"
        case .fact: "Факты"
        }
    }
}

/// Предложение на экране «Проверка»: ничего не сохраняется без подтверждения.
public struct ReviewItem: Equatable, Hashable, Sendable, Identifiable {
    public var id: Int64
    public var kind: ReviewKind
    public var text: String
    public var date: String? = nil
    /// Почему пункт помечен как возможно устаревший; пусто — свежий.
    public var stale: String = ""
    public var sensitive: Bool = false
    public var accept: Bool = true
    /// «из вашего запроса» — для готовых направлений.
    public var why: String = ""
    /// Заготовка цели (направления): описание, показатель, недельные цели, ежедневные действия.
    public var template: Goal? = nil
    /// Включить трекер восстановления с этой подписью при сохранении.
    public var recovery: String? = nil

    public init(id: Int64 = newLocalId(), kind: ReviewKind, text: String, date: String? = nil, stale: String = "", sensitive: Bool = false,
                accept: Bool = true, why: String = "", template: Goal? = nil, recovery: String? = nil) {
        self.id = id; self.kind = kind; self.text = text; self.date = date; self.stale = stale; self.sensitive = sensitive
        self.accept = accept; self.why = why; self.template = template; self.recovery = recovery
    }
    init(dict o: JSONDict) {
        self.init(id: o.int64("id"), kind: ReviewKind(rawValue: o.str("kind")) ?? .fact, text: o.str("text"), date: o.strOrNil("date"),
                  stale: o.str("stale"), sensitive: o.bool("sensitive"), accept: o.bool("accept"), why: o.str("why"),
                  template: (o["template"] as? JSONDict).flatMap { try? Goal(dict: $0) }, recovery: o.strOrNil("recovery"))
    }
    var dict: JSONDict {
        ["id": id, "kind": kind.rawValue, "text": text, "date": orNull(date), "stale": stale, "sensitive": sensitive,
         "accept": accept, "why": why, "template": orNull(template?.dict), "recovery": orNull(recovery)]
    }
}

/// Пункты, ждущие проверки (хранится одной записью).
public struct ReviewBatch: DictCodable, Equatable, Hashable {
    public var items: [ReviewItem] = []
    /// Сколько записей про шахматы пропущено.
    public var chess: Int = 0
    public init(items: [ReviewItem] = [], chess: Int = 0) { self.items = items; self.chess = chess }
    public init(dict o: JSONDict) throws {
        self.init(items: (o["items"] as? [JSONDict] ?? []).map(ReviewItem.init(dict:)), chess: o.int("chess"))
    }
    /// id = 1: единственная запись этого вида.
    public var dict: JSONDict { ["id": 1, "items": items.map(\.dict), "chess": chess] }
}

// MARK: - Источники данных о здоровье

public enum HealthSource {
    public static let manual = "MANUAL", healthKit = "HEALTHKIT", appleExport = "APPLE_EXPORT", csv = "CSV", healthConnect = "HEALTH_CONNECT"
    public static func title(_ s: String) -> String {
        switch s {
        case manual: "введено вручную"
        case healthKit: "Apple Health"
        case appleExport: "экспорт Apple Health"
        case csv: "импорт CSV / «Команды»"
        case healthConnect: "Health Connect (Android)"
        default: s
        }
    }
}

// MARK: - Поправка дня

public struct DayAdjust: Sendable, Equatable {
    public var score: Int?
    public var mode: DayMode
    /// Множитель ёмкости (0,85 после плохого вчерашнего дня).
    public var factor: Double
    /// Ограничение числа обычных задач (посильный минимум).
    public var maxTasks: Int?
    public var minimum: Bool
    /// Свободное время из утреннего опроса.
    public var availableMin: Int?
    /// Почему план такой — по-человечески.
    public var reasons: [String]
    public var sleepHours: Double?
    public var sleepSource: String?
}

public enum DayCycle {
    static func hmDur(_ m: Int) -> String {
        (m >= 60 ? "\(m / 60) ч" : "") + (m % 60 != 0 ? (m >= 60 ? " " : "") + "\(m % 60) мин" : (m >= 60 ? "" : "0 мин"))
    }

    static func metric(_ d: LifeData, _ date: String, _ t: HealthType) -> HealthMetric? {
        d.health.last { $0.date == date && $0.type == t.rawValue }
    }

    /// Обычный пульс в покое: среднее за 14 предыдущих дней, если есть хотя бы 5 значений.
    public static func restBaseline(_ d: LifeData, date: String) -> Double? {
        let v = (1...14).compactMap { metric(d, Days.add(date, days: -$0), .hrRest)?.value }
        return v.count >= 5 ? v.reduce(0, +) / Double(v.count) : nil
    }

    /// Итог вчерашнего дня: из вечерней отметки, иначе по задачам.
    public static func yesterdayResult(_ d: LifeData, date: String) -> (planned: Int, done: Int)? {
        let y = Days.add(date, days: -1)
        if let c = d.checkIn(y), let p = c.resultPlanned { return (p, c.resultDone ?? 0) }
        let yt = d.tasks(for: y)
        return yt.isEmpty ? nil : (yt.count, yt.filter(\.done).count)
    }

    public static func adjust(_ d: LifeData, recoveryEnabled: Bool, date: String) -> DayAdjust {
        let ck = d.checkIn(date)
        let health = d.health(for: date)
        var reasons: [String] = []
        var sleep = ck?.sleepHours
        var sleepSrc: String? = sleep != nil ? "утренний опрос" : nil
        if sleep == nil, let m = metric(d, date, .sleepHours) {
            sleep = m.value
            sleepSrc = HealthSource.title(m.source)
        }
        let score = LocalEngine.readiness(ck, health: health)
        var mode = LocalEngine.mode(score)
        var factor = 1.0
        var maxTasks: Int?
        var minimum = false
        if let s = sleep, s < 6 {
            minimum = true
            reasons.append("Сон \(Fmt.f1(s)) ч (\(sleepSrc ?? "")) — меньше 6 ч, поэтому посильный минимум: до 3 задач, ежедневные действия в коротком варианте.")
        } else if let q = ck?.sleepQuality, q <= 4 {
            minimum = true
            reasons.append("Качество сна \(q)/10 — посильный минимум: до 3 задач, короткие варианты действий.")
        }
        if let rhr = metric(d, date, .hrRest), let base = restBaseline(d, date: date), rhr.value >= base + 5 {
            minimum = true
            reasons.append("Пульс в покое \(Fmt.round(rhr.value)) при обычных \(Fmt.round(base)) (\(HealthSource.title(rhr.source))) — организм не восстановился, нагрузка снижена.")
        }
        if let s = score, s < 50, !minimum {
            minimum = true
            reasons.append("Готовность \(s)/100 — бережный режим, до 3 задач.")
        }
        if minimum { mode = .gentle; maxTasks = 3 }
        if let y = yesterdayResult(d, date: date) {
            if y.planned >= 3 && Double(y.done) / Double(y.planned) < 0.5 {
                factor = 0.85
                reasons.append("Вчера выполнено \(y.done) из \(y.planned) — ёмкость сегодня на 15% меньше, чтобы план был выполнимым.")
            } else if y.planned > 0 && y.done == y.planned {
                reasons.append("Вчера выполнено всё (\(y.done) из \(y.planned)) — нагрузка прежняя.")
            }
        }
        let avail = ck?.availableMin
        if let a = avail { reasons.append("Вы указали \(hmDur(a)) свободного времени — задачи сверх этого не планируются.") }
        if recoveryEnabled, let c = d.recoveryLog(date)?.craving, c >= 7 {
            reasons.append("Тяга сильная — в плане меньше нагрузки вечером; держите наготове прогулку или звонок близкому.")
        }
        if score == nil {
            reasons.append("Нет данных о сне и состоянии — план по средним значениям. Пройдите утренний опрос или добавьте сон в «Здоровье».")
        }
        return DayAdjust(score: score, mode: mode, factor: factor, maxTasks: maxTasks, minimum: minimum, availableMin: avail,
                         reasons: reasons, sleepHours: sleep, sleepSource: sleepSrc)
    }

    // MARK: Цели

    public static func weekProgress(_ g: Goal, _ w: WeeklyTarget, date: String, data d: LifeData) -> Double {
        let ws = Days.weekStart(date)
        var days: [String] = []
        var x = ws
        while x <= date && days.count < 7 { days.append(x); x = Days.add(x, days: 1) }
        func sleepOf(_ day: String) -> Double? { d.checkIn(day)?.sleepHours ?? metric(d, day, .sleepHours)?.value }
        switch w.auto {
        case .tasks:
            return Double(d.tasks.filter { $0.goalId == g.id && $0.done && ($0.date ?? "") >= ws && ($0.date ?? "") <= date }.count)
        case .sleep7:
            return Double(days.filter { (sleepOf($0) ?? 0) >= 7 }.count)
        case .workouts:
            return Double(days.filter { day in
                (metric(d, day, .exerciseMin)?.value ?? 0) > 0
                    || d.tasks.contains { $0.date == day && $0.done && $0.goalId == g.id && RX.contains("(?i)трениров|зал|бег|плав", $0.title) }
            }.count)
        case .steps:
            let v = days.compactMap { metric(d, $0, .steps)?.value }
            return v.isEmpty ? 0 : (v.reduce(0, +) / Double(v.count)).rounded()
        case .clean:
            return Double(days.compactMap { d.recoveryLog($0) }.filter { !$0.lapse }.count)
        case .morning:
            return Double(days.filter { d.checkIn($0)?.morningDone ?? false }.count)
        case .evening:
            return Double(days.filter { d.checkIn($0)?.eveningDone ?? false }.count)
        case .manual:
            return g.weekLog[ws]?[String(w.id)] ?? 0
        }
    }

    /// Задачи сегодняшнего дня из ежедневных действий целей; при посильном минимуме — короткие варианты.
    /// Возвращает задачи для сохранения и строки для «Изменения за день».
    public static func syncGoalActions(_ d: LifeData, recoveryEnabled: Bool, date: String) -> (save: [TaskItem], changes: [String]) {
        let adj = adjust(d, recoveryEnabled: recoveryEnabled, date: date)
        var save: [TaskItem] = []
        var changes: [String] = []
        let reasonHead = adj.reasons.first.map { String($0.components(separatedBy: " — ").first ?? $0).lowercased() } ?? "плохое самочувствие"
        for g in d.goals where !g.archived {
            for a in g.daily where !a.title.isBlank {
                let key = "\(g.id):\(a.id)"
                let useMin = adj.minimum && !a.min.isBlank
                let title = useMin ? a.min : a.title
                let est = useMin ? a.shortEst : a.est
                let why = useMin ? "короткий вариант: \(reasonHead)" : "ежедневное действие цели «\(g.title)»"
                if let ex = d.tasks.first(where: { $0.date == date && $0.action == key }) {
                    // Задачу, которую вы переименовали, не трогаем.
                    let untouched = ex.title == (ex.actionMin ? a.min : a.title)
                    if !ex.done && untouched && ex.actionMin != useMin {
                        var t = ex
                        t.title = title; t.estimateMin = est; t.actionMin = useMin; t.why = why
                        save.append(t)
                        changes.append("«\(ex.title)» → «\(title)»: \(useMin ? why : "состояние позволяет полный вариант").")
                    }
                } else {
                    save.append(TaskItem(title: title, date: date, priority: a.main ? 3 : 2, estimateMin: est, energy: a.energy,
                                         goalId: g.id, action: key, actionMin: useMin, why: why))
                    changes.append("Добавлено «\(title)» — \(why).")
                }
            }
        }
        return (save, changes)
    }

    /// Направления из запроса пользователя — только как предложения на проверку, с числами, которые можно поменять.
    public static func directionProposals() -> [ReviewItem] {
        func w(_ t: String, _ n: Double, _ a: WeeklyAuto) -> WeeklyTarget { WeeklyTarget(title: t, target: n, auto: a) }
        func a(_ t: String, _ m: String, _ e: Int, main: Bool = false) -> DailyAction { DailyAction(title: t, min: m, est: e, main: main) }
        func goal(_ text: String, _ horizon: String, _ desc: String, metric: GoalMetric? = nil, _ weekly: [WeeklyTarget], _ daily: [DailyAction]) -> Goal {
            Goal(title: text, description: desc, horizon: horizon, metric: metric, weekly: weekly, daily: daily)
        }
        let src = "из вашего запроса"
        return [
            ReviewItem(kind: .goal, text: "Доход от 20 000 € в месяц", why: src, template: goal("Доход от 20 000 € в месяц", "YEAR",
                "≈ 4 650 € в неделю. Обновляйте показатель вечером, когда приходят деньги.",
                metric: GoalMetric(name: "Доход в этом месяце", unit: "€", target: 20000), [w("Обновить доход за неделю", 1, .manual)], [])),
            ReviewItem(kind: .goal, text: "GIDROK: развитие и продажи", why: src, template: goal("GIDROK: развитие и продажи", "QUARTER",
                "Продажи — главный рычаг дохода. Числа — стартовые, поправьте под свою воронку.",
                metric: GoalMetric(name: "Сделок закрыто в этом месяце", unit: "шт"),
                [w("Касаний с потенциальными клиентами", 20, .manual), w("Коммерческих предложений", 5, .manual), w("Созвонов и встреч", 3, .manual)],
                [a("4 касания с потенциальными клиентами", "1 касание с клиентом", 60, main: true), a("Обновить воронку продаж GIDROK", "", 10)])),
            ReviewItem(kind: .goal, text: "Сон и физическая форма", why: src, template: goal("Сон и физическая форма", "QUARTER",
                "Сон, шаги и тренировки берутся из раздела «Здоровье» (Apple Health, браслет через Apple Health, импорт или ручной ввод).",
                [w("Ночей со сном ≥ 7 ч", 5, .sleep7), w("Тренировок", 3, .workouts), w("Шагов в день в среднем", 8000, .steps)],
                [a("Тренировка или быстрая прогулка 45 мин", "Прогулка 15 мин", 45), a("Отбой до 23:30, экран убрать за 30 мин", "", 5)])),
            ReviewItem(kind: .goal, text: "Без каннабиса", sensitive: true, why: src, template: goal("Без каннабиса", "QUARTER",
                "Первые 1–2 недели после отказа нередко хуже сон и выше раздражительность — план в эти дни будет бережнее. При тяжёлом состоянии — врач.",
                [w("Дней без употребления", 7, .clean)], [a("Вечером отметить тягу и триггеры", "", 5)]), recovery: "Каннабис"),
            ReviewItem(kind: .goal, text: "Устойчивый режим дня", why: src, template: goal("Устойчивый режим дня", "MONTH",
                "Цикл: утренний план → задачи → вечерняя отметка → поправка завтра.",
                [w("Утренних опросов", 6, .morning), w("Вечерних отметок", 6, .evening)], [])),
        ]
    }
}

// MARK: - Импорт памяти

public enum MemoryImport {
    static let months = ["январ", "феврал", "март", "апрел", "ма[йя]", "июн", "июл", "август", "сентябр", "октябр", "ноябр", "декабр"]

    static func pad(_ s: String) -> String { s.count == 1 ? "0" + s : s }

    static func groups(_ p: String, _ s: String, _ opts: NSRegularExpression.Options = []) -> [String]? {
        guard let m = RX.re(p, opts).firstMatch(in: s, range: RX.ns(s)) else { return nil }
        let ns = s as NSString
        return (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
    }

    /// yyyy-MM-dd или dd.MM.yyyy в начале строки.
    public static func normDate(_ v: String?) -> String? {
        let v = (v ?? "").trimmingCharacters(in: .whitespaces)
        if let g = groups("^(\\d{4})-(\\d{2})-(\\d{2})", v) { return "\(g[1])-\(g[2])-\(g[3])" }
        if let g = groups("^(\\d{1,2})[./](\\d{1,2})[./](\\d{4})", v) { return "\(g[3])-\(pad(g[2]))-\(pad(g[1]))" }
        return nil
    }

    /// Дата, упомянутая в тексте факта.
    public static func factDate(_ t: String) -> String? {
        if let g = groups("(\\d{4})-(\\d{2})-(\\d{2})", t) { return "\(g[1])-\(g[2])-\(g[3])" }
        if let g = groups("(\\d{1,2})\\.(\\d{1,2})\\.(\\d{4})", t) { return "\(g[3])-\(pad(g[2]))-\(pad(g[1]))" }
        if let g = groups("(" + months.joined(separator: "|") + ")\\S*\\s+(20\\d\\d)", t, .caseInsensitive) {
            let i = months.firstIndex { RX.contains("(?i)^" + $0, g[1]) } ?? 0
            return "\(g[2])-\(pad(String(i + 1)))-01"
        }
        if let g = groups("(?:^|[\\s(])(?:в|с|до|на)\\s+(20\\d\\d)\\s*(?:г\\.?|год)", t, .caseInsensitive) { return "\(g[1])-06-30" }
        return nil
    }

    public static func classify(_ t: String) -> ReviewKind {
        let l = t.lowercased()
        if RX.contains("(не могу|нельзя|не ем|не пью|аллерги|ограничен|не раньше|не позже|не работаю|только по|травм|противопоказ|врач запрет|нет времени|не больше)", l) { return .constraint }
        if RX.contains("(цел[ьи]|хочу|планирую|стремлюсь|мечта|достичь|заработ|доход|выручк|€|евро|\\$|запустить|вырасти|увеличить|к концу)", l) { return .goal }
        if RX.contains("(каждый день|ежедневно|по утрам|по вечерам|привычк|обычно|регулярно|раз в неделю|ложусь|встаю|просыпаюсь|тренируюсь|бегаю|медитир|курю|употребля)", l) { return .habit }
        return .fact
    }

    /// Разбор текста или JSON-файла памяти на предложения. Ничего не сохраняет.
    public static func extract(_ raw: String, today: String) -> ReviewBatch {
        let raw = raw.replacingOccurrences(of: "\r", with: "")
        var parts: [(text: String, date: String)] = []
        if let data = raw.data(using: .utf8), let j = try? JSONSerialization.jsonObject(with: data) {
            var arr: [Any] = []
            if let a = j as? [Any] { arr = a } else if let o = j as? JSONDict { arr = (o["memories"] ?? o["items"] ?? o["facts"]) as? [Any] ?? [] }
            for x in arr {
                if let s = x as? String { parts.append((s, "")); continue }
                guard let o = x as? JSONDict else { continue }
                let text = ["content", "text", "memory", "value"].lazy.map { o.str($0) }.first { !$0.isEmpty } ?? ""
                let date = ["updated_at", "updatedAt", "created_at", "createdAt", "date"].lazy.map { o.str($0) }.first { !$0.isEmpty } ?? ""
                parts.append((text, date))
            }
        }
        if parts.isEmpty {
            for line in raw.components(separatedBy: "\n") {
                let l = RX.replace("^\\s*(?:[-*•–]|\\d+[.)])\\s*", line, "")
                for s in RX.split("(?<=[.!?])\\s+(?=[А-ЯЁA-Z])", l) { parts.append((s, "")) }
            }
        }
        var seen = Set<String>()
        var out: [ReviewItem] = []
        var chess = 0
        for p in parts {
            let t = RX.replace("\\s+", p.text.trimmingCharacters(in: .whitespacesAndNewlines), " ")
            if t.count < 6 || RX.contains("^#+\\s", t) { continue }
            if RX.contains("(?i)шахмат|chess", t) { chess += 1; continue }
            let key = t.lowercased()
            if seen.contains(key) { continue }
            seen.insert(key)
            var date = normDate(p.date)
            if date == nil, RX.contains("^\\d{10,13}$", p.date), let n = Double(p.date) {
                date = Days.string(Date(timeIntervalSince1970: p.date.count == 10 ? n : n / 1000))
            }
            if date == nil { date = factDate(t) }
            let age = date.flatMap { Days.daysBetween($0, today) }
            var stale = ""
            if let age, age > 180, let date { stale = "сведения от \(Days.short(date)).\(date.prefix(4)) — старше полугода" }
            else if RX.contains("(?i)(раньше|когда-то|был[аио]?\\s|бросил|в прошлом|давно)", t) { stale = "похоже на прошлое" }
            let sensitive = RX.contains("(?i)(каннаб|марихуан|трав[ауы]\\b|алког|здоров|диагноз|лекарств|терап|депресс|тревожн)", t)
            out.append(ReviewItem(kind: classify(t), text: t, date: date, stale: stale, sensitive: sensitive, accept: stale.isEmpty))
        }
        return ReviewBatch(items: out, chess: chess)
    }

    /// Что сохранить по отмеченным пунктам.
    public struct Applied: Sendable {
        public var goals: [Goal] = []
        public var memories: [MemoryItem] = []
        public var recoveryLabel: String?
    }

    public static func apply(_ items: [ReviewItem]) -> Applied {
        var r = Applied()
        for x in items where x.accept {
            let text = x.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if x.kind == .goal {
                var g = x.template ?? Goal(title: text)
                g.id = 0
                g.title = text
                if x.template == nil {
                    g.description = "Из файла памяти" + (x.date.map { ", \(Days.short($0)).\($0.prefix(4))" } ?? "")
                }
                g.sensitive = x.sensitive
                g.createdAt = nowMillis()
                r.goals.append(g)
                if let rec = x.recovery { r.recoveryLabel = rec }
            } else {
                let cat = x.kind == .habit ? "HABIT" : x.kind == .constraint ? "CONSTRAINT" : "FACT"
                r.memories.append(MemoryItem(category: cat, content: text, source: "IMPORT", sensitive: x.sensitive, pinned: x.kind != .fact, date: x.date))
            }
        }
        return r
    }
}

// MARK: - Импорт здоровья: CSV/JSON и экспорт Apple Health

public struct HealthRow: Equatable, Sendable {
    public var sleepHours: Double?
    public var steps: Double?
    public var workoutMin: Double?
    public var hrAvg: Double?
    public var restingHr: Double?
    public init(sleepHours: Double? = nil, steps: Double? = nil, workoutMin: Double? = nil, hrAvg: Double? = nil, restingHr: Double? = nil) {
        self.sleepHours = sleepHours; self.steps = steps; self.workoutMin = workoutMin; self.hrAvg = hrAvg; self.restingHr = restingHr
    }
    var pairs: [(HealthType, Double?)] {
        [(.sleepHours, sleepHours), (.steps, steps), (.exerciseMin, workoutMin), (.hrAvg, hrAvg), (.hrRest, restingHr)]
    }
}

public enum HealthImport {
    public struct Failure: Error, CustomStringConvertible { public let description: String; public init(_ d: String) { description = d } }

    static func num(_ v: Any?) -> Double? {
        if let n = v as? NSNumber { return n.doubleValue }
        guard let s = v as? String else { return nil }
        let t = s.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\u{00A0}", with: "").replacingOccurrences(of: ",", with: ".")
        guard !t.isEmpty, let d = Double(t), d.isFinite else { return nil }
        return d
    }

    /// Строки `дата;сон;шаги;тренировки;пульс;покой` (заголовок по-русски или по-английски) или JSON-массив.
    public static func parseText(_ text: String) throws -> [String: HealthRow] {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var rows: [String: HealthRow] = [:]
        guard !text.isEmpty else { return rows }
        if text.hasPrefix("[") || text.hasPrefix("{") {
            guard let data = text.data(using: .utf8), let j = try? JSONSerialization.jsonObject(with: data) else { throw Failure("JSON не читается") }
            var arr: [JSONDict] = []
            if let a = j as? [JSONDict] { arr = a }
            else if let o = j as? JSONDict, let days = o["days"] as? JSONDict {
                arr = days.compactMap { k, v in (v as? JSONDict).map { var x = $0; x["date"] = k; return x } }
            } else if let o = j as? JSONDict { arr = [o] }
            for x in arr {
                guard let d = MemoryImport.normDate(x.str("date")) else { continue }
                func f(_ keys: String...) -> Double? { keys.lazy.compactMap { num(x[$0]) }.first }
                rows[d] = HealthRow(sleepHours: f("sleepHours", "sleep"), steps: f("steps"), workoutMin: f("workoutMin", "workout"),
                                    hrAvg: f("hrAvg", "hr", "heartRate"), restingHr: f("restingHr", "resting", "restingHeartRate"))
            }
            return rows
        }
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let sep: Character = lines[0].contains(";") ? ";" : lines[0].contains("\t") ? "\t" : ","
        let alias: [(String, String)] = [("date", "^(дата|date|день|day)"), ("sleepHours", "^(сон|sleep)"), ("steps", "^(шаг|steps)"),
                                         ("workoutMin", "^(трениров|workout|exercise)"), ("restingHr", "^(покой|пульс в покое|resting|rhr)"),
                                         ("hrAvg", "^(пульс|hr|heart)")]
        var cols: [String?] = ["date", "sleepHours", "steps", "workoutMin", "hrAvg", "restingHr"]
        var start = 0
        let head = lines[0].split(separator: sep, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        if MemoryImport.normDate(head.first) == nil {
            cols = head.map { h in alias.first { RX.contains("(?i)" + $0.1, h) }?.0 }
            start = 1
        }
        for l in lines.dropFirst(start) {
            let p = l.split(separator: sep, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            var r = HealthRow()
            var date: String?
            for (i, c) in cols.enumerated() where i < p.count {
                switch c {
                case "date": date = MemoryImport.normDate(p[i])
                case "sleepHours": r.sleepHours = num(p[i])
                case "steps": r.steps = num(p[i])
                case "workoutMin": r.workoutMin = num(p[i])
                case "hrAvg": r.hrAvg = num(p[i])
                case "restingHr": r.restingHr = num(p[i])
                default: break
                }
            }
            if let date { rows[date] = r }
        }
        return rows
    }

    /// Строки по дням → значения для базы. Значения, введённые вручную, импорт не перезаписывает.
    public static func metrics(_ rows: [String: HealthRow], source: String, existing: [HealthMetric], at: Int64 = nowMillis())
        -> (save: [HealthMetric], kept: Int) {
        let manual = Set(existing.filter { $0.source == HealthSource.manual }.map { $0.date + "|" + $0.type })
        var save: [HealthMetric] = []
        var kept = 0
        for (d, r) in rows.sorted(by: { $0.key < $1.key }) {
            guard MemoryImport.normDate(d) == d else { continue }
            for (t, v) in r.pairs {
                guard let v, v.isFinite else { continue }
                if source != HealthSource.manual && manual.contains(d + "|" + t.rawValue) { kept += 1; continue }
                save.append(HealthMetric(date: d, type: t.rawValue, value: (v * 10).rounded() / 10, source: source, updatedAt: at))
            }
        }
        return (save, kept)
    }
}

/// Потоковый разбор export.xml из «Здоровья» по кускам байтов: файл бывает на сотни мегабайт,
/// поэтому в памяти держится только хвост незаконченного тега и дневные суммы.
/// Шаги с iPhone и часов/браслета не складываются — берётся источник с бо́льшей суммой.
/// Сон — фазы «во сне» без «в кровати», перекрытия объединяются, ночь относится к дню пробуждения.
public final class AppleHealthScanner {
    public let since: String
    public private(set) var records = 0
    private var tail: [UInt8] = []
    private var steps: [String: [String: Double]] = [:]
    private var hr: [String: (Double, Int)] = [:]
    private var rhr: [String: (Double, Int)] = [:]
    private var sleep: [String: [String: [(Double, Double)]]] = [:]
    private var workouts: [String: Double] = [:]
    /// Источники (iPhone, Mi Fitness, Apple Watch…), встретившиеся в файле.
    public private(set) var sourceNames = Set<String>()

    public init(since: String) { self.since = since }

    public func feed(_ chunk: Data) {
        tail.append(contentsOf: chunk)
        guard let cut = tail.lastIndex(of: UInt8(ascii: ">")) else { return }
        scan(tail[..<(cut + 1)])
        tail.removeSubrange(..<(cut + 1))
    }

    public func finish() -> [String: HealthRow] {
        if !tail.isEmpty { scan(tail[...]); tail = [] }
        var rows: [String: HealthRow] = [:]
        for (d, o) in steps { rows[d, default: HealthRow()].steps = o.values.max() }
        for (d, v) in hr where v.1 > 0 { rows[d, default: HealthRow()].hrAvg = v.0 / Double(v.1) }
        for (d, v) in rhr where v.1 > 0 { rows[d, default: HealthRow()].restingHr = v.0 / Double(v.1) }
        for (d, o) in sleep {
            let best = o.values.map { Self.union($0) }.max() ?? 0
            if best > 0 { rows[d, default: HealthRow()].sleepHours = best / 3600 }
        }
        for (d, m) in workouts { rows[d, default: HealthRow()].workoutMin = m.rounded() }
        return rows
    }

    /// Суммарная длина объединения интервалов (секунды) — для сна из HealthKit.
    public static func unionSeconds(_ iv: [(Double, Double)]) -> Double { union(iv) }

    /// Суммарная длина объединения интервалов (секунды).
    static func union(_ iv: [(Double, Double)]) -> Double {
        let s = iv.sorted { $0.0 < $1.0 }
        var sum = 0.0
        var cs: Double?, ce: Double?
        for (a, b) in s {
            if let e = ce, a <= e { ce = max(e, b) } else {
                if let x = cs, let e = ce { sum += e - x }
                cs = a; ce = b
            }
        }
        if let x = cs, let e = ce { sum += e - x }
        return sum
    }

    private static let recordTag = Array("Record ".utf8), workoutTag = Array("Workout ".utf8)
    private static let sinceLen = 10

    private func scan(_ buf: ArraySlice<UInt8>) {
        var i = buf.startIndex
        let end = buf.endIndex
        let lt = UInt8(ascii: "<"), gt = UInt8(ascii: ">")
        while i < end {
            guard let p = buf[i...].firstIndex(of: lt) else { return }
            let isRecord = Self.has(buf, at: p + 1, Self.recordTag)
            let isWorkout = !isRecord && Self.has(buf, at: p + 1, Self.workoutTag)
            guard isRecord || isWorkout else { i = p + 1; continue }
            guard let q = buf[p...].firstIndex(of: gt) else { return }
            handle(buf[p...q], workout: isWorkout)
            i = q + 1
        }
    }

    private static func has(_ b: ArraySlice<UInt8>, at i: Int, _ pat: [UInt8]) -> Bool {
        guard i + pat.count <= b.endIndex else { return false }
        for k in 0..<pat.count where b[i + k] != pat[k] { return false }
        return true
    }

    /// Значение атрибута key="…" внутри тега.
    private static func attr(_ tag: ArraySlice<UInt8>, _ key: String) -> String? {
        let pat = Array((" " + key + "=\"").utf8)
        var i = tag.startIndex
        while i + pat.count <= tag.endIndex {
            if has(tag, at: i, pat) {
                let s = i + pat.count
                guard let e = tag[s...].firstIndex(of: UInt8(ascii: "\"")) else { return nil }
                return String(decoding: tag[s..<e], as: UTF8.self)
            }
            i += 1
        }
        return nil
    }

    /// «2026-12-06 23:10:00 +0100» → секунды с 1970.
    static func time(_ s: String) -> Double? {
        let u = Array(s.utf8)
        guard u.count >= 19 else { return nil }
        func n(_ a: Int, _ len: Int) -> Int? {
            var v = 0
            for k in a..<(a + len) { let c = Int(u[k]) - 48; guard c >= 0 && c <= 9 else { return nil }; v = v * 10 + c }
            return v
        }
        guard let y = n(0, 4), let mo = n(5, 2), let d = n(8, 2), let h = n(11, 2), let mi = n(14, 2), let se = n(17, 2) else { return nil }
        var offset = 0
        if u.count >= 25, let oh = n(21, 2), let om = n(23, 2) { offset = (oh * 60 + om) * 60 * (u[20] == UInt8(ascii: "-") ? -1 : 1) }
        // Дни от 1970-01-01 (алгоритм Howard Hinnant).
        let yy = mo <= 2 ? y - 1 : y
        let era = (yy >= 0 ? yy : yy - 399) / 400
        let yoe = yy - era * 400
        let doy = (153 * (mo + (mo > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        let days = era * 146097 + doe - 719468
        return Double(days * 86400 + h * 3600 + mi * 60 + se - offset)
    }

    private func handle(_ tag: ArraySlice<UInt8>, workout: Bool) {
        guard let sd = Self.attr(tag, "startDate"), sd.count >= 10 else { return }
        let day = String(sd.prefix(10))
        guard day >= since else { return }
        if let src = Self.attr(tag, "sourceName") { sourceNames.insert(src) }
        if workout {
            guard let dur = Self.attr(tag, "duration").flatMap(Double.init) else { return }
            let unit = Self.attr(tag, "durationUnit") ?? "min"
            let min = unit == "min" ? dur : (unit == "s" || unit == "sec") ? dur / 60 : (unit == "hr" || unit == "h") ? dur * 60 : dur
            workouts[day, default: 0] += min
            records += 1
            return
        }
        guard let type = Self.attr(tag, "type") else { return }
        switch type {
        case "HKQuantityTypeIdentifierStepCount":
            let src = Self.attr(tag, "sourceName") ?? "?"
            steps[day, default: [:]][src, default: 0] += Self.attr(tag, "value").flatMap(Double.init) ?? 0
            records += 1
        case "HKQuantityTypeIdentifierHeartRate":
            if let v = Self.attr(tag, "value").flatMap(Double.init) { let o = hr[day] ?? (0, 0); hr[day] = (o.0 + v, o.1 + 1); records += 1 }
        case "HKQuantityTypeIdentifierRestingHeartRate":
            if let v = Self.attr(tag, "value").flatMap(Double.init) { let o = rhr[day] ?? (0, 0); rhr[day] = (o.0 + v, o.1 + 1); records += 1 }
        case "HKCategoryTypeIdentifierSleepAnalysis":
            guard let v = Self.attr(tag, "value"), v.contains("Asleep"),
                  let s = Self.time(sd), let e = Self.attr(tag, "endDate").flatMap(Self.time), e > s else { return }
            // Ночь относится к дню пробуждения: конец сна + 6 ч → дата (по местному времени).
            let wake = Days.string(Date(timeIntervalSince1970: e + 6 * 3600))
            let src = Self.attr(tag, "sourceName") ?? "?"
            sleep[wake, default: [:]][src, default: []].append((s, e))
            records += 1
        default:
            break
        }
    }
}
