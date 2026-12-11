import Foundation

/// Ручные ночи, хранятся в JSON-файле на устройстве. С `cipher` файл шифруется (AES-GCM, ключ в Keychain).
public final class ManualSleepStore: @unchecked Sendable {
    public let fileURL: URL
    private let cipher: FieldCipher?
    private let lock = NSLock()

    public init(fileURL: URL, cipher: FieldCipher? = nil) {
        self.fileURL = fileURL
        self.cipher = cipher
    }

    /// Все ручные ночи, новые сверху. Повреждённый или отсутствующий файл → пусто.
    public func all() -> [SleepNight] {
        lock.lock(); defer { lock.unlock() }
        return read()
    }

    /// Сохраняет ночь; ночь с тем же id заменяется.
    public func save(_ night: SleepNight) throws {
        lock.lock(); defer { lock.unlock() }
        var nights = read().filter { $0.id != night.id }
        nights.append(night)
        try write(nights)
    }

    public func delete(id: String) throws {
        lock.lock(); defer { lock.unlock() }
        try write(read().filter { $0.id != id })
    }

    public static func manualNight(bedtime: Date, wake: Date, quality: Int?, calendar: Calendar) -> SleepNight {
        let id = NightBuilder(calendar: calendar).nightId(forEnd: wake)
        let asleep = max(0, wake.timeIntervalSince(bedtime))
        return SleepNight(id: id, bedtime: bedtime, wake: wake, asleep: asleep, stages: [:],
                          source: "Вручную", isManual: true, quality: quality, inBedOnly: false)
    }

    // MARK: - Private

    private func read() -> [SleepNight] {
        guard let raw = try? Data(contentsOf: fileURL),
              let data = decrypt(raw),
              let nights = try? JSONDecoder().decode([SleepNight].self, from: data) else { return [] }
        return nights.sorted { $0.id > $1.id }
    }

    private func decrypt(_ raw: Data) -> Data? {
        guard let cipher else { return raw }
        return try? cipher.open(raw)
    }

    private func write(_ nights: [SleepNight]) throws {
        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let json = try JSONEncoder().encode(nights.sorted { $0.id > $1.id })
        let data = try cipher?.seal(json) ?? json
        #if os(iOS)
        try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        var url = fileURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        #else
        try data.write(to: fileURL, options: [.atomic])
        #endif
    }
}

public enum SleepMerge {
    /// Ручная ночь заменяет ночь из Здоровья с той же датой. Результат — новые сверху.
    public static func merge(health: [SleepNight], manual: [SleepNight]) -> [SleepNight] {
        let manualIds = Set(manual.map(\.id))
        return (health.filter { !manualIds.contains($0.id) } + manual).sorted { $0.id > $1.id }
    }
}
