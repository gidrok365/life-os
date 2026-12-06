import Foundation
import Security
import LifeOSCore

/// Keychain: ключ базы и API-ключи пользователя. Только на этом устройстве, только когда оно разблокировано.
enum Keychain {
    static let service = "com.lifeos.personal"

    static func get(_ account: String) -> Data? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    @discardableResult
    static func set(_ data: Data, for account: String) -> Bool {
        delete(account)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecValueData as String: data,
                                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func delete(_ account: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
    }

    static func string(_ account: String) -> String? { get(account).flatMap { String(data: $0, encoding: .utf8) } }
    static func setString(_ s: String, for account: String) {
        if s.isEmpty { delete(account) } else { set(Data(s.utf8), for: account) }
    }

    static func apiKeyAccount(_ p: AiProvider) -> String { "ai_key_\(p.rawValue)" }
    static func hasKey(_ p: AiProvider) -> Bool { !(string(apiKeyAccount(p)) ?? "").isEmpty }

    static func clearAPIKeys() { AiProvider.allCases.forEach { delete(apiKeyAccount($0)) } }

    static var hasDatabaseKey: Bool { Keychain.get("db_key_v1")?.count == 32 }

    /// Ключ шифрования базы. Создаётся при первом запуске.
    static func databaseKey() throws -> Data {
        if let k = get("db_key_v1"), k.count == 32 { return k }
        let k = AESGCMCipher.randomKey()
        guard set(k, for: "db_key_v1") else { throw CocoaError(.fileWriteNoPermission) }
        return k
    }
}

/// Пути к данным: Application Support/LifeOS, защита NSFileProtectionComplete, без iCloud-бэкапа.
enum DataLocation {
    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("LifeOS", isDirectory: true)
    }
    static var database: URL { directory.appendingPathComponent("life.sqlite") }
    static var photos: URL { directory.appendingPathComponent("photos", isDirectory: true) }

    static func prepare() throws {
        let fm = FileManager.default
        for dir in [directory, photos] {
            if !fm.fileExists(atPath: dir.path) {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true,
                                       attributes: [.protectionKey: FileProtectionType.complete])
            }
            try protect(dir)
        }
    }

    /// Защита файла/папки и исключение из резервного копирования iCloud/Finder.
    static func protect(_ url: URL) throws {
        var u = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try u.setResourceValues(values)
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
    }

    /// База без ключа не расшифровывается. Не удаляем её, а откладываем в сторону: место можно освободить стиранием данных.
    static func setAsideUnreadableDatabase() {
        let stamp = Int(Date().timeIntervalSince1970)
        for suffix in ["", "-wal", "-shm", "-journal"] {
            let from = URL(fileURLWithPath: database.path + suffix)
            guard FileManager.default.fileExists(atPath: from.path) else { continue }
            let to = directory.appendingPathComponent("unreadable-\(stamp).sqlite" + suffix)
            try? FileManager.default.moveItem(at: from, to: to)
        }
    }

    static func removeUnreadableDatabases() {
        let items = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in items where name.hasPrefix("unreadable-") {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    /// Защищает базу и служебные файлы SQLite.
    static func protectDatabaseFiles() {
        for suffix in ["", "-wal", "-shm", "-journal"] {
            let u = URL(fileURLWithPath: database.path + suffix)
            if FileManager.default.fileExists(atPath: u.path) { try? protect(u) }
        }
    }
}

/// Фотодневник: JPEG шифруется тем же ключом, что и база, и никогда не попадает в «Фото».
struct PhotoStore: Sendable {
    let cipher: AESGCMCipher

    func save(jpeg: Data) throws -> String {
        let name = "p_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let url = DataLocation.photos.appendingPathComponent(name + ".enc")
        try cipher.seal(jpeg).write(to: url, options: [.atomic, .completeFileProtection])
        try? DataLocation.protect(url)
        return name
    }

    func load(_ name: String) -> Data? {
        guard let d = try? Data(contentsOf: DataLocation.photos.appendingPathComponent(name + ".enc")) else { return nil }
        return try? cipher.open(d)
    }

    func delete(_ name: String) {
        try? FileManager.default.removeItem(at: DataLocation.photos.appendingPathComponent(name + ".enc"))
    }

    func deleteAll() {
        try? FileManager.default.removeItem(at: DataLocation.photos)
        try? DataLocation.prepare()
    }
}
