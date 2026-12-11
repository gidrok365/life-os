import Foundation

/// Ручные ночи, хранятся в JSON-файле на устройстве.
public final class ManualSleepStore: @unchecked Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func all() -> [SleepNight] { [] }

    public func save(_ night: SleepNight) throws {}

    public func delete(id: String) throws {}

    public static func manualNight(bedtime: Date, wake: Date, quality: Int?, calendar: Calendar) -> SleepNight {
        SleepNight(id: "", bedtime: bedtime, wake: wake, asleep: 0, stages: [:], source: "",
                   isManual: false, quality: nil, inBedOnly: false)
    }
}

public enum SleepMerge {
    /// Ручная ночь заменяет ночь из Здоровья с той же датой. Результат — новые сверху.
    public static func merge(health: [SleepNight], manual: [SleepNight]) -> [SleepNight] {
        health
    }
}
