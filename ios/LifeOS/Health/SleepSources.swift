import Foundation
import HealthKit
import LifeOSCore

/// Откуда берутся отрезки сна.
protocol SleepSource: Sendable {
    var isAvailable: Bool { get }
    func requestAccess() async throws
    func samples(since: Date) async throws -> [SleepSample]
}

/// Чтение сна из Здоровья. Только чтение, только `sleepAnalysis`.
///
/// HealthKit не сообщает, отказал ли пользователь в чтении: при отказе запрос просто
/// возвращает пустой список. Поэтому «нет данных» и «нет доступа» неотличимы.
final class HealthSleepSource: SleepSource, @unchecked Sendable {
    private let store = HKHealthStore()
    private let sleepType = HKCategoryType(.sleepAnalysis)

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func requestAccess() async throws {
        guard isAvailable else { return }
        try await store.requestAuthorization(toShare: Set<HKSampleType>(), read: [sleepType])
    }

    func samples(since: Date) async throws -> [SleepSample] {
        guard isAvailable else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: since, end: Date(), options: [])
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: sleepType, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        let results = try await descriptor.result(for: store)
        return results.compactMap { sample in
            guard let stage = Self.stage(sample.value) else { return nil }
            return SleepSample(start: sample.startDate, end: sample.endDate, stage: stage,
                               source: sample.sourceRevision.source.name)
        }
    }

    static func stage(_ rawValue: Int) -> SleepStage? {
        guard let value = HKCategoryValueSleepAnalysis(rawValue: rawValue) else { return nil }
        switch value {
        case .inBed: return .inBed
        case .awake: return .awake
        case .asleepUnspecified: return .asleep
        case .asleepCore: return .core
        case .asleepDeep: return .deep
        case .asleepREM: return .rem
        @unknown default: return nil
        }
    }
}

/// Источник для UI-тестов: отрезки приходят JSON-строкой в переменной окружения
/// `LIFEOS_UITEST_FIXTURE`. В обычном запуске переменной нет и этот тип не используется.
struct FixtureSleepSource: SleepSource {
    let samples: [SleepSample]

    init?(environment: [String: String]) {
        guard let json = environment["LIFEOS_UITEST_FIXTURE"], let data = json.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let samples = try? decoder.decode([SleepSample].self, from: data) else { return nil }
        self.samples = samples
    }

    var isAvailable: Bool { true }
    func requestAccess() async throws {}
    func samples(since: Date) async throws -> [SleepSample] { samples.filter { $0.end >= since } }
}
