import Foundation

/// Стадия сна в терминах LIFE OS. Соответствует HKCategoryValueSleepAnalysis.
public enum SleepStage: String, Codable, CaseIterable, Sendable {
    case inBed, awake, asleep, core, deep, rem

    /// Стадии, которые считаются сном.
    public var isAsleep: Bool {
        switch self {
        case .asleep, .core, .deep, .rem: return true
        case .inBed, .awake: return false
        }
    }
}

/// Один отрезок из Здоровья (или из тестовой фикстуры).
public struct SleepSample: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date
    public var stage: SleepStage
    public var source: String

    public init(start: Date, end: Date, stage: SleepStage, source: String) {
        self.start = start
        self.end = end
        self.stage = stage
        self.source = source
    }
}

/// Одна ночь. `id` — дата ночи "yyyy-MM-dd" (день, в который заканчивается сон).
public struct SleepNight: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var bedtime: Date
    public var wake: Date
    /// Время сна в секундах, без двойного счёта.
    public var asleep: TimeInterval
    public var stages: [SleepStage: TimeInterval]
    public var source: String
    public var isManual: Bool
    /// Оценка качества 1–10 (только для ручного ввода).
    public var quality: Int?
    /// Есть только «в постели», фаз и сна нет (например, режим сна iPhone).
    public var inBedOnly: Bool

    public init(id: String, bedtime: Date, wake: Date, asleep: TimeInterval,
                stages: [SleepStage: TimeInterval], source: String, isManual: Bool,
                quality: Int?, inBedOnly: Bool) {
        self.id = id
        self.bedtime = bedtime
        self.wake = wake
        self.asleep = asleep
        self.stages = stages
        self.source = source
        self.isManual = isManual
        self.quality = quality
        self.inBedOnly = inBedOnly
    }

    /// Сон / (подъём − отбой). nil, если окно нулевое или сна нет.
    public var efficiency: Double? {
        let window = wake.timeIntervalSince(bedtime)
        guard window > 0, asleep > 0 else { return nil }
        return min(1, asleep / window)
    }

    /// Окно «в постели» в секундах.
    public var timeInBed: TimeInterval { max(0, wake.timeIntervalSince(bedtime)) }
}
