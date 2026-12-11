import XCTest
@testable import LifeOSCore

final class ManualSleepStoreTests: XCTestCase {
    var url: URL!

    override func setUp() {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("lifeos-test-\(UUID().uuidString)")
            .appendingPathComponent("manual-sleep.json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    private func manual(_ bed: String, _ wake: String, q: Int? = 7) -> SleepNight {
        ManualSleepStore.manualNight(bedtime: T.d(bed), wake: T.d(wake), quality: q, calendar: T.calendar)
    }

    func testManualNightIdAcrossMidnight() {
        let n = manual("2026-12-10 23:50", "2026-12-11 07:10")
        XCTAssertEqual(n.id, "2026-12-11")
        XCTAssertEqual(n.asleep, 7 * T.hour + 20 * 60, accuracy: 1)
        XCTAssertEqual(n.source, "Вручную")
        XCTAssertTrue(n.isManual)
        XCTAssertEqual(n.quality, 7)
    }

    func testRoundTrip() throws {
        let n = manual("2026-12-10 23:50", "2026-12-11 07:10")
        try ManualSleepStore(fileURL: url).save(n)
        XCTAssertEqual(ManualSleepStore(fileURL: url).all(), [n])
    }

    func testReplaceSameId() throws {
        let store = ManualSleepStore(fileURL: url)
        try store.save(manual("2026-12-10 23:50", "2026-12-11 07:10"))
        let second = manual("2026-12-11 00:30", "2026-12-11 08:00", q: 4)
        try store.save(second)
        XCTAssertEqual(store.all(), [second])
    }

    func testDelete() throws {
        let store = ManualSleepStore(fileURL: url)
        try store.save(manual("2026-12-10 23:50", "2026-12-11 07:10"))
        try store.delete(id: "2026-12-11")
        XCTAssertEqual(ManualSleepStore(fileURL: url).all(), [])
    }

    func testEncryptedRoundTrip() throws {
        let cipher = AESGCMCipher(keyData: AESGCMCipher.randomKey())
        let n = manual("2026-12-10 23:50", "2026-12-11 07:10")
        try ManualSleepStore(fileURL: url, cipher: cipher).save(n)
        let raw = try Data(contentsOf: url)
        XCTAssertNil(String(data: raw, encoding: .utf8).flatMap { $0.contains("Вручную") ? $0 : nil })
        XCTAssertEqual(ManualSleepStore(fileURL: url, cipher: cipher).all(), [n])
        XCTAssertEqual(ManualSleepStore(fileURL: url, cipher: AESGCMCipher(keyData: AESGCMCipher.randomKey())).all(), [])
    }

    func testCorruptFileReturnsEmpty() throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        XCTAssertEqual(ManualSleepStore(fileURL: url).all(), [])
    }

    func testManualOverridesHealth() {
        let health = NightBuilder(calendar: T.calendar).nights(from: [
            T.s("2026-12-10 23:00", "2026-12-11 07:00", .asleep),
            T.s("2026-12-09 23:00", "2026-12-10 07:00", .asleep),
        ], preferredSource: nil)
        let m = manual("2026-12-11 00:30", "2026-12-11 06:00")
        let merged = SleepMerge.merge(health: health, manual: [m])
        XCTAssertEqual(merged.map(\.id), ["2026-12-11", "2026-12-10"])
        XCTAssertTrue(merged[0].isManual)
        XCTAssertFalse(merged[1].isManual)
    }
}
