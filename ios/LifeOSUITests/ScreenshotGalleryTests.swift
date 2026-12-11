import XCTest

/// Галерея для дизайн-ревью: тема × размер шрифта × пустые/заполненные данные.
/// Данные — вымышленные (-uitest-seed). Скриншоты сохраняются во вложения xcresult, CI их извлекает.
final class ScreenshotGalleryTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    var device: String {
        (ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? "device").replacingOccurrences(of: " ", with: "_")
    }

    func testGallery() {
        let only = ProcessInfo.processInfo.environment["GALLERY_ONLY"] // напр. "dark-standard-filled" для быстрого прогона
        for theme in ["light", "dark"] {
            for size in ["standard", "axxl"] {
                for state in ["empty", "filled"] {
                    let combo = "\(theme)-\(size)-\(state)"
                    if let only, !only.isEmpty, only != combo { continue }
                    capture(theme: theme, size: size, state: state)
                }
            }
        }
        onboarding()
    }

    private func launch(_ extra: [String], theme: String, size: String) -> XCUIApplication {
        let app = XCUIApplication()
        var args = ["-uitest-clock", "11:20", "-uitest-theme", theme, "-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"] + extra
        if size == "axxl" { args += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] }
        app.launchArguments = args
        app.launch()
        return app
    }

    private func shot(_ app: XCUIApplication, _ prefix: String, _ name: String) {
        sleep(1) // даём анимациям завершиться
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = "\(device)__\(prefix)__\(name)"
        a.lifetime = .keepAlways
        add(a)
    }

    /// Закрывает открытый лист (кнопка «Отмена» или свайп вниз), чтобы панель вкладок была доступна.
    private func closeSheet(_ app: XCUIApplication) {
        for title in ["Отмена", "Закрыть"] {
            let b = app.navigationBars.buttons[title].firstMatch
            if b.exists && b.isHittable { b.tap(); break }
        }
        var n = 0
        while !app.el("tab-Сегодня").isHittable && n < 3 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
            n += 1
        }
    }

    private func capture(theme: String, size: String, state: String) {
        let app = launch(["-uitest-seed", state] + (state == "filled" ? ["-uitest-safety"] : []), theme: theme, size: size)
        let p = "\(theme)-\(size)-\(state)"
        guard app.el("tab-Сегодня").waitForExistence(timeout: 15) else {
            shot(app, p, "00-startup-failed"); app.terminate(); return
        }
        shot(app, p, "01-today")
        app.swipeUp(); shot(app, p, "02-today-scrolled")

        if app.el("startMorning").waitForExistence(timeout: 2) {
            app.swipeDown(); app.swipeDown()
            if app.el("startMorning").isHittable { app.el("startMorning").tap(); shot(app, p, "03-morning"); closeSheet(app) }
        }

        app.tab("План"); shot(app, p, "04-plan")
        app.segmentedControls["planSegment"].buttons["Задачи"].tapIfExists(); shot(app, p, "05-tasks")
        app.el("addTask").tapIfExists()
        if app.switches["taskHasTime"].waitForExistence(timeout: 3) {
            app.switches["taskHasTime"].tapSwitch()
            shot(app, p, "06-task-editor")
            closeSheet(app)
        }

        closeSheet(app)
        app.tab("Дневник"); shot(app, p, "07-journal")
        app.tab("Ещё"); shot(app, p, "08-more")

        for (i, item) in ["Аналитика", "Ассистент", "Восстановление", "Цели", "Память", "Здоровье", "Настройки", "Данные и резервная копия", "Сон"].enumerated() {
            app.more(item)
            shot(app, p, String(format: "%02d-", 10 + i) + item.replacingOccurrences(of: " ", with: "_"))
            app.back()
        }

        app.more("Сон")
        app.swipeUp(); shot(app, p, "19-Сон-scrolled")
        app.back()

        app.el("micButton").tapIfExists()
        if app.el("parseVoice").waitForExistence(timeout: 3) {
            shot(app, p, "20-voice")
        }
        app.terminate()
    }

    private func onboarding() {
        let app = launch(["-uitest-reset"], theme: "dark", size: "standard")
        guard app.el("onboardingNext").waitForExistence(timeout: 15) else { return }
        shot(app, "dark-standard-new", "00-onboarding-1")
        app.el("onboardingNext").tap()
        shot(app, "dark-standard-new", "00-onboarding-2")
        app.terminate()
        let light = launch(["-uitest-reset"], theme: "light", size: "standard")
        if light.el("onboardingNext").waitForExistence(timeout: 15) { shot(light, "light-standard-new", "00-onboarding-1") }
        light.terminate()
    }
}

extension XCUIElement {
    func tapIfExists() {
        if waitForExistence(timeout: 2), isHittable { tap() }
    }
}
