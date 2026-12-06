import Foundation

public struct ContextData: Sendable {
    public var userName = ""
    public var checkIns: [CheckIn] = []
    public var tasksToday: [TaskItem] = []
    public var goals: [Goal] = []
    public var memories: [MemoryItem] = []
    public var summaries: [Summary] = []
    public var recommendations: [Recommendation] = []
    public var journal: [JournalEntry] = []
    public var health: [HealthMetric] = []
    public var recovery: [RecoveryLog] = []
    public var recoveryLabel = ""
    public var patterns: [String] = []
    public init() {}
}

/// Собирает компактный релевантный контекст для ИИ. Никогда не отправляет всю базу:
/// только последние записи, сводки и воспоминания, подходящие к вопросу,
/// и только из разрешённых пользователем категорий.
public enum ContextBuilder {
    public static let maxChars = 7000

    static func stems(_ text: String) -> Set<String> {
        Set(RX.split("[^\\p{L}\\p{N}]+", text.lowercased()).filter { $0.count >= 4 }.map { String($0.prefix(5)) })
    }

    public static func relevantMemories(_ memories: [MemoryItem], question: String, limit: Int = 12) -> [MemoryItem] {
        let q = stems(question)
        return memories.map { m -> (MemoryItem, Int) in
            let overlap = stems(m.content).filter { q.contains($0) }.count
            return (m, overlap * 3 + (m.pinned ? 5 : 0) + (m.category == "PREFERENCE" ? 1 : 0))
        }
        .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.updatedAt > $1.0.updatedAt }
        .prefix(limit).map(\.0)
    }

    private static func n(_ v: Int?) -> String { v.map(String.init) ?? "—" }

    public static func build(_ data: ContextData, allowed: Set<DataCategory>, question: String, today: String) -> String {
        var sb = "Сегодня: \(Days.pretty(today))\n"
        if !data.userName.isBlank { sb += "Пользователь: \(data.userName)\n" }

        if allowed.contains(.checkins) && !data.checkIns.isEmpty {
            sb += "\n## Опросы за последние дни (сон ч / качество сна / энергия / настроение / стресс, шкала 1-10)\n"
            for c in data.checkIns.suffix(7) {
                sb += "\(c.date): сон \(c.sleepHours.map(Fmt.compact) ?? "—")/\(n(c.sleepQuality)), энергия \(n(c.energy)), настроение \(n(c.mood)), стресс \(n(c.stress))"
                if let r = c.dayRating { sb += ", оценка дня \(r)" }
                if !c.morningIntention.isBlank { sb += ", намерение: \(c.morningIntention.prefix(80))" }
                sb += "\n"
            }
            if let r = LocalEngine.readiness(data.checkIns.last { $0.date == today }) { sb += "Индекс готовности сегодня: \(r)/100\n" }
        }
        if allowed.contains(.tasksGoals) {
            if !data.tasksToday.isEmpty {
                sb += "\n## Задачи на сегодня\n"
                for t in data.tasksToday {
                    sb += "- [\(t.done ? "x" : " ")] \(t.title) (приоритет \(t.priority), ~\(t.estimateMin) мин\(t.startMin.map { ", в \(Days.hm($0))" } ?? ""))\n"
                }
            }
            let goals = data.goals.filter { !$0.archived }
            if !goals.isEmpty {
                sb += "\n## Цели\n"
                for g in goals.prefix(8) { sb += "- \(g.title) [\(g.horizon)] прогресс \(g.progress)%\n" }
            }
        }
        if allowed.contains(.summaries) {
            if !data.summaries.isEmpty {
                sb += "\n## Сводки\n"
                for s in data.summaries.prefix(3) { sb += String(s.text.prefix(600)) + "\n" }
            }
            if !data.patterns.isEmpty {
                sb += "\n## Выявленные закономерности\n"
                for p in data.patterns { sb += "- \(p)\n" }
            }
            let rated = data.recommendations.filter { $0.reaction != nil }.prefix(6)
            if !rated.isEmpty {
                sb += "\n## Реакция на прошлые рекомендации\n"
                for r in rated {
                    let x = r.reaction == "HELPFUL" ? "полезно" : r.reaction == "DONE" ? "выполнил" : "не подошло"
                    sb += "- \(r.text.prefix(120)) → \(x)\n"
                }
            }
        }
        if allowed.contains(.memory) {
            let includeSensitive = allowed.contains(.journal)
            let mems = relevantMemories(data.memories.filter { includeSensitive || !$0.sensitive }, question: question)
            if !mems.isEmpty {
                sb += "\n## Память о пользователе\n"
                for m in mems { sb += "- \(m.content.prefix(200))\n" }
            }
        }
        if allowed.contains(.health) && !data.health.isEmpty {
            sb += "\n## Данные здоровья (реальные, из Apple Health или ручного ввода)\n"
            let byDate = Dictionary(grouping: data.health, by: \.date)
            for d in byDate.keys.sorted().suffix(5) {
                sb += d + ": " + byDate[d]!.sorted { $0.type < $1.type }.map { "\($0.type)=\(String(format: "%.1f", $0.value))" }.joined(separator: ", ") + "\n"
            }
        }
        if allowed.contains(.recovery) && !data.recovery.isEmpty {
            sb += "\n## Восстановление (\(data.recoveryLabel))\n"
            for r in data.recovery.suffix(7) {
                sb += "\(r.date): тяга \(n(r.craving)), срыв \(r.lapse ? "да" : "нет")"
                if !r.triggers.isBlank { sb += ", триггеры: \(r.triggers.prefix(80))" }
                sb += "\n"
            }
        }
        if allowed.contains(.journal) && !data.journal.isEmpty {
            sb += "\n## Последние записи дневника\n"
            for e in data.journal.prefix(5) { sb += "\(e.date): \(e.text.prefix(300))\n" }
        }
        return sb.count > maxChars ? String(sb.prefix(maxChars)) + "\n…(контекст сокращён)" : sb
    }

    public static let systemPrompt = """
    Ты — личный ассистент приложения LIFE OS. Отвечай по-русски, коротко и конкретно, без мотивационных клише.
    Опирайся только на данные из контекста; если данных нет — так и скажи, ничего не выдумывай.
    Ты не врач и не ставишь диагнозы. Если в данных есть признаки опасных симптомов, мыслей о самоповреждении
    или тяжёлой абстиненции (судороги, галлюцинации, спутанность сознания, боль в груди) — первым делом
    посоветуй немедленно обратиться за медицинской помощью (112), и только потом всё остальное.
    Рекомендации давай списком из 2–5 пунктов, каждый — одно действие на сегодня.
    Если ты узнал из сообщения пользователя устойчивый факт о нём (предпочтение, цель, важное обстоятельство),
    добавь в самом конце отдельную строку в формате: [[ЗАПОМНИТЬ: короткий факт]]. Не более двух таких строк.
    """

    private static let memoryTag = "\\[\\[ЗАПОМНИТЬ:\\s*(.+?)]]"

    public static func extractMemorySuggestions(_ reply: String) -> (clean: String, memories: [String]) {
        let re = RX.re(memoryTag)
        let found = re.matches(in: reply, range: RX.ns(reply)).map {
            (reply as NSString).substring(with: $0.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
        let clean = RX.replace(memoryTag, reply, "").trimmingCharacters(in: .whitespacesAndNewlines)
        return (clean, Array(found.prefix(2)))
    }

    public static func splitRecommendations(_ text: String) -> [String] {
        Array(text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("-") || $0.hasPrefix("•") || $0.hasPrefix("*") || RX.contains("^\\d+[.)]", $0) }
            .map { RX.replace("^(?:[-•*]|\\d+[.)])\\s*", $0, "").replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces) }
            .filter { $0.count > 3 }
            .prefix(5))
    }
}
