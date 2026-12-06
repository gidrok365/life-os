import Foundation

public enum DayMode: String, Sendable, CaseIterable {
    case peak = "PEAK", normal = "NORMAL", gentle = "GENTLE"

    public var title: String {
        switch self {
        case .peak: "Пиковый режим"
        case .normal: "Обычный режим"
        case .gentle: "Бережный режим"
        }
    }
    public var factor: Double {
        switch self {
        case .peak: 1.0
        case .normal: 0.85
        case .gentle: 0.6
        }
    }
    public var hint: String {
        switch self {
        case .peak: "Ресурс высокий — ставьте сложное на утро"
        case .normal: "Ровный день: главные задачи до обеда, перерывы по расписанию"
        case .gentle: "Ресурс снижен — меньше задач, больше пауз и сна"
        }
    }
}

public struct DayContext: Sendable {
    public var checkIn: CheckIn?
    public var health: [String: Double]
    public var recovery: RecoveryLog?
    public var recoveryEnabled: Bool
    public var tasksToday: [TaskItem]
    public var daysSinceJournal: Int?
    public var nowMin: Int

    public init(checkIn: CheckIn?, health: [String: Double] = [:], recovery: RecoveryLog? = nil, recoveryEnabled: Bool = false,
                tasksToday: [TaskItem] = [], daysSinceJournal: Int? = nil, nowMin: Int = 12 * 60) {
        self.checkIn = checkIn; self.health = health; self.recovery = recovery; self.recoveryEnabled = recoveryEnabled
        self.tasksToday = tasksToday; self.daysSinceJournal = daysSinceJournal; self.nowMin = nowMin
    }
}

/// Локальный алгоритм LIFE OS: работает полностью офлайн, без внешних API.
/// Использует только правила и простую статистику — никаких выдуманных данных.
public enum LocalEngine {

    /// Индекс готовности 0…100 или nil, если данных нет вообще.
    public static func readiness(_ c: CheckIn?, health: [String: Double] = [:]) -> Int? {
        var parts: [(Double, Double)] = []
        func clamp(_ v: Double) -> Double { min(max(v, 0), 1) }
        if let s = c?.sleepHours ?? health[HealthType.sleepHours.rawValue] { parts.append((clamp((s - 4) / 4), 25)) }
        if let v = c?.sleepQuality { parts.append((clamp(Double(v - 1) / 9), 15)) }
        if let v = c?.energy { parts.append((clamp(Double(v - 1) / 9), 25)) }
        if let v = c?.mood { parts.append((clamp(Double(v - 1) / 9), 15)) }
        if let v = c?.stress { parts.append((clamp(Double(10 - v) / 9), 20)) }
        if parts.isEmpty { return nil }
        let score = parts.reduce(0) { $0 + $1.0 * $1.1 } / parts.reduce(0) { $0 + $1.1 } * 100
        return min(max(Fmt.round(score), 0), 100)
    }

    public static func mode(_ score: Int?) -> DayMode {
        guard let s = score else { return .normal }
        if s >= 75 { return .peak }
        if s >= 50 { return .normal }
        return .gentle
    }

    public static func readinessLabel(_ score: Int?) -> String {
        guard let s = score else { return "Нет данных — пройдите утренний опрос" }
        if s >= 75 { return "Высокая готовность" }
        if s >= 50 { return "Средняя готовность" }
        return "Низкая готовность"
    }

    public static func recommendations(_ ctx: DayContext) -> [String] {
        var out: [String] = []
        let c = ctx.checkIn
        let sleep = c?.sleepHours ?? ctx.health[HealthType.sleepHours.rawValue]
        let score = readiness(c, health: ctx.health)
        let open = ctx.tasksToday.filter { !$0.done }
        let load = open.reduce(0) { $0 + $1.estimateMin }

        if c == nil || !(c!.morningDone) { out.append("Начните с утреннего опроса — без него план строится по средним значениям.") }
        if let s = sleep, s < 6 { out.append("Сон меньше 6 часов: сложные задачи — в первые 3 часа после подъёма, вечером — ранний отбой, без кофеина после 14:00.") }
        if (c?.stress ?? 0) >= 7 { out.append("Стресс высокий: 5 минут медленного дыхания (вдох 4 с, выдох 6 с) перед первой задачей и короткая прогулка после обеда.") }
        if (c?.energy ?? 10) <= 4 { out.append("Энергия низкая: начните с одной лёгкой задачи на 15 минут, чтобы запустить день.") }
        if let s = score, s < 50, open.count > 3 { out.append("Бережный режим: оставьте 3 главные задачи, остальное перенесите на завтра.") }
        if load > 6 * 60 { out.append("На сегодня запланировано \(load / 60) ч работы — это больше реальной ёмкости дня. Перенесите часть задач.") }
        if !open.isEmpty && !open.contains(where: { $0.priority == 3 }) { out.append("Отметьте одну задачу как главную (высокий приоритет) — план поставит её на пик энергии.") }
        if ctx.recoveryEnabled && (ctx.recovery?.craving ?? 0) >= 6 { out.append("Тяга высокая: заранее решите, что сделаете в момент пика (вода, прогулка, звонок близкому). Пик обычно проходит за 15–30 минут.") }
        if let d = ctx.daysSinceJournal, d >= 3 { out.append("Вы не писали в дневник \(d) дн. Две строки вечером помогают замечать закономерности.") }
        if let steps = ctx.health[HealthType.steps.rawValue], steps < 4000, ctx.nowMin > 15 * 60 {
            out.append("Сегодня \(Int(steps)) шагов — 20 минут ходьбы до вечера заметно улучшат сон.")
        }
        if out.isEmpty { out.append("Показатели ровные. Держите ритм: главная задача до обеда, перерыв каждые 90 минут.") }
        return Array(out.prefix(5))
    }

    public static func pearson(_ xs: [Double], _ ys: [Double]) -> Double? {
        guard xs.count == ys.count, xs.count >= 5 else { return nil }
        let mx = xs.reduce(0, +) / Double(xs.count), my = ys.reduce(0, +) / Double(ys.count)
        var num = 0.0, dx = 0.0, dy = 0.0
        for i in xs.indices {
            let a = xs[i] - mx, b = ys[i] - my
            num += a * b; dx += a * a; dy += b * b
        }
        if dx == 0 || dy == 0 { return nil }
        return num / (dx * dy).squareRoot()
    }

    private static func avg(_ v: [Double]) -> Double { v.reduce(0, +) / Double(v.count) }

    /// Закономерности по реальной истории. Нужна минимум неделя данных.
    public static func patterns(_ history: [CheckIn], tasks: [TaskItem]) -> [String] {
        var out: [String] = []
        let sm = history.filter { $0.sleepHours != nil && $0.mood != nil }
        if sm.count >= 7 {
            if let r = pearson(sm.map { $0.sleepHours! }, sm.map { Double($0.mood!) }), abs(r) >= 0.3 {
                out.append(r > 0
                    ? "Сон и настроение связаны (r=\(Fmt.f2(r))): в дни с бо́льшим сном настроение выше."
                    : "Необычно: больше сна — ниже настроение (r=\(Fmt.f2(r))). Возможно, долгий сон бывает после тяжёлых дней.")
            }
            let short = sm.filter { $0.sleepHours! < 6.5 }.compactMap { $0.mood }.map(Double.init)
            let long = sm.filter { $0.sleepHours! >= 6.5 }.compactMap { $0.mood }.map(Double.init)
            if short.count >= 2 && long.count >= 2 {
                out.append("Среднее настроение: \(Fmt.f1(avg(short))) при сне < 6,5 ч и \(Fmt.f1(avg(long))) при сне ≥ 6,5 ч.")
            }
        }
        let se = history.filter { $0.stress != nil && $0.energy != nil }
        if se.count >= 7, let r = pearson(se.map { Double($0.stress!) }, se.map { Double($0.energy!) }), r <= -0.3 {
            out.append("Высокий стресс у вас забирает энергию (r=\(Fmt.f2(r))).")
        }
        var byDow: [Int: [Double]] = [:]
        for c in history { if let m = c.mood, let d = Days.isoWeekday(c.date) { byDow[d, default: []].append(Double(m)) } }
        if byDow.count >= 5 && history.count >= 14 {
            let avgs = byDow.mapValues { avg($0) }
            if let best = avgs.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }),
               let worst = avgs.min(by: { $0.value < $1.value || ($0.value == $1.value && $0.key < $1.key) }),
               best.key != worst.key {
                out.append("Лучший день недели по настроению — \(Days.weekdayNames[best.key - 1]), сложнее всего — \(Days.weekdayNames[worst.key - 1]).")
            }
        }
        let dated = tasks.filter { $0.date != nil }
        if dated.count >= 10 {
            let rate = dated.filter(\.done).count * 100 / dated.count
            out.append("Выполняется \(rate)% запланированных задач.")
            let heavy = dated.filter { $0.energy == 3 }
            if heavy.count >= 4 {
                let hr = heavy.filter(\.done).count * 100 / heavy.count
                if hr + 15 < rate { out.append("Тяжёлые задачи выполняются реже (\(hr)%) — их стоит дробить на шаги по 30–45 минут.") }
            }
        }
        return out
    }

    public static func summary(title: String, checkIns: [CheckIn], tasks: [TaskItem], journalCount: Int,
                               recovery: [RecoveryLog], recoveryEnabled: Bool) -> String {
        var s = title + "\n"
        func a(_ f: (CheckIn) -> Double?) -> String {
            let v = checkIns.compactMap(f)
            return v.isEmpty ? "—" : Fmt.f1(avg(v))
        }
        s += "Опросов: \(checkIns.filter(\.morningDone).count) утренних, \(checkIns.filter(\.eveningDone).count) вечерних.\n"
        s += "Средние: сон \(a { $0.sleepHours }) ч, настроение \(a { $0.mood.map(Double.init) }), энергия \(a { $0.energy.map(Double.init) }), стресс \(a { $0.stress.map(Double.init) }), оценка дня \(a { $0.dayRating.map(Double.init) }).\n"
        let planned = tasks.filter { $0.date != nil }
        if !planned.isEmpty { s += "Задачи: выполнено \(planned.filter(\.done).count) из \(planned.count).\n" }
        s += "Записей в дневнике: \(journalCount).\n"
        if recoveryEnabled && !recovery.isEmpty {
            let cr = recovery.compactMap { $0.craving }.map(Double.init)
            s += "Восстановление: срывов \(recovery.filter(\.lapse).count), средняя тяга \(cr.isEmpty ? "—" : Fmt.f1(avg(cr))).\n"
        }
        let wins = checkIns.map(\.wins).filter { !$0.isBlank }.prefix(3)
        if !wins.isEmpty { s += "Победы: " + wins.joined(separator: "; ") + "\n" }
        let lessons = checkIns.map(\.lessons).filter { !$0.isBlank }.prefix(3)
        if !lessons.isEmpty { s += "Уроки: " + lessons.joined(separator: "; ") + "\n" }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Ответ ассистента без ИИ: распознаёт намерение по ключевым словам.
    public static func chatReply(_ question: String, ctx: DayContext, patterns: [String], lastSummary: String?) -> String {
        let q = question.lowercased()
        let score = readiness(ctx.checkIn, health: ctx.health)
        if let alert = Safety.checkText(question) { return alert.title + ". " + alert.message }
        func any(_ w: [String]) -> Bool { w.contains { q.contains($0) } }
        if any(["план", "задач", "что делать", "сегодня"]) {
            let open = ctx.tasksToday.filter { !$0.done }.sorted { $0.priority > $1.priority }
            if open.isEmpty { return "На сегодня задач нет. Добавьте 1–3 главные задачи во вкладке «План» — я расставлю их по времени с учётом вашего состояния." }
            var r = "Режим дня: \(mode(score).title). \(mode(score).hint).\nГлавное сейчас:\n"
            r += open.prefix(3).map { "• \($0.title) (~\($0.estimateMin) мин)" }.joined(separator: "\n")
            if open.count > 3 { r += "\nЕщё \(open.count - 3) задач(и) — при нехватке времени перенесите их." }
            return r
        }
        if any(["как я", "состояни", "самочувств", "готовност"]) {
            guard let s = score else { return "Сегодняшних данных пока нет. Пройдите утренний опрос — это займёт минуту." }
            return "Индекс готовности: \(s)/100 — \(readinessLabel(s).lowercased()). \(mode(s).hint)."
        }
        if any(["недел", "итог", "сводк", "месяц"]) {
            return lastSummary ?? "Сводок пока нет — они появляются после недели использования (раздел «Аналитика»)."
        }
        if any(["закономер", "паттерн", "анализ"]) {
            return patterns.isEmpty ? "Для закономерностей нужно хотя бы 7 дней опросов. Продолжайте отмечаться утром и вечером."
                : patterns.map { "• \($0)" }.joined(separator: "\n")
        }
        if any(["совет", "рекоменд", "что улучш", "помоги"]) {
            return recommendations(ctx).map { "• \($0)" }.joined(separator: "\n")
        }
        return "Это локальный режим без ИИ: я отвечаю по вашим данным на устройстве. Спросите: «план на сегодня», «как я», «закономерности», «итоги недели», «совет». Чтобы сохранить факт о себе, начните сообщение со слова «запомни»."
    }
}
