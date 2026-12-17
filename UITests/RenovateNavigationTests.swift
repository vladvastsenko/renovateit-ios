import XCTest

final class RenovateNavigationTests: XCTestCase {
    func testNativeModulesOpenFromHome() {
        let routes = [
            ("paint", "RenovateIt · Краска"), ("rooms", "Проекты"),
            ("floor", "Напольные покрытия"), ("tiles", "Плитка"),
            ("wallpaper", "Обои"), ("catalog", "Мои материалы")
        ]
        let app = XCUIApplication()
        app.launchArguments += ["-renovate.welcome.seen.v1", "YES", "-renovate.settings.language", "ru"]
        app.launch()
        if app.buttons["Продолжить"].exists { app.buttons["Продолжить"].tap() }
        XCTAssertTrue(app.navigationBars["RenovateIt"].waitForExistence(timeout: 8))
        for (id, title) in routes {
            let item = app.descendants(matching: .any)["home." + id].firstMatch
            for _ in 0..<4 where !item.isHittable { app.swipeUp() }
            XCTAssertTrue(item.isHittable, id)
            guard item.isHittable else { return }
            item.tap()
            let navigation = app.navigationBars[title]
            XCTAssertTrue(navigation.waitForExistence(timeout: 6), id)
            let back = navigation.buttons.firstMatch
            guard back.exists else { XCTFail("No back button in " + id); return }
            back.tap()
        }
    }
}
