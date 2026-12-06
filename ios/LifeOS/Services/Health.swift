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
        guard let r = try? await d.result(for: store), let q = r?.sumQuantity() else { return nil }
        return q.doubleValue(for: unit)
    }

    private static func average(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date, to: Date) async -> Double? {
        let type = HKQuantityType(id)
        let pred = HKQuery.predicateForSamples(withStart: from, end: to)
        let d = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: type, predicate: pred), options: .discreteAverage)
        guard let r = try? await d.result(for: store), let q = r?.averageQuantity() else { return nil }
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
    private static func sleepHours(day: Date) async -> Double? {
        let cal = Days.calendar
        let start = cal.date(byAdding: .hour, value: -6, to: day)!
        let end = cal.date(byAdding: .hour, value: 12, to: day)!
        let pred = HKQuery.predicateForSamples(withStart: start, end: end)
        let d = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: pred)],
                                        sortDescriptors: [SortDescriptor(\.startDate)])
        guard let samples = try? await d.result(for: store) else { return nil }
        let asleep: Set<Int> = [HKCategoryValueSleepAnalysis.asleepCore.rawValue, HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
                                HKCategoryValueSleepAnalysis.asleepREM.rawValue, HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue]
        let secs = samples.filter { asleep.contains($0.value) }.reduce(0.0) { $0 + $1.endDate.timeIntervalSince($1.startDate) }
        return secs > 0 ? secs / 3600 : nil
    }

    private static func workoutMinutes(from: Date, to: Date) async -> Double? {
        let pred = HKQuery.predicateForSamples(withStart: from, end: to)
        let d = HKSampleQueryDescriptor(predicates: [.workout(pred)], sortDescriptors: [])
        guard let w = try? await d.result(for: store), !w.isEmpty else { return nil }
        return w.reduce(0.0) { $0 + $1.duration } / 60
    }

    /// Реальные показатели за день из Apple Health. Пустые значения не создаются.
    static func metrics(for day: String) async -> [HealthMetric] {
        guard isAvailable, let start = Days.parse(day) else { return [] }
        let dayStart = Days.calendar.startOfDay(for: start)
        let end = min(Days.calendar.date(byAdding: .day, value: 1, to: dayStart)!, Date())
        let bpm = HKUnit.count().unitDivided(by: .minute())
        var out: [HealthMetric] = []
        func add(_ t: HealthType, _ v: Double?) {
            if let v, v > 0 { out.append(HealthMetric(date: day, type: t.rawValue, value: (v * 10).rounded() / 10, source: "HEALTHKIT")) }
        }
        add(.steps, await sum(.stepCount, unit: .count(), from: dayStart, to: end))
        add(.sleepHours, await sleepHours(day: dayStart))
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
        return out
    }
}
