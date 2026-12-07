import Foundation
import HealthKit
import LifeOSCore

/// Apple Health — только чтение. Если HealthKit недоступен (например, подпись бесплатным Apple ID
/// без этой возможности), приложение работает с ручным вводом. Демо-данных нет.
enum HealthService {
    nonisolated(unsafe) static let store = HKHealthStore()

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    static var readTypes: Set<HKObjectType> {
        var s: Set<HKObjectType> = [HKObjectType.workoutType()]
        let q: [HKQuantityTypeIdentifier] = [.stepCount, .heartRate, .restingHeartRate, .heartRateVariabilitySDNN,
                                             .bodyMass, .activeEnergyBurned, .basalEnergyBurned]
        for id in q { s.insert(HKQuantityType(id)) }
        s.insert(HKCategoryType(.sleepAnalysis))
        return s
    }

    /// Запрос доступа. Возвращает понятную причину отказа или nil.
    static func requestAccess() async -> String? {
        guard isAvailable else { return "Apple Health недоступен на этом устройстве." }
        do {
            try await store.requestAuthorization(toShare: [], read: readTypes)
            return nil
        } catch {
            return "Apple Health недоступен в этой сборке (нужна возможность HealthKit в подписи). Используйте ручной ввод."
        }
    }

    private static func sum(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date, to: Date) async -> Double? {
        let type = HKQuantityType(id)
        let pred = HKQuery.predicateForSamples(withStart: from, end: to)
        let d = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: type, predicate: pred), options: .cumulativeSum)
        guard let r = try? await d.result(for: store), let q = r.sumQuantity() else { return nil }
        return q.doubleValue(for: unit)
    }

    private static func average(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date, to: Date) async -> Double? {
        let type = HKQuantityType(id)
        let pred = HKQuery.predicateForSamples(withStart: from, end: to)
        let d = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: type, predicate: pred), options: .discreteAverage)
        guard let r = try? await d.result(for: store), let q = r.averageQuantity() else { return nil }
        return q.doubleValue(for: unit)
    }

    private static func latest(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date, to: Date) async -> Double? {
        let pred = HKQuery.predicateForSamples(withStart: from, end: to)
        let d = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id), predicate: pred)],
                                        sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        guard let s = try? await d.result(for: store).first else { return nil }
        return s.quantity.doubleValue(for: unit)
    }

    /// Сон прошедшей ночи: с 18:00 предыдущего дня до 12:00 этого дня, только фазы сна.
    /// Если сон пишут несколько источников (iPhone, часы, браслет через Mi Fitness), они не складываются:
    /// у каждого перекрытия объединяются, берётся источник с наибольшим временем.
    private static func sleepHours(day: Date) async -> (hours: Double?, sources: Set<String>) {
        let cal = Days.calendar
        let start = cal.date(byAdding: .hour, value: -6, to: day)!
        let end = cal.date(byAdding: .hour, value: 12, to: day)!
        let pred = HKQuery.predicateForSamples(withStart: start, end: end)
        let d = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: pred)],
                                        sortDescriptors: [SortDescriptor(\.startDate)])
        guard let samples = try? await d.result(for: store) else { return (nil, []) }
        let asleep: Set<Int> = [HKCategoryValueSleepAnalysis.asleepCore.rawValue, HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
                                HKCategoryValueSleepAnalysis.asleepREM.rawValue, HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue]
        var bySource: [String: [(Double, Double)]] = [:]
        for x in samples where asleep.contains(x.value) {
            bySource[x.sourceRevision.source.name, default: []].append((x.startDate.timeIntervalSince1970, x.endDate.timeIntervalSince1970))
        }
        let secs = bySource.values.map { AppleHealthScanner.unionSeconds($0) }.max() ?? 0
        return (secs > 0 ? secs / 3600 : nil, Set(bySource.keys))
    }

    /// Какие приложения и устройства записали шаги и пульс за день (для подписи источника).
    private static func sourceNames(_ id: HKQuantityTypeIdentifier, from: Date, to: Date) async -> Set<String> {
        let pred = HKQuery.predicateForSamples(withStart: from, end: to)
        let d = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id), predicate: pred)], sortDescriptors: [], limit: 200)
        guard let s = try? await d.result(for: store) else { return [] }
        return Set(s.map { $0.sourceRevision.source.name })
    }

    private static func workoutMinutes(from: Date, to: Date) async -> Double? {
        let pred = HKQuery.predicateForSamples(withStart: from, end: to)
        let d = HKSampleQueryDescriptor(predicates: [.workout(pred)], sortDescriptors: [])
        guard let w = try? await d.result(for: store), !w.isEmpty else { return nil }
        return w.reduce(0.0) { $0 + $1.duration } / 60
    }

    /// Реальные показатели за день из Apple Health и названия источников. Пустые значения не создаются.
    /// Шаги считает сама Apple Health (HKStatistics): записи iPhone и браслета за одно время не задваиваются.
    static func metrics(for day: String) async -> (metrics: [HealthMetric], sources: Set<String>) {
        guard isAvailable, let start = Days.parse(day) else { return ([], []) }
        let dayStart = Days.calendar.startOfDay(for: start)
        let end = min(Days.calendar.date(byAdding: .day, value: 1, to: dayStart)!, Date())
        let bpm = HKUnit.count().unitDivided(by: .minute())
        var out: [HealthMetric] = []
        func add(_ t: HealthType, _ v: Double?) {
            if let v, v > 0 { out.append(HealthMetric(date: day, type: t.rawValue, value: (v * 10).rounded() / 10, source: "HEALTHKIT")) }
        }
        add(.steps, await sum(.stepCount, unit: .count(), from: dayStart, to: end))
        let sleep = await sleepHours(day: dayStart)
        add(.sleepHours, sleep.hours)
        var sources = sleep.sources
        sources.formUnion(await sourceNames(.stepCount, from: dayStart, to: end))
        sources.formUnion(await sourceNames(.heartRate, from: dayStart, to: end))
        add(.hrAvg, await average(.heartRate, unit: bpm, from: dayStart, to: end))
        add(.hrRest, await average(.restingHeartRate, unit: bpm, from: dayStart, to: end))
        add(.hrv, await average(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), from: dayStart, to: end))
        add(.weight, await latest(.bodyMass, unit: .gramUnit(with: .kilo), from: Days.calendar.date(byAdding: .day, value: -30, to: dayStart)!, to: end))
        add(.exerciseMin, await workoutMinutes(from: dayStart, to: end))
        let active = await sum(.activeEnergyBurned, unit: .kilocalorie(), from: dayStart, to: end)
        add(.activeKcal, active)
        if let basal = await sum(.basalEnergyBurned, unit: .kilocalorie(), from: dayStart, to: end) {
            add(.totalKcal, basal + (active ?? 0))
        }
        return (out, sources)
    }
}
