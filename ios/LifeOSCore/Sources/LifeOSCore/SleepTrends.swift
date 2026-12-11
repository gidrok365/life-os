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
    /// Ночи с датой в (endingOn − days; endingOn].
    public static func window(_ nights: [SleepNight], days: Int, endingOn: String, calendar: Calendar) -> [SleepNight] {
        guard let end = date(endingOn, calendar: calendar),
              let startDay = calendar.date(byAdding: .day, value: -(days - 1), to: end) else { return [] }
        let start = NightBuilder.dayString(startDay, calendar: calendar)
        return nights.filter { $0.id >= start && $0.id <= endingOn }
    }

    public static func trend(_ nights: [SleepNight], days: Int, endingOn: String, calendar: Calendar) -> SleepTrend {
        let inWindow = window(nights, days: days, endingOn: endingOn, calendar: calendar)
        let slept = inWindow.filter { !$0.inBedOnly && $0.asleep > 0 }
        let bedtimes = inWindow.map { minutesSince18($0.bedtime, calendar: calendar) }
        let efficiencies = inWindow.compactMap(\.efficiency)

        let avgBed = mean(bedtimes)
        var spread: Double?
        if let avgBed {
            spread = (bedtimes.map { ($0 - avgBed) * ($0 - avgBed) }.reduce(0, +) / Double(bedtimes.count)).squareRoot()
        }
        return SleepTrend(nights: inWindow.count,
                          avgAsleep: mean(slept.map(\.asleep)),
                          avgBedtimeMinutesFrom18: avgBed,
                          bedtimeSpreadMinutes: spread,
                          avgEfficiency: mean(efficiencies))
    }

    /// "HH:mm" для минут от 18:00.
    public static func clock(fromMinutesSince18 minutes: Double) -> String {
        let total = (Int((minutes + 18 * 60).rounded()) % 1440 + 1440) % 1440
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    /// Минуты от предыдущих 18:00 (0…1439).
    public static func minutesSince18(_ date: Date, calendar: Calendar) -> Double {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        return Double((m - 18 * 60 + 1440) % 1440)
    }

    private static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    private static func date(_ id: String, calendar: Calendar) -> Date? {
        let parts = id.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
