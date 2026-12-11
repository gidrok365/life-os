import XCTest
@testable import LifeOSCore

final class SleepTrendsTests: XCTestCase {
    private func night(_ id: String, bed: String, wake: String, asleep: Double, inBedOnly: Bool = false) -> SleepNight {
        SleepNight(id: id, bedtime: T.d(bed), wake: T.d(wake), asleep: asleep * T.hour,
                   stages: [:], source: "Mi Fitness", isManual: false, quality: nil, inBedOnly: inBedOnly)
    }

    func testAverageAcrossMidnight() {
        let nights = [
            night("2026-12-11", bed: "2026-12-10 23:00", wake: "2026-12-11 07:00", asleep: 8),
            night("2026-12-10", bed: "2026-12-10 01:00", wake: "2026-12-10 07:00", asleep: 6),
        ]
        let t = SleepTrends.trend(nights, days: 7, endingOn: "2026-12-11", calendar: T.calendar)
        XCTAssertEqual(t.nights, 2)
        XCTAssertEqual(t.avgAsleep ?? 0, 7 * T.hour, accuracy: 1)
        XCTAssertEqual(SleepTrends.clock(fromMinutesSince18: t.avgBedtimeMinutesFrom18 ?? -1), "00:00")
        XCTAssertEqual(t.bedtimeSpreadMinutes ?? 0, 60, accuracy: 0.01)
    }

    func testWindowExcludesOld() {
        let nights = [
            night("2026-12-11", bed: "2026-12-10 23:00", wake: "2026-12-11 07:00", asleep: 8),
            night("2026-11-01", bed: "2026-10-31 23:00", wake: "2026-11-01 07:00", asleep: 4),
        ]
        let t = SleepTrends.trend(nights, days: 30, endingOn: "2026-12-11", calendar: T.calendar)
        XCTAssertEqual(t.nights, 1)
        XCTAssertEqual(t.avgAsleep ?? 0, 8 * T.hour, accuracy: 1)
    }

    func testEmpty() {
        let t = SleepTrends.trend([], days: 7, endingOn: "2026-12-11", calendar: T.calendar)
        XCTAssertEqual(t, SleepTrend(nights: 0, avgAsleep: nil, avgBedtimeMinutesFrom18: nil,
                                     bedtimeSpreadMinutes: nil, avgEfficiency: nil))
    }

    func testInBedOnlyExcludedFromAsleep() {
        let nights = [
            night("2026-12-11", bed: "2026-12-10 23:00", wake: "2026-12-11 07:00", asleep: 8),
            night("2026-12-10", bed: "2026-12-09 23:00", wake: "2026-12-10 07:00", asleep: 0, inBedOnly: true),
        ]
        let t = SleepTrends.trend(nights, days: 7, endingOn: "2026-12-11", calendar: T.calendar)
        XCTAssertEqual(t.avgAsleep ?? 0, 8 * T.hour, accuracy: 1)
    }

    func testClockFormatting() {
        XCTAssertEqual(SleepTrends.clock(fromMinutesSince18: 0), "18:00")
        XCTAssertEqual(SleepTrends.clock(fromMinutesSince18: 345), "23:45")
        XCTAssertEqual(SleepTrends.clock(fromMinutesSince18: 410), "00:50")
    }
}
