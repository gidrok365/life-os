import Foundation
import Observation
import LifeOSCore

/// Состояние раздела «Сон»: ночи из Apple Health (фазы, источники) + ручные ночи.
@MainActor
@Observable
final class SleepModel {
    private(set) var nights: [SleepNight] = []
    /// Источники, встретившиеся в данных (для выбора основного).
    private(set) var sources: [String] = []
    private(set) var loading = false
    private(set) var loadError: String?
    var preferredSource: String? {
        didSet {
            UserDefaults.standard.set(preferredSource, forKey: Self.preferredKey)
            rebuild()
        }
    }

    let calendar = Days.calendar
    private let source: SleepSource
    private let store: ManualSleepStore
    private var samples: [SleepSample] = []
    /// Отладочная фикстура: данные Здоровья есть, даже если HealthKit не включён.
    let alwaysReadHealth: Bool

    private static let preferredKey = "sleep.preferredSource"

    init(source: SleepSource, store: ManualSleepStore, alwaysReadHealth: Bool = false) {
        self.source = source
        self.store = store
        self.alwaysReadHealth = alwaysReadHealth
        self.preferredSource = UserDefaults.standard.string(forKey: Self.preferredKey)
        rebuild()
    }

    static func live() -> SleepModel {
        let support = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        let file = support.appendingPathComponent("LifeOS", isDirectory: true).appendingPathComponent("sleep-manual.bin")
        let cipher: FieldCipher? = (try? Keychain.databaseKey()).map { AESGCMCipher(keyData: $0) }
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-uitest-seed"), i + 1 < args.count {
            try? FileManager.default.removeItem(at: file)
            UserDefaults.standard.removeObject(forKey: preferredKey)
            if args[i + 1] == "filled" {
                return SleepModel(source: FixtureSleepSource(), store: ManualSleepStore(fileURL: file, cipher: cipher), alwaysReadHealth: true)
            }
        }
        #endif
        return SleepModel(source: HealthSleepSource(), store: ManualSleepStore(fileURL: file, cipher: cipher))
    }

    /// Читает Здоровье за 35 дней, если чтение включено.
    func reload(healthEnabled: Bool) async {
        guard healthEnabled || alwaysReadHealth else { samples = []; rebuild(); return }
        loading = true
        defer { loading = false }
        let since = calendar.date(byAdding: .day, value: -35, to: Date()) ?? Date()
        do {
            samples = try await source.samples(since: since)
            loadError = nil
        } catch {
            loadError = "Не удалось прочитать сон из Apple Health."
        }
        rebuild()
    }

    /// Сохраняет ручную ночь. Возвращает её (чтобы записать часы сна в показатели дня).
    func saveManual(bedtime: Date, wake: Date, quality: Int?) throws -> SleepNight {
        let night = ManualSleepStore.manualNight(bedtime: bedtime, wake: wake, quality: quality, calendar: calendar)
        try store.save(night)
        rebuild()
        return night
    }

    func deleteManual(id: String) throws {
        try store.delete(id: id)
        rebuild()
    }

    var todayId: String { NightBuilder(calendar: calendar).nightId(forEnd: Date()) }

    func trend(days: Int) -> SleepTrend {
        SleepTrends.trend(nights, days: days, endingOn: todayId, calendar: calendar)
    }

    func nights(lastDays days: Int) -> [SleepNight] {
        SleepTrends.window(nights, days: days, endingOn: todayId, calendar: calendar)
    }

    private func rebuild() {
        let health = NightBuilder(calendar: calendar).nights(from: samples, preferredSource: preferredSource)
        sources = Array(Set(samples.map(\.source))).sorted()
        nights = SleepMerge.merge(health: health, manual: store.all())
    }
}
