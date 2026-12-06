import XCTest
import Foundation
import GRDB
@testable import LifeOSCore

final class StoreTests: XCTestCase {
    let key = AESGCMCipher.randomKey()
    var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("lifeos-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func open() throws -> LifeStore { try LifeStore(path: dir.appendingPathComponent("life.sqlite").path, cipher: AESGCMCipher(keyData: key)) }

    func testDataSurvivesReopen() throws {
        do {
            let s = try open()
            try s.save(CheckIn(date: "2026-01-05", mood: 7))
            let t = try s.save(TaskItem(title: "Тест", date: "2026-01-05", startMin: 600, fixed: true))
            XCTAssertEqual(t.id, 1)
            try s.save(JournalEntry(date: "2026-01-05", text: "ЛИЧНАЯ ЗАПИСЬ"))
            var st = AppSettings(); st.userName = "Тест"; st.theme = .dark
            try s.saveSettings(st)
        }
        let s = try open()
        let d = try s.load()
        XCTAssertEqual(d.checkIn("2026-01-05")?.mood, 7)
        XCTAssertEqual(d.tasks.first?.fixed, true)
        XCTAssertEqual(d.tasks.first?.startMin, 600)
        XCTAssertEqual(d.journal.first?.text, "ЛИЧНАЯ ЗАПИСЬ")
        XCTAssertEqual(try s.loadSettings().userName, "Тест")
        XCTAssertEqual(try s.appliedMigrations(), ["v1_records", "v2_date_index"])
    }

    func testRecordsAreEncryptedOnDisk() throws {
        let s = try open()
        try s.save(JournalEntry(date: "2026-01-05", text: "SECRET_DIARY_MARKER"))
        try s.save(MemoryItem(content: "SECRET_MEMORY_MARKER"))
        let raw = try Data(contentsOf: dir.appendingPathComponent("life.sqlite"))
        XCTAssertNil(String(decoding: raw, as: UTF8.self).range(of: "SECRET_"))
        // Чужой ключ не открывает записи.
        let other = try LifeStore(path: dir.appendingPathComponent("life.sqlite").path, cipher: AESGCMCipher(keyData: AESGCMCipher.randomKey()))
        XCTAssertTrue(try other.load().journal.isEmpty)
    }

    func testMigrationFromV1KeepsData() throws {
        // База, созданная «старой» версией приложения (только v1), обновляется без потери данных.
        let path = dir.appendingPathComponent("old.sqlite").path
        do {
            var m = LifeStore.migrator
            let q = try GRDBQueueFactory.queue(path)
            try m.migrate(q, upTo: "v1_records")
            m = LifeStore.migrator
            _ = m
        }
        let cipher = AESGCMCipher(keyData: key)
        let blob = try cipher.seal(JSONSerialization.data(withJSONObject: ["id": 5, "title": "Старая задача"]))
        try GRDBQueueFactory.insertRaw(path, kind: "task", key: "5", payload: blob)
        let s = try LifeStore(path: path, cipher: cipher)
        XCTAssertEqual(try s.appliedMigrations(), ["v1_records", "v2_date_index"])
        let t = try s.load().tasks.first
        XCTAssertEqual(t?.title, "Старая задача")
        XCTAssertEqual(t?.priority, 2) // недостающие поля — значения по умолчанию
        XCTAssertEqual(t?.fixed, false)
    }

    func testEveningMovesTasksAndCreatesFocusAndLesson() throws {
        let s = try open()
        let a = try s.save(TaskItem(title: "Не успел", date: "2026-01-05", startMin: 600))
        _ = try s.save(TaskItem(title: "Сделано", date: "2026-01-05", done: true))
        var c = CheckIn(date: "2026-01-05")
        c.dayRating = 7; c.lessons = "Начинать с главного"; c.tomorrowFocus = "Отчёт"
        try s.saveEvening(c, options: .init(moveUnfinishedIds: [a.id], focusAsTask: true, lessonsToMemory: true), tasks: try s.load().tasks)
        let d = try s.load()
        XCTAssertTrue(d.checkIn("2026-01-05")!.eveningDone)
        let moved = d.tasks.first { $0.id == a.id }!
        XCTAssertEqual(moved.date, "2026-01-06")
        XCTAssertNil(moved.startMin)
        XCTAssertTrue(d.tasks.contains { $0.title == "Отчёт" && $0.priority == 3 && $0.date == "2026-01-06" })
        XCTAssertTrue(d.memories.contains { $0.category == "LESSON" && $0.source == "EVENING" })
    }

    func testApplyParsedVoicePhrase() throws {
        let s = try open()
        let p = VoiceParser.parse("Сегодня плохо спал, настроение четыре из десяти, нужно отправить коммерческое предложение и позвонить клиенту")
        try s.applyParsed(p, acceptedTasks: p.tasks, saveJournal: true, recoveryEnabled: false, today: "2026-01-05", current: try s.load())
        let d = try s.load()
        XCTAssertEqual(d.checkIn("2026-01-05")?.mood, 4)
        XCTAssertEqual(d.checkIn("2026-01-05")?.sleepQuality, 3)
        XCTAssertEqual(d.tasks(for: "2026-01-05").map(\.title), ["Отправить коммерческое предложение", "Позвонить клиенту"])
        XCTAssertEqual(d.journal.first?.source, "VOICE")
    }

    func testAcceptPlanKeepsPinned() throws {
        let s = try open()
        _ = try s.save(TaskItem(title: "A", date: "2026-01-05", estimateMin: 30))
        _ = try s.save(TaskItem(title: "B", date: "2026-01-05", estimateMin: 30, startMin: 700, fixed: true))
        let tasks = try s.load().tasks
        let plan = PlanBuilder.build(tasks: tasks, mode: .normal, dayStart: 540, dayEnd: 1140, lunch: 780, nowMin: 540)
        let scheduled = try s.accept(plan, tasks: tasks)
        XCTAssertEqual(scheduled.count, 2)
        let d = try s.load()
        XCTAssertEqual(d.tasks.first { $0.title == "A" }?.startMin, 540)
        XCTAssertEqual(d.tasks.first { $0.title == "B" }?.startMin, 700)
    }

    func testSearchAndSummaries() throws {
        let s = try open()
        for i in 0..<7 { try s.save(CheckIn(date: Days.add("2026-01-05", days: i), sleepHours: 7, mood: 6, morningDone: true)) }
        try s.save(JournalEntry(date: "2026-01-06", text: "Встреча с клиентом прошла хорошо"))
        let d = try s.load()
        XCTAssertEqual(LifeLogic.search(d, "клиент").journal.count, 1)
        XCTAssertTrue(LifeLogic.search(d, "к").isEmpty)
        let made = try s.generateDueSummaries(today: "2026-01-14", settings: AppSettings(), current: d)
        XCTAssertEqual(made.first?.period, "WEEK")
        XCTAssertEqual(made.first?.periodStart, "2026-01-05")
        XCTAssertTrue(made.first!.text.contains("Опросов: 7 утренних"))
    }

    func testRecoveryDaysAndSafety() throws {
        var st = AppSettings(); st.recoveryEnabled = true; st.recoveryStart = "2026-01-01"
        var d = LifeData()
        XCTAssertEqual(LifeLogic.recoveryDays(d, settings: st, today: "2026-01-11"), 10)
        d.recovery = [RecoveryLog(date: "2026-01-08", lapse: true), RecoveryLog(date: "2026-01-11", symptoms: "INSOMNIA,SEIZURE")]
        XCTAssertEqual(LifeLogic.recoveryDays(d, settings: st, today: "2026-01-11"), 3)
        XCTAssertEqual(LifeLogic.safetyAlert(d, settings: st, today: "2026-01-11")?.level, .medical)
    }
}

final class BackupCompatibilityTests: XCTestCase {
    static let fixturePassword = "fixture-pass-123"

    func fixture() throws -> Data {
        let url = Bundle.module.url(forResource: "android-backup", withExtension: "lifeos", subdirectory: "Fixtures")!
        return try Data(contentsOf: url)
    }

    /// Фикстура создана эталонным кодом Android (ci/BackupReference.java: javax.crypto + ZipOutputStream/DEFLATE).
    func testImportAndroidBackup() throws {
        let imp = try Backup.decode(try fixture(), password: Self.fixturePassword)
        let d = imp.data
        XCTAssertEqual(d.checkIns.first?.sleepHours, 7.5)
        XCTAssertEqual(d.checkIns.first?.morningIntention, "Тестовое намерение")
        XCTAssertEqual(d.tasks.count, 2)
        XCTAssertEqual(d.tasks.first { $0.id == 11 }?.goalId, 21)
        XCTAssertNil(d.tasks.first { $0.id == 12 }?.date)
        XCTAssertEqual(d.journal.first?.text, "ТЕСТОВАЯ ЗАПИСЬ ДНЕВНИКА ✓")
        XCTAssertEqual(d.goals.first?.horizon, "QUARTER")
        XCTAssertEqual(d.recovery.first?.symptomCodes, ["INSOMNIA", "HEADACHE"])
        XCTAssertEqual(d.memories.first?.pinned, true)
        XCTAssertEqual(d.recommendations.first?.reaction, "HELPFUL")
        XCTAssertEqual(d.summaries.count, 1)
        XCTAssertEqual(d.health.first?.value, 8123)
        XCTAssertEqual(d.chat.first?.text, "план?")
        XCTAssertEqual(d.photos.first?.caption, "Тестовое фото")
        XCTAssertEqual(imp.photoBytes["p_test"]?.count, 4096)
        XCTAssertEqual(imp.photoBytes["p_test"]?.prefix(2), Data([0xFF, 0xD8]))

        // И в базу — всё на месте.
        let store = try LifeStore(path: nil, cipher: AESGCMCipher(keyData: AESGCMCipher.randomKey()))
        try store.replaceAll(d)
        let back = try store.load()
        XCTAssertEqual(back.tasks.count, 2)
        XCTAssertEqual(back.journal.first?.text, "ТЕСТОВАЯ ЗАПИСЬ ДНЕВНИКА ✓")
    }

    func testWrongPasswordOnFixture() throws {
        XCTAssertThrowsError(try Backup.decode(try fixture(), password: "nope-nope"))
    }

    func testExportRoundTripKeepsEverything() throws {
        var d = LifeData()
        d.checkIns = [CheckIn(date: "2026-01-05", sleepHours: 6.5, mood: 5, wins: "Победа")]
        d.tasks = [TaskItem(id: 1, title: "Закреплённая", date: "2026-02-10", startMin: 615, fixed: true)]
        d.journal = [JournalEntry(id: 1, date: "2026-01-05", text: "Запись")]
        d.recovery = [RecoveryLog(date: "2026-01-05", craving: 3, symptoms: "NAUSEA")]
        d.photos = [PhotoEntry(id: 1, date: "2026-01-05", fileName: "abc", caption: "фото")]
        let (file, stats) = try Backup.export(d, password: "pass-pass-1", includePhotos: true) { $0 == "abc" ? Data([1, 2, 3]) : nil }
        XCTAssertEqual(stats.photos, 1)
        let imp = try Backup.decode(file, password: "pass-pass-1")
        XCTAssertEqual(imp.data.tasks.first?.fixed, true)
        XCTAssertEqual(imp.data.tasks.first?.startMin, 615)
        XCTAssertEqual(imp.data.tasks.first?.date, "2026-02-10")
        XCTAssertEqual(imp.data.checkIns, d.checkIns)
        XCTAssertEqual(imp.data.recovery.first?.symptoms, "NAUSEA")
        XCTAssertEqual(imp.photoBytes["abc"], Data([1, 2, 3]))

        // Для проверки эталонным кодом Android в CI: LIFEOS_EXPORT_DIR=… swift test
        if let out = ProcessInfo.processInfo.environment["LIFEOS_EXPORT_DIR"] {
            try file.write(to: URL(fileURLWithPath: out).appendingPathComponent("ios-export.lifeos"))
        }
    }

    func testImportsWebBackupJson() throws {
        // Веб-версия: симптомы массивом, id = Date.now(), поле fixed у задач.
        let json: [String: Any] = [
            "format": 1,
            "tasks": [["id": 1767600000123, "title": "Веб", "date": "2026-03-01", "startMin": 540, "fixed": true, "done": false,
                       "priority": 3, "estimateMin": 30, "energy": 2, "createdAt": 1, "notes": "", "goalId": NSNull(), "completedAt": NSNull()]],
            "recovery": [["date": "2026-03-01", "craving": 2, "lapse": false, "symptoms": ["ANXIETY", "NAUSEA"], "triggers": "", "note": ""]],
        ]
        let file = try BackupCrypto.encrypt(Zip.write([("data.json", try JSONSerialization.data(withJSONObject: json))]), password: "web-pass-1")
        let imp = try Backup.decode(file, password: "web-pass-1")
        XCTAssertEqual(imp.data.tasks.first?.fixed, true)
        XCTAssertEqual(imp.data.tasks.first?.id, 1767600000123)
        XCTAssertEqual(imp.data.recovery.first?.symptoms, "ANXIETY,NAUSEA")
    }

    func testZipReadsDeflateAndStored() throws {
        let files = try Zip.read(try BackupCrypto.decrypt(try fixture(), password: Self.fixturePassword))
        XCTAssertNotNil(files["data.json"])
        let z = Zip.write([("a.txt", Data("привет".utf8)), ("b/c.bin", Data([0, 1, 2]))])
        let back = try Zip.read(z)
        XCTAssertEqual(back["a.txt"], Data("привет".utf8))
        XCTAssertEqual(back["b/c.bin"], Data([0, 1, 2]))
    }

    func testPlainTextExport() {
        var d = LifeData()
        d.checkIns = [CheckIn(date: "2026-01-05", sleepHours: 7, mood: 6, gratitude: "Семье")]
        d.journal = [JournalEntry(date: "2026-01-05", text: "Запись дня")]
        let t = Backup.plainText(d)
        XCTAssertTrue(t.contains("=== 2026-01-05 ==="))
        XCTAssertTrue(t.contains("Благодарность: Семье"))
        XCTAssertTrue(t.contains("— Запись дня"))
    }
}
