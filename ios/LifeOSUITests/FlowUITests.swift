import XCTest

/// Сквозной сценарий из задания: онбординг → утро → план → задача с датой и временем → дневник →
/// аналитика → ассистент (локально) → восстановление с опасным симптомом → настройки → перезапуск.
final class FlowUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func launch(reset: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-clock", "08:30", "-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]
        if reset { app.launchArguments += ["-uitest-reset"] }
        app.launch()
        return app
    }

    func testFullDayFlow() {
        let app = launch(reset: true)

        // Онбординг
        app.el("onboardingNext").waitTo().tap()
        app.el("onboardingNext").waitTo()
        XCTAssertFalse(app.el("onboardingNext").isEnabled, "без согласия дальше нельзя")
        app.switches["acceptDisclaimer"].waitTo().tapSwitch()
        app.el("onboardingNext").tap()
        app.textFields["onboardingName"].waitTo().clearAndType("Тест")
        app.hideKeyboard()
        app.el("onboardingNext").tap()

        // Утро
        app.el("startMorning").waitTo(10).tap()
        let sleep = app.el("sleepHours").waitTo()
        sleep.buttons["Больше"].tap()
        sleep.buttons["Больше"].tap()
        app.scrollTo(app.el("saveMorning"))
        app.el("saveMorning").tap()
        app.el("dayDial").waitTo()

        // Задача с закреплённым временем
        app.tab("План")
        app.el("addTask").waitTo().tap()
        app.textFields["taskTitle"].waitTo().clearAndType("Созвон с командой")
        app.hideKeyboard()
        let pin = app.switches["taskHasTime"].waitTo()
        pin.tapSwitch()
        if !app.el("taskTime").waitForExistence(timeout: 3) { pin.switches.firstMatch.tap() }
        app.el("taskTime").waitTo()
        app.el("saveTask").tap()
        XCTAssertTrue(app.staticTexts["Созвон с командой"].waitForExistence(timeout: 5), "задача видна в плане")

        // Список задач
        app.segmentedControls["planSegment"].buttons["Задачи"].tap()
        XCTAssertTrue(app.staticTexts["Созвон с командой"].waitForExistence(timeout: 5))

        // Дневник
        app.tab("Дневник")
        app.textViews["journalDraft"].firstMatch.exists
            ? app.textViews["journalDraft"].tap()
            : app.textFields["journalDraft"].waitTo().tap()
        app.typeText("Спокойное утро, много сделал")
        app.hideKeyboard()
        app.el("saveJournal").waitTo().tap()
        XCTAssertTrue(app.staticTexts["Спокойное утро, много сделал"].waitForExistence(timeout: 5))

        // Аналитика
        app.more("Аналитика")
        app.el("analyticsRange").waitTo()
        app.back()

        // Ассистент, локальный режим
        app.more("Ассистент")
        let input = app.textFields["chatInput"].exists ? app.textFields["chatInput"] : app.textViews["chatInput"]
        input.waitTo().tap()
        app.typeText("Как прошла неделя?")
        app.el("chatSend").tap()
        XCTAssertTrue(app.el("chatBubble-user").waitForExistence(timeout: 5))
        // локальный движок отвечает без сети: появляется второе сообщение
        let replies = app.descendants(matching: .any).matching(identifier: "chatBubble-assistant")
        XCTAssertTrue(replies.firstMatch.waitForExistence(timeout: 10), "локальный ответ ассистента")
        app.back()

        // Восстановление и опасный симптом
        app.more("Восстановление")
        app.buttons["Включить"].waitTo().tap()
        let seizure = app.el("symptom-SEIZURE")
        app.scrollTo(seizure)
        seizure.waitTo().tap()
        app.swipeDown(); app.swipeDown()
        XCTAssertTrue(app.el("safetyBanner").waitForExistence(timeout: 5), "баннер 112 при опасном симптоме")
        XCTAssertTrue(app.el("call112").exists, "кнопка звонка 112")
        app.scrollTo(app.el("saveRecovery"))
        app.el("saveRecovery").tap()
        app.back()

        // Настройки
        app.more("Настройки")
        app.el("themePicker").waitTo()
        app.back()

        // Перезапуск: данные на месте
        app.terminate()
        let again = launch(reset: false)
        again.tab("План")
        again.segmentedControls["planSegment"].buttons["Задачи"].waitTo().tap()
        XCTAssertTrue(again.staticTexts["Созвон с командой"].waitForExistence(timeout: 8), "задача пережила перезапуск")
        again.tab("Дневник")
        XCTAssertTrue(again.staticTexts["Спокойное утро, много сделал"].waitForExistence(timeout: 5), "запись пережила перезапуск")
    }

    /// Без сети: всё выше работает локально; здесь — разбор голосовой фразы (текстом) без интернета.
    func testVoiceParsingOffline() {
        let app = launch(reset: false)
        if app.el("onboardingNext").waitForExistence(timeout: 3) {
            // онбординг ещё не пройден — этот тест работает от уже пройденного
            app.terminate()
            let a = XCUIApplication()
            a.launchArguments = ["-uitest-seed", "empty", "-uitest-clock", "08:30"]
            a.launch()
            return voice(a)
        }
        voice(app)
    }

    private func voice(_ app: XCUIApplication) {
        app.el("micButton").waitTo().tap()
        let text = app.textViews["voiceText"].exists ? app.textViews["voiceText"] : app.textFields["voiceText"]
        text.waitTo().tap()
        app.typeText("Спал 7 часов, настроение 8. Нужно купить продукты")
        app.hideKeyboard()
        app.el("parseVoice").waitTo().tap()
        let parsed = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'parsedTask-'"))
        XCTAssertTrue(parsed.firstMatch.waitForExistence(timeout: 5), "фраза разобрана в задачу без сети")
    }
}
