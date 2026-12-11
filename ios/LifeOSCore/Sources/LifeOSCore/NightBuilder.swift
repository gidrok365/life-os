import Foundation

/// Собирает отрезки из Здоровья в ночи.
///
/// Правила (спека 2026-12-11-ios-sleep-design.md):
/// - отрезок относится к ночи D, если его конец попадает в (D−1 18:00; D 18:00] местного времени;
/// - отрезки, начавшиеся в [10:00; 18:00), — дневной сон, в ночь не входят;
/// - внутри ночи берётся один источник: основной (если есть его данные), иначе с наибольшим сном;
/// - время сна — объединение отрезков сна без двойного счёта.
public struct NightBuilder: Sendable {
    public let calendar: Calendar

    public init(calendar: Calendar) {
        self.calendar = calendar
    }

    /// Дата ночи для момента окончания сна: (D−1 18:00; D 18:00] → D.
    public func nightId(forEnd end: Date) -> String {
        let day = calendar.startOfDay(for: end)
        let sixPM = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: day) ?? day
        let nightDay = end > sixPM ? (calendar.date(byAdding: .day, value: 1, to: day) ?? day) : day
        return Self.dayString(nightDay, calendar: calendar)
    }

    public func nights(from samples: [SleepSample], preferredSource: String?) -> [SleepNight] {
        let valid = samples.filter { $0.end > $0.start && !isNap($0) }
        let byNight = Dictionary(grouping: valid) { nightId(forEnd: $0.end) }

        var result: [SleepNight] = []
        for (id, nightSamples) in byNight {
            let bySource = Dictionary(grouping: nightSamples, by: \.source)
            let candidates = bySource.map { source, items in build(id: id, source: source, samples: items) }
            guard !candidates.isEmpty else { continue }
            let chosen: SleepNight
            if let preferredSource, let p = candidates.first(where: { $0.source == preferredSource }) {
                chosen = p
            } else {
                // Наибольший сон; при равенстве — наибольшее окно, затем имя (детерминированно).
                chosen = candidates.max { a, b in
                    if a.asleep != b.asleep { return a.asleep < b.asleep }
                    if a.timeInBed != b.timeInBed { return a.timeInBed < b.timeInBed }
                    return a.source > b.source
                }!
            }
            result.append(chosen)
        }
        return result.sorted { $0.id > $1.id }
    }

    // MARK: - Private

    private func isNap(_ s: SleepSample) -> Bool {
        let hour = calendar.component(.hour, from: s.start)
        return hour >= 10 && hour < 18
    }

    private func build(id: String, source: String, samples: [SleepSample]) -> SleepNight {
        let window = samples.filter { $0.stage != .awake }
        let bedtime = (window.isEmpty ? samples : window).map(\.start).min()!
        let wake = (window.isEmpty ? samples : window).map(\.end).max()!

        let asleepIntervals = samples.filter { $0.stage.isAsleep }.map { ($0.start, $0.end) }
        let asleep = Self.unionLength(asleepIntervals)

        var stages: [SleepStage: TimeInterval] = [:]
        for stage in SleepStage.allCases where stage != .inBed {
            let length = Self.unionLength(samples.filter { $0.stage == stage }.map { ($0.start, $0.end) })
            if length > 0 { stages[stage] = length }
        }

        return SleepNight(id: id, bedtime: bedtime, wake: wake, asleep: asleep, stages: stages,
                          source: source, isManual: false, quality: nil,
                          inBedOnly: asleep == 0 && samples.contains { $0.stage == .inBed })
    }

    /// Длина объединения интервалов (секунды), перекрытия считаются один раз.
    static func unionLength(_ intervals: [(Date, Date)]) -> TimeInterval {
        let sorted = intervals.filter { $0.1 > $0.0 }.sorted { $0.0 < $1.0 }
        var total: TimeInterval = 0
        var current: (Date, Date)?
        for interval in sorted {
            if let c = current, interval.0 <= c.1 {
                current = (c.0, max(c.1, interval.1))
            } else {
                if let c = current { total += c.1.timeIntervalSince(c.0) }
                current = interval
            }
        }
        if let c = current { total += c.1.timeIntervalSince(c.0) }
        return total
    }

    static func dayString(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
