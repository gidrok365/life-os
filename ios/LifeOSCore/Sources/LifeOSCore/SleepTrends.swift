import Foundation

public struct SleepTrend: Equatable, Sendable {
    public var nights: Int
    public var avgAsleep: TimeInterval?
    /// Средний отбой в минутах от 18:00 (полночь = 360).
    public var avgBedtimeMinutesFrom18: Double?
    /// Стандартное отклонение отбоя в минутах.
    public var bedtimeSpreadMinutes: Double?
    public var avgEfficiency: Double?

    public init(nights: Int, avgAsleep: TimeInterval?, avgBedtimeMinutesFrom18: Double?,
                bedtimeSpreadMinutes: Double?, avgEfficiency: Double?) {
        self.nights = nights
        self.avgAsleep = avgAsleep
        self.avgBedtimeMinutesFrom18 = avgBedtimeMinutesFrom18
        self.bedtimeSpreadMinutes = bedtimeSpreadMinutes
        self.avgEfficiency = avgEfficiency
    }
}

public enum SleepTrends {
    public static func trend(_ nights: [SleepNight], days: Int, endingOn: String, calendar: Calendar) -> SleepTrend {
        SleepTrend(nights: -1, avgAsleep: nil, avgBedtimeMinutesFrom18: nil, bedtimeSpreadMinutes: nil, avgEfficiency: nil)
    }

    public static func clock(fromMinutesSince18 minutes: Double) -> String {
        ""
    }
}
