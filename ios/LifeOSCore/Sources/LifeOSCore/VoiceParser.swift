import Foundation

public struct ParsedInput: Sendable, Equatable {
    public var raw: String
    public var sleepHours: Double? = nil
    public var sleepQuality: Int? = nil
    public var mood: Int? = nil
    public var energy: Int? = nil
    public var stress: Int? = nil
    public var focus: Int? = nil
    public var craving: Int? = nil
    public var tasks: [String] = []

    public var hasMetrics: Bool {
        sleepHours != nil || sleepQuality != nil || mood != nil || energy != nil || stress != nil || focus != nil || craving != nil
    }
}

/// Локальный разбор фразы на русском: показатели самочувствия и задачи. Без сети.
public enum VoiceParser {
    private static let words: [(String, Int)] = [
        ("ноль", 0), ("один", 1), ("одна", 1), ("одну", 1), ("одного", 1), ("два", 2), ("две", 2), ("двух", 2),
        ("три", 3), ("трёх", 3), ("трех", 3), ("четыре", 4), ("четырёх", 4), ("четырех", 4),
        ("пять", 5), ("пяти", 5), ("шесть", 6), ("шести", 6), ("семь", 7), ("семи", 7),
        ("восемь", 8), ("восьми", 8), ("девять", 9), ("девяти", 9), ("десять", 10), ("десяти", 10),
    ]
    private static let wordMap = Dictionary(words, uniquingKeysWith: { a, _ in a })
    private static let num = "(\\d+(?:[.,]\\d+)?|полтора|" + words.map(\.0).joined(separator: "|") + ")"

    private static func toNumber(_ s: String?) -> Double? {
        guard let s, !s.isEmpty else { return nil }
        if s == "полтора" { return 1.5 }
        if let w = wordMap[s] { return Double(w) }
        return Double(s.replacingOccurrences(of: ",", with: "."))
    }

    private static func group(_ m: NSTextCheckingResult, _ i: Int, in s: String) -> String? {
        guard i < m.numberOfRanges, m.range(at: i).location != NSNotFound else { return nil }
        return (s as NSString).substring(with: m.range(at: i))
    }

    private static func metric(_ text: String, _ names: String) -> Int? {
        let re = RX.re("(?:\(names))\\s*(?:на|—|-|:|около|примерно)?\\s*\(num)(?:\\s*(?:из|/)\\s*\(num))?")
        guard let m = re.firstMatch(in: text, range: RX.ns(text)), let v = toNumber(group(m, 1, in: text)) else { return nil }
        let den = toNumber(group(m, 2, in: text))
        let scaled = (den != nil && den! > 0 && den! != 10) ? v / den! * 10 : v
        return min(max(Fmt.round(scaled), 0), 10)
    }

    private static let taskTrigger = "(?:нужно|надо|необходимо|не забыть|не забудь|планирую|запланировать|задачи?:?|сделать:)\\s+"

    public static func parse(_ input: String) -> ParsedInput {
        let text = input.lowercased().replacingOccurrences(of: "ё", with: "е").trimmingCharacters(in: .whitespacesAndNewlines)
        var sleepHours: Double? = nil
        let sre = RX.re("спал[аи]?\\s*(?:около|примерно|всего|только|часов|часа)?\\s*\(num)\\s*час")
        if let m = sre.firstMatch(in: text, range: RX.ns(text)) { sleepHours = toNumber(group(m, 1, in: text)) }
        let quality: Int?
        if RX.contains("не выспал|плохо спал|бессонниц|почти не спал|мало спал|ужасно спал", text) { quality = 3 }
        else if RX.contains("отлично спал|прекрасно спал|отлично выспал", text) { quality = 9 }
        else if RX.contains("хорошо спал|выспал", text) { quality = 8 }
        else if RX.contains("нормально спал|неплохо спал", text) { quality = 6 }
        else { quality = nil }

        return ParsedInput(
            raw: input.trimmingCharacters(in: .whitespacesAndNewlines),
            sleepHours: sleepHours.map { min(max($0, 0), 16) },
            sleepQuality: quality,
            mood: metric(text, "настроени[еяю]"),
            energy: metric(text, "энерги[яию]|бодрость"),
            stress: metric(text, "стресс|напряжени[ея]|тревог[аи]"),
            focus: metric(text, "фокус|концентраци[яию]"),
            craving: metric(text, "тяга|желание выпить"),
            tasks: extractTasks(input)
        )
    }

    private static func isVerbStart(_ s: String) -> Bool {
        guard let first = s.trimmingCharacters(in: .whitespaces).split(whereSeparator: { $0.isWhitespace }).first?.lowercased() else { return false }
        return first.hasSuffix("ть") || first.hasSuffix("ти") || first.hasSuffix("чь") || first.hasSuffix("ться") || first.hasSuffix("тись")
    }

    public static func extractTasks(_ input: String) -> [String] {
        let lower = input.lowercased()
        let ns = input as NSString
        let matches = RX.re(taskTrigger).matches(in: lower, range: RX.ns(lower))
        if matches.isEmpty { return [] }
        var result: [String] = []
        let endRe = RX.re("[.!?\\n]")
        for (i, m) in matches.enumerated() {
            let start = m.range.location + m.range.length
            let nextTrigger = i + 1 < matches.count ? matches[i + 1].range.location : ns.length
            let sentenceEnd = endRe.firstMatch(in: input, range: NSRange(location: start, length: ns.length - start))?.range.location ?? ns.length
            let end = min(nextTrigger, sentenceEnd)
            if start >= end { continue }
            let chunk = ns.substring(with: NSRange(location: start, length: end - start))
            let pieces = RX.split(",\\s*|;\\s*|\\s+и\\s+|\\s+а также\\s+|\\s+потом\\s+", chunk)
                .map { p -> String in
                    var t = p.trimmingCharacters(in: .whitespacesAndNewlines)
                    while let l = t.last, ",.;".contains(l) { t.removeLast() }
                    return t
                }
                .map { RX.replace("^(?:(?:потом|затем|а также|также|ещё|еще|и|а)\\s+)+", $0, "", [.caseInsensitive]) }
                .filter { $0.count >= 3 }
            var merged: [String] = []
            for p in pieces {
                if !merged.isEmpty && !isVerbStart(p) { merged[merged.count - 1] += " и " + p } else { merged.append(p) }
            }
            result += merged.map { $0.capitalizedFirst() }
        }
        var seen = Set<String>()
        return result.filter { seen.insert($0).inserted }
    }
}
