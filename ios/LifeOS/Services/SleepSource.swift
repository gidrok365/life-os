import Foundation
import HealthKit
import LifeOSCore

/// Откуда раздел «Сон» берёт отрезки сна.
protocol SleepSource: Sendable {
    func samples(since: Date) async throws -> [SleepSample]
}

/// Сырые отрезки сна из Apple Health (фазы, источники). Только чтение.
/// HealthKit не сообщает об отказе в чтении: при отказе приходит пустой список.
struct HealthSleepSource: SleepSource {
    func samples(since: Date) async throws -> [SleepSample] {
        guard HealthService.isAvailable else { return [] }
        let type = HKCategoryType(.sleepAnalysis)
        let predicate = HKQuery.predicateForSamples(withStart: since, end: Date(), options: [])
        let descriptor = HKSampleQueryDescriptor(predicates: [.categorySample(type: type, predicate: predicate)],
                                                 sortDescriptors: [SortDescriptor(\.startDate)])
        let results = try await descriptor.result(for: HealthService.store)
        return results.compactMap { s in
            guard let stage = Self.stage(s.value) else { return nil }
            return SleepSample(start: s.startDate, end: s.endDate, stage: stage, source: s.sourceRevision.source.name)
        }
    }

    static func stage(_ raw: Int) -> SleepStage? {
        guard let v = HKCategoryValueSleepAnalysis(rawValue: raw) else { return nil }
        switch v {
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

#if DEBUG
/// Только для скриншотов и UI-тестов (-uitest-seed filled): вымышленные ночи двух устройств.
struct FixtureSleepSource: SleepSource {
    func samples(since: Date) async throws -> [SleepSample] { Self.make(now: Date()) }

    static func make(now: Date) -> [SleepSample] {
        let cal = Days.calendar
        let today = cal.startOfDay(for: now)
        let offsets = [-50, -20, 10, -35, 40, -10, 25, -45, 5, 55, -25, 15, -5, 30, -15, 20, -40, 0, 35, -30]
        var out: [SleepSample] = []
        for i in 0..<offsets.count {
            guard let day = cal.date(byAdding: .day, value: -i, to: today) else { continue }
            let bed = day.addingTimeInterval(Double(offsets[i]) * 60)
            if i == 9 {
                out.append(SleepSample(start: bed, end: bed.addingTimeInterval(470 * 60), stage: .inBed, source: "iPhone"))
                continue
            }
            var t = bed
            let plan: [(SleepStage, Int)] = [(.core, 95), (.deep, 55), (.rem, 40), (.awake, 10), (.core, 80), (.deep, 30), (.rem, 35 + (i * 7) % 40)]
            for (stage, minutes) in plan {
                let end = t.addingTimeInterval(Double(minutes) * 60)
                out.append(SleepSample(start: t, end: end, stage: stage, source: "Mi Fitness"))
                t = end
            }
            if i % 3 == 0 {
                out.append(SleepSample(start: bed.addingTimeInterval(600), end: bed.addingTimeInterval(600 + 380 * 60), stage: .asleep, source: "WHOOP"))
            }
        }
        return out.filter { $0.end <= now }
    }
}
#endif
