import Foundation
import LifeOSCore

/// Состояние раздела «Сон»: ночи из Здоровья + ручные, выбранный источник.
@MainActor
final class SleepModel: ObservableObject {
    enum LoadState: Equatable { case idle, loading, ready, unavailable }

    @Published private(set) var nights: [SleepNight] = []
    @Published private(set) var state: LoadState = .idle
    /// Источники, встретившиеся в данных Здоровья (для выбора основного).
    @Published private(set) var sources: [String] = []
    @Published private(set) var lastError: String?
    @Published var preferredSource: String? {
        didSet {
            defaults.set(preferredSource, forKey: Keys.preferredSource)
            rebuild()
        }
    }

    /// Пользователь уже нажимал «Подключить Здоровье».
    var healthRequested: Bool { defaults.bool(forKey: Keys.healthRequested) }
    var healthAvailable: Bool { source.isAvailable }

    let calendar: Calendar
    private let source: SleepSource
    private let store: ManualSleepStore
    private let defaults: UserDefaults
    private var samples: [SleepSample] = []

    private enum Keys {
        static let preferredSource = "sleep.preferredSource"
        static let healthRequested = "sleep.healthRequested"
    }

    init(source: SleepSource, store: ManualSleepStore, defaults: UserDefaults = .standard, calendar: Calendar = .current) {
        self.source = source
        self.store = store
        self.defaults = defaults
        self.calendar = calendar
        self.preferredSource = defaults.string(forKey: Keys.preferredSource)
    }

    /// Настоящий запуск или запуск UI-теста с фикстурой.
    static func live(environment: [String: String] = ProcessInfo.processInfo.environment) -> SleepModel {
        if let fixture = FixtureSleepSource(environment: environment) {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lifeos-uitest-\(UUID().uuidString)")
            let defaults = UserDefaults(suiteName: "lifeos-uitest-\(UUID().uuidString)") ?? .standard
            let model = SleepModel(source: fixture, store: ManualSleepStore(fileURL: dir.appendingPathComponent("manual-sleep.json")), defaults: defaults)
            if environment["LIFEOS_UITEST_HEALTH_REQUESTED"] == "1" { defaults.set(true, forKey: Keys.healthRequested) }
            return model
        }
        let support = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        let file = support.appendingPathComponent("LifeOS", isDirectory: true).appendingPathComponent("manual-sleep.json")
        return SleepModel(source: HealthSleepSource(), store: ManualSleepStore(fileURL: file))
    }

    /// При запуске: если Здоровье уже подключали — читаем; иначе показываем только ручные ночи.
    func start() async {
        if healthRequested { await reload() } else { rebuild(); state = .ready }
    }

    func requestAccessAndLoad() async {
        guard source.isAvailable else { state = .unavailable; rebuild(); return }
        do {
            try await source.requestAccess()
            defaults.set(true, forKey: Keys.healthRequested)
        } catch {
            lastError = "Не удалось запросить доступ к Здоровью."
        }
        await reload()
    }

    func reload() async {
        state = .loading
        let since = calendar.date(byAdding: .day, value: -35, to: Date()) ?? Date()
        do {
            samples = try await source.samples(since: since)
            lastError = nil
        } catch {
            lastError = "Не удалось прочитать данные Здоровья."
        }
        rebuild()
        state = source.isAvailable ? .ready : .unavailable
    }

    func saveManual(bedtime: Date, wake: Date, quality: Int?) throws {
        let night = ManualSleepStore.manualNight(bedtime: bedtime, wake: wake, quality: quality, calendar: calendar)
        try store.save(night)
        rebuild()
    }

    func deleteManual(id: String) throws {
        try store.delete(id: id)
        rebuild()
    }

    func trend(days: Int) -> SleepTrend {
        SleepTrends.trend(nights, days: days, endingOn: todayId, calendar: calendar)
    }

    func nights(lastDays days: Int) -> [SleepNight] {
        SleepTrends.window(nights, days: days, endingOn: todayId, calendar: calendar)
    }

    var todayId: String { NightBuilder(calendar: calendar).nightId(forEnd: Date()) }

    private func rebuild() {
        let builder = NightBuilder(calendar: calendar)
        let health = builder.nights(from: samples, preferredSource: preferredSource)
        sources = Array(Set(samples.map(\.source))).sorted()
        nights = SleepMerge.merge(health: health, manual: store.all())
    }
}
