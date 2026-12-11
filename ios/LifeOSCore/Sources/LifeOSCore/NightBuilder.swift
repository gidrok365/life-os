import Foundation

/// Собирает отрезки из Здоровья в ночи.
public struct NightBuilder: Sendable {
    public let calendar: Calendar

    public init(calendar: Calendar) {
        self.calendar = calendar
    }

    /// Дата ночи для момента окончания сна: (D−1 18:00; D 18:00] → D.
    public func nightId(forEnd end: Date) -> String {
        ""
    }

    public func nights(from samples: [SleepSample], preferredSource: String?) -> [SleepNight] {
        []
    }
}
