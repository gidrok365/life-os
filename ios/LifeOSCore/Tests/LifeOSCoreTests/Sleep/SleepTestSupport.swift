import Foundation
@testable import LifeOSCore

/// Календарь и даты для тестов: Europe/Warsaw, как у владельца.
enum T {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Warsaw")!
        c.locale = Locale(identifier: "ru_RU")
        return c
    }()

    nonisolated(unsafe) private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    /// "2026-12-10 23:30" в местном времени.
    static func d(_ s: String) -> Date {
        guard let date = formatter.date(from: s) else { fatalError("bad test date \(s)") }
        return date
    }

    static func s(_ start: String, _ end: String, _ stage: SleepStage, _ source: String = "Mi Fitness") -> SleepSample {
        SleepSample(start: d(start), end: d(end), stage: stage, source: source)
    }

    static let hour: TimeInterval = 3600
}
