import XCTest
@testable import LifeOSCore

final class NightBuilderTests: XCTestCase {
    let builder = NightBuilder(calendar: T.calendar)

    func testSingleNight() {
        let nights = builder.nights(from: [
            T.s("2026-12-10 23:30", "2026-12-11 03:00", .core),
            T.s("2026-12-11 03:00", "2026-12-11 04:00", .deep),
            T.s("2026-12-11 04:00", "2026-12-11 06:30", .rem),
        ], preferredSource: nil)
        XCTAssertEqual(nights.count, 1)
        let n = nights[0]
        XCTAssertEqual(n.id, "2026-12-11")
        XCTAssertEqual(n.asleep, 7 * T.hour, accuracy: 1)
        XCTAssertEqual(n.bedtime, T.d("2026-12-10 23:30"))
        XCTAssertEqual(n.wake, T.d("2026-12-11 06:30"))
        XCTAssertEqual(n.efficiency ?? 0, 1.0, accuracy: 0.001)
        XCTAssertEqual(n.stages[.deep] ?? 0, T.hour, accuracy: 1)
        XCTAssertEqual(n.source, "Mi Fitness")
        XCTAssertFalse(n.isManual)
        XCTAssertFalse(n.inBedOnly)
    }

    func testNapExcluded() {
        let nights = builder.nights(from: [
            T.s("2026-12-10 23:30", "2026-12-11 06:30", .asleep),
            T.s("2026-12-11 14:00", "2026-12-11 14:40", .asleep),
        ], preferredSource: nil)
        XCTAssertEqual(nights.map(\.id), ["2026-12-11"])
        XCTAssertEqual(nights[0].asleep, 7 * T.hour, accuracy: 1)
        XCTAssertEqual(nights[0].wake, T.d("2026-12-11 06:30"))
    }

    func testOverlappingSourcesNotMixed() {
        let samples = [
            T.s("2026-12-10 23:00", "2026-12-11 07:00", .asleep, "Mi Fitness"),
            T.s("2026-12-10 23:30", "2026-12-11 06:00", .asleep, "WHOOP"),
        ]
        let auto = builder.nights(from: samples, preferredSource: nil)
        XCTAssertEqual(auto.count, 1)
        XCTAssertEqual(auto[0].source, "Mi Fitness")
        XCTAssertEqual(auto[0].asleep, 8 * T.hour, accuracy: 1)

        let preferred = builder.nights(from: samples, preferredSource: "WHOOP")
        XCTAssertEqual(preferred[0].source, "WHOOP")
        XCTAssertEqual(preferred[0].asleep, 6.5 * T.hour, accuracy: 1)
    }

    func testPreferredSourceMissingFallsBackToLongest() {
        let nights = builder.nights(from: [
            T.s("2026-12-10 23:00", "2026-12-11 07:00", .asleep, "Mi Fitness"),
        ], preferredSource: "WHOOP")
        XCTAssertEqual(nights[0].source, "Mi Fitness")
    }

    func testOverlapWithinSourceNoDoubleCount() {
        let nights = builder.nights(from: [
            T.s("2026-12-10 23:00", "2026-12-11 02:00", .asleep),
            T.s("2026-12-11 01:00", "2026-12-11 05:00", .core),
        ], preferredSource: nil)
        XCTAssertEqual(nights[0].asleep, 6 * T.hour, accuracy: 1)
    }

    func testInBedOnly() {
        let nights = builder.nights(from: [
            T.s("2026-12-10 23:00", "2026-12-11 07:00", .inBed, "iPhone"),
        ], preferredSource: nil)
        XCTAssertEqual(nights.count, 1)
        XCTAssertEqual(nights[0].asleep, 0)
        XCTAssertTrue(nights[0].inBedOnly)
        XCTAssertEqual(nights[0].bedtime, T.d("2026-12-10 23:00"))
    }

    func testAwakeLowersEfficiency() {
        let nights = builder.nights(from: [
            T.s("2026-12-10 23:00", "2026-12-11 07:00", .inBed),
            T.s("2026-12-10 23:00", "2026-12-11 03:00", .asleep),
            T.s("2026-12-11 03:00", "2026-12-11 04:00", .awake),
            T.s("2026-12-11 04:00", "2026-12-11 07:00", .asleep),
        ], preferredSource: nil)
        XCTAssertEqual(nights[0].asleep, 7 * T.hour, accuracy: 1)
        XCTAssertEqual(nights[0].efficiency ?? 0, 0.875, accuracy: 0.001)
        XCTAssertEqual(nights[0].stages[.awake] ?? 0, T.hour, accuracy: 1)
    }

    func testDSTNight() {
        // 2026-10-25 03:00 CEST → 02:00 CET: между 00:00 и 07:00 по часам проходит 8 часов.
        let nights = builder.nights(from: [
            T.s("2026-10-25 00:00", "2026-10-25 07:00", .asleep),
        ], preferredSource: nil)
        XCTAssertEqual(nights.count, 1)
        XCTAssertEqual(nights[0].id, "2026-10-25")
        XCTAssertEqual(nights[0].asleep, 28800, accuracy: 1)
    }

    func testNightsSortedNewestFirst() {
        let nights = builder.nights(from: [
            T.s("2026-12-08 23:00", "2026-12-09 07:00", .asleep),
            T.s("2026-12-10 23:00", "2026-12-11 07:00", .asleep),
            T.s("2026-12-09 23:00", "2026-12-10 07:00", .asleep),
        ], preferredSource: nil)
        XCTAssertEqual(nights.map(\.id), ["2026-12-11", "2026-12-10", "2026-12-09"])
    }

    func testEndAtSixPMBelongsToSameDay() {
        // Граница окна: конец ровно в 18:00 — ещё ночь D (полуинтервал (D−1 18:00; D 18:00]).
        XCTAssertEqual(builder.nightId(forEnd: T.d("2026-12-11 18:00")), "2026-12-11")
        XCTAssertEqual(builder.nightId(forEnd: T.d("2026-12-11 18:01")), "2026-12-12")
    }
}
