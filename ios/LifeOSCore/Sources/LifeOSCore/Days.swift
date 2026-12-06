import Foundation

/// Даты в формате yyyy-MM-dd (как в Android-версии) и время в минутах от полуночи.
public enum Days {
    public static let ru = Locale(identifier: "ru_RU")

    public static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.locale = ru
        c.timeZone = .current
        c.firstWeekday = 2
        return c
    }

    private static func formatter(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = pattern == "yyyy-MM-dd" ? Locale(identifier: "en_US_POSIX") : ru
        f.timeZone = .current
        f.dateFormat = pattern
        return f
    }

    public static func string(_ d: Date) -> String { formatter("yyyy-MM-dd").string(from: d) }
    public static func parse(_ s: String) -> Date? { formatter("yyyy-MM-dd").date(from: s) }

    public static func today(_ now: Date = Date()) -> String { string(now) }
    public static func add(_ date: String, days n: Int) -> String {
        guard let d = parse(date), let r = calendar.date(byAdding: .day, value: n, to: d) else { return date }
        return string(r)
    }
    public static func tomorrow(_ now: Date = Date()) -> String { add(today(now), days: 1) }
    public static func daysAgo(_ n: Int, from now: Date = Date()) -> String { add(today(now), days: -n) }

    public static func nowMin(_ now: Date = Date()) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: now)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    public static func hm(_ m: Int) -> String {
        String(format: "%02d:%02d", Swift.min(Swift.max(m / 60, 0), 23), ((m % 60) + 60) % 60)
    }

    /// Понедельник недели, к которой относится дата.
    public static func weekStart(_ date: String) -> String {
        guard let d = parse(date) else { return date }
        let wd = calendar.component(.weekday, from: d) // 1 = вс
        let shift = (wd + 5) % 7
        return add(date, days: -shift)
    }

    public static func monthStart(_ date: String) -> String { String(date.prefix(7)) + "-01" }

    /// Номер дня недели ISO: 1 = понедельник … 7 = воскресенье.
    public static func isoWeekday(_ date: String) -> Int? {
        guard let d = parse(date) else { return nil }
        let wd = calendar.component(.weekday, from: d)
        return wd == 1 ? 7 : wd - 1
    }

    public static let weekdayNames = ["понедельник", "вторник", "среда", "четверг", "пятница", "суббота", "воскресенье"]

    /// «6 декабря, воскресенье»
    public static func pretty(_ date: String) -> String {
        guard let d = parse(date) else { return date }
        return formatter("d MMMM").string(from: d) + ", " + formatter("EEEE").string(from: d)
    }

    /// «06.12»
    public static func short(_ date: String) -> String {
        guard date.count >= 10 else { return date }
        let p = date.split(separator: "-")
        return p.count == 3 ? "\(p[2]).\(p[1])" : date
    }

    public static func daysBetween(_ a: String, _ b: String) -> Int? {
        guard let da = parse(a), let db = parse(b) else { return nil }
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: da), to: calendar.startOfDay(for: db)).day
    }

    public static func greeting(_ nowMin: Int) -> String {
        switch nowMin {
        case 240..<720: "Доброе утро"
        case 720..<1020: "Добрый день"
        case 1020..<1380: "Добрый вечер"
        default: "Доброй ночи"
        }
    }

    /// Дата + минуты → Date (для уведомлений).
    public static func date(_ day: String, minutes: Int) -> Date? {
        guard let d = parse(day) else { return nil }
        return calendar.date(byAdding: .minute, value: minutes, to: calendar.startOfDay(for: d))
    }
}

// MARK: - Текстовые утилиты

enum RX {
    static func re(_ p: String, _ opts: NSRegularExpression.Options = []) -> NSRegularExpression {
        // Шаблоны статические: ошибка — это баг в коде, ловится тестами.
        try! NSRegularExpression(pattern: p, options: opts)
    }
    static func ns(_ s: String) -> NSRange { NSRange(location: 0, length: (s as NSString).length) }
    static func contains(_ p: String, _ s: String) -> Bool { re(p).firstMatch(in: s, range: ns(s)) != nil }
    static func replace(_ p: String, _ s: String, _ with: String, _ opts: NSRegularExpression.Options = []) -> String {
        re(p, opts).stringByReplacingMatches(in: s, range: ns(s), withTemplate: with)
    }
    static func split(_ p: String, _ s: String) -> [String] {
        let ns = s as NSString
        var out: [String] = []
        var last = 0
        for m in re(p).matches(in: s, range: RX.ns(s)) {
            out.append(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
            last = m.range.location + m.range.length
        }
        out.append(ns.substring(from: last))
        return out
    }
}

/// Число с одним/двумя знаками и русской запятой.
public enum Fmt {
    public static func f1(_ v: Double) -> String { String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",") }
    public static func f2(_ v: Double) -> String { String(format: "%.2f", v).replacingOccurrences(of: ".", with: ",") }
    /// 7.0 → «7», 6.5 → «6,5»
    public static func compact(_ v: Double) -> String {
        v.rounded() == v ? String(Int(v)) : f1(v)
    }
    /// Округление как Math.round в Java (половина — вверх).
    public static func round(_ v: Double) -> Int { Int((v + 0.5).rounded(.down)) }
}

extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    func capitalizedFirst() -> String { prefix(1).uppercased() + dropFirst() }
}
