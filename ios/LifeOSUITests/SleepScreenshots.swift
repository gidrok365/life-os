import XCTest

/// Скриншоты и сквозные проверки раздела «Сон». Данные только тестовые (генерируются здесь).
final class SleepScreenshots: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    // MARK: Фикстура

    /// 14 тестовых ночей до сегодняшнего утра: два источника, фазы, одна ночь «только в постели».
    private func fixtureJSON() -> String {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let iso = ISO8601DateFormatter()
        var items: [[String: String]] = []
        func add(_ start: Date, _ minutes: Int, _ stage: String, _ source: String) {
            items.append(["start": iso.string(from: start),
                          "end": iso.string(from: start.addingTimeInterval(Double(minutes) * 60)),
                          "stage": stage, "source": source])
        }
        let bedOffsets = [-50, -20, 10, -35, 40, -10, 25, -45, 5, 55, -25, 15, -5, 30]
        for i in 0..<14 {
            let day = cal.date(byAdding: .day, value: -i, to: today)!
            let bed = day.addingTimeInterval(Double(bedOffsets[i]) * 60)
            if i == 9 { add(bed, 470, "inBed", "iPhone"); continue }
            var t = bed
            for (stage, minutes) in [("core", 95), ("deep", 55), ("rem", 40), ("awake", 10), ("core", 80), ("deep", 30), ("rem", 45 + i * 3)] {
                add(t, minutes, stage, "Mi Fitness"); t = t.addingTimeInterval(Double(minutes) * 60)
            }
            if i % 3 == 0 { add(bed.addingTimeInterval(600), 380, "asleep", "WHOOP") }
        }
        let data = try! JSONSerialization.data(withJSONObject: items)
        return String(data: data, encoding: .utf8)!
    }

    private func launch(filled: Bool, dark: Bool, extraLarge: Bool = false) -> XCUIApplication {
        XCUIDevice.shared.appearance = dark ? .dark : .light
        let app = XCUIApplication()
        app.launchEnvironment["LIFEOS_UITEST_FIXTURE"] = filled ? fixtureJSON() : "[]"
        if filled { app.launchEnvironment["LIFEOS_UITEST_HEALTH_REQUESTED"] = "1" }
        if extraLarge {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        }
        app.launch()
        return app
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: Тесты

    func testFilledLight() { filled(dark: false) }
    func testFilledDark() { filled(dark: true) }

    private func filled(dark: Bool) {
        let theme = dark ? "dark" : "light"
        let app = launch(filled: true, dark: dark)
        XCTAssertTrue(app.descendants(matching: .any)["lastNight"].waitForExistence(timeout: 10))
        sleep(1)
        shot("01-sleep-top-\(theme)")
        app.swipeUp()
        sleep(1)
        shot("02-sleep-trends-\(theme)")
        app.buttons["30 дней"].firstMatch.tap()
        sleep(1)
        shot("03-sleep-trends30-\(theme)")
        app.swipeUp(); app.swipeUp()
        sleep(1)
        shot("04-sleep-bottom-\(theme)")
        app.buttons["addManual"].tap()
        XCTAssertTrue(app.buttons["saveManual"].waitForExistence(timeout: 5))
        shot("05-manual-sheet-\(theme)")
    }

    func testEmptyStateAndManualEntry() {
        let app = launch(filled: false, dark: true)
        XCTAssertTrue(app.descendants(matching: .any)["emptyState"].waitForExistence(timeout: 10))
        shot("06-empty-dark")
        app.buttons["emptyManual"].tap()
        XCTAssertTrue(app.buttons["saveManual"].waitForExistence(timeout: 5))
        app.buttons["saveManual"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["lastNight"].waitForExistence(timeout: 5))
        shot("07-after-manual-dark")
    }

    func testAccessibilityExtraLarge() {
        let app = launch(filled: true, dark: false, extraLarge: true)
        XCTAssertTrue(app.descendants(matching: .any)["lastNight"].waitForExistence(timeout: 10))
        sleep(1)
        shot("08-xl-top-light")
        app.swipeUp()
        sleep(1)
        shot("09-xl-trends-light")
    }
}
