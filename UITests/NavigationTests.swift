import XCTest

final class NavigationTests: XCTestCase {
    func testLaunchScheduleHistoryAndFriends() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Моё утро"].waitForExistence(timeout: 20))
        app.buttons["Расписание"].tap()
        XCTAssertTrue(app.navigationBars["Расписание"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["Понедельник"].exists)
        app.terminate()
        app.launch()
        app.tabBars.buttons["Дневник"].tap()
        XCTAssertTrue(app.buttons["Предыдущий месяц"].waitForExistence(timeout: 5))
        app.buttons["Предыдущий месяц"].tap()
        XCTAssertTrue(app.buttons["Следующий месяц"].isEnabled)
        app.tabBars.buttons["Друзья"].tap()
        XCTAssertTrue(app.navigationBars["Друзья"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Утро"].tap()
        let sources = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Источники сигналов")).firstMatch
        if !sources.isHittable { app.swipeUp() }
        sources.tap()
        XCTAssertTrue(app.switches["Использование iPhone"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["Шаги Haylou"].exists)
    }
}
