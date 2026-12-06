import XCTest

extension XCUIElement {
    @discardableResult
    func waitTo(_ timeout: TimeInterval = 8, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(waitForExistence(timeout: timeout), "Нет элемента \(self)", file: file, line: line)
        return self
    }

    /// Нажатие на переключатель (в iOS 17+ тап по центру строки не всегда переключает).
    func tapSwitch() {
        coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    }

    func clearAndType(_ text: String) {
        tap()
        typeText(text)
    }
}

extension XCUIApplication {
    func el(_ id: String) -> XCUIElement { descendants(matching: .any)[id].firstMatch }

    func tab(_ title: String) { el("tab-\(title)").waitTo().tap() }

    func more(_ title: String) {
        tab("Ещё")
        let row = el("more-\(title)")
        if !row.waitForExistence(timeout: 4) || !row.isHittable { swipeUp() }
        row.waitTo().tap()
    }

    func back() {
        let b = navigationBars.buttons.element(boundBy: 0)
        if b.waitForExistence(timeout: 3) { b.tap() }
    }

    /// Прокручивает экран, пока элемент не станет доступен для нажатия.
    func scrollTo(_ e: XCUIElement, maxSwipes: Int = 8) {
        var n = 0
        while (!e.exists || !e.isHittable) && n < maxSwipes { swipeUp(); n += 1 }
    }

    func hideKeyboard() {
        guard keyboards.count > 0 else { return }
        let done = buttons["keyboardDone"].firstMatch
        if done.waitForExistence(timeout: 2) { done.tap() }
    }
}
