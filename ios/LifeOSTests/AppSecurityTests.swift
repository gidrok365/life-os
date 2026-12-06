import XCTest
import LifeOSCore
@testable import LifeOS

/// Проверки слоя iOS: Keychain, защита файлов, шифрование фото, сохранность данных между запусками.
final class AppSecurityTests: XCTestCase {
    private let account = "test_account_\(UUID().uuidString)"

    override func tearDown() {
        Keychain.delete(account)
        super.tearDown()
    }

    func testKeychainRoundTrip() {
        XCTAssertNil(Keychain.get(account))
        XCTAssertTrue(Keychain.set(Data("секрет".utf8), for: account))
        XCTAssertEqual(Keychain.string(account), "секрет")
        Keychain.setString("", for: account)
        XCTAssertNil(Keychain.get(account), "пустая строка удаляет ключ")
    }

    func testDatabaseKeyIsStable() throws {
        let a = try Keychain.databaseKey()
        let b = try Keychain.databaseKey()
        XCTAssertEqual(a.count, 32)
        XCTAssertEqual(a, b)
        XCTAssertTrue(Keychain.hasDatabaseKey)
    }

    func testDataDirectoryExcludedFromBackup() throws {
        try DataLocation.prepare()
        let values = try DataLocation.directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true)
    }

    func testPhotosAreEncryptedOnDisk() throws {
        try DataLocation.prepare()
        let store = PhotoStore(cipher: AESGCMCipher(keyData: AESGCMCipher.randomKey()))
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0]) + Data("JFIF фото".utf8)
        let name = try store.save(jpeg: jpeg)
        defer { store.delete(name) }
        let raw = try Data(contentsOf: DataLocation.photos.appendingPathComponent(name + ".enc"))
        XCTAssertNil(raw.range(of: Data("JFIF".utf8)), "на диске не должно быть открытого JPEG")
        XCTAssertEqual(store.load(name), jpeg)
    }

    /// Перезапуск: та же база + тот же ключ из Keychain → данные на месте.
    func testDataSurvivesReopenWithKeychainKey() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("life.sqlite").path
        let key = try Keychain.databaseKey()
        do {
            let s = try LifeStore(path: path, cipher: AESGCMCipher(keyData: key))
            try s.save(TaskItem(title: "Позвонить маме", date: Days.today(), startMin: 600, fixed: true))
        }
        let reopened = try LifeStore(path: path, cipher: AESGCMCipher(keyData: try Keychain.databaseKey()))
        let t = try reopened.load().tasks.first { $0.title == "Позвонить маме" }
        XCTAssertEqual(t?.startMin, 600)
        XCTAssertEqual(t?.fixed, true)
    }

    /// Чужой ключ (переподпись другим Apple ID) не расшифрует базу — поэтому приложение откладывает её и просит резервную копию.
    func testForeignKeyCannotReadDatabase() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("life.sqlite").path
        do {
            let s = try LifeStore(path: path, cipher: AESGCMCipher(keyData: AESGCMCipher.randomKey()))
            try s.save(JournalEntry(date: Days.today(), text: "личное"))
        }
        let other = try LifeStore(path: path, cipher: AESGCMCipher(keyData: AESGCMCipher.randomKey()))
        // Записи с чужим ключом не расшифровываются (пропускаются, приложение не падает).
        XCTAssertTrue(try other.load().journal.isEmpty)
        for name in try FileManager.default.contentsOfDirectory(atPath: dir.path) {
            let raw = try Data(contentsOf: dir.appendingPathComponent(name))
            XCTAssertNil(raw.range(of: Data("личное".utf8)), "текст не лежит открытым в \(name)")
        }
    }
}
