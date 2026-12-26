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

    func testSettingsShowsVLADIBrandWebsite() {
        let app = XCUIApplication()
        app.launchArguments += ["-renovate.welcome.seen.v1", "YES", "-renovate.settings.language", "ru"]
        app.launch()
        if app.buttons["Продолжить"].exists { app.buttons["Продолжить"].tap() }
        XCTAssertTrue(app.navigationBars["RenovateIt"].waitForExistence(timeout: 8))
        let settings = app.staticTexts["Настройки"].firstMatch
        for _ in 0..<6 where !settings.isHittable { app.swipeUp() }
        XCTAssertTrue(settings.isHittable)
        guard settings.isHittable else { return }
        settings.tap()
        XCTAssertTrue(app.navigationBars["Настройки"].waitForExistence(timeout: 6))
        let brand = app.descendants(matching: .any)["renovate.settings.brand-website"].firstMatch
        for _ in 0..<6 where !brand.isHittable { app.swipeUp() }
        XCTAssertTrue(brand.isHittable)
        XCTAssertTrue(brand.label.contains("VLADI Mobile Tools & Vision · vladi.fi"))
    }

    func testRoomPaintPDFCanBeSavedAndReopenedAfterRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let suffix = UUID().uuidString.prefix(6)
        let project = "QA Project \(suffix)"
        let room = "QA Room \(suffix)"
        app.launchArguments += ["-renovate.welcome.seen.v1", "YES", "-renovate.settings.language", "ru"]

        func tap(_ element: XCUIElement) {
            if !element.waitForExistence(timeout: 2) || !element.isHittable {
                for _ in 0..<6 where !element.isHittable { app.swipeUp() }
            }
            XCTAssertTrue(element.isHittable, element.debugDescription)
            element.tap()
        }
        func enter(_ value: String, in field: XCUIElement) {
            tap(field)
            field.typeText(value)
        }
        func openProjects() {
            if app.buttons["Продолжить"].exists { app.buttons["Продолжить"].tap() }
            XCTAssertTrue(app.navigationBars["RenovateIt"].waitForExistence(timeout: 10))
            tap(app.descendants(matching: .any)["home.rooms"].firstMatch)
        }

        app.launch()
        openProjects()
        tap(app.buttons["Добавить проект"])
        let newProject = app.alerts["Новый проект"]
        enter(project, in: newProject.textFields.firstMatch)
        tap(newProject.buttons["Создать"])
        tap(app.staticTexts[project])
        tap(app.buttons["Добавить помещение"])
        enter(room, in: app.textFields["Название помещения"])
        enter("3", in: app.textFields["Ширина, м"])
        enter("4", in: app.textFields["Длина, м"])
        enter("2", in: app.textFields["Высота стен, м"])
        tap(app.navigationBars["Новое помещение"].buttons["Создать"])

        tap(app.staticTexts[room])
        tap(app.staticTexts["Краска"])
        enter("8", in: app.textFields["Укрывистость, м²/л"])
        enter("5", in: app.textFields["Объём банки, л"])
        enter("30", in: app.textFields["Цена банки"])
        tap(app.buttons["Рассчитать"])
        XCTAssertTrue(app.navigationBars["Сколько купить"].waitForExistence(timeout: 10))
        tap(app.buttons["room.results.save"])
        XCTAssertTrue(app.staticTexts["PDF сохранён в разделе «Сохранённые PDF» этого помещения."].waitForExistence(timeout: 10))

        app.terminate()
        app.launch()
        openProjects()
        tap(app.staticTexts[project])
        tap(app.staticTexts[room])
        tap(app.staticTexts["Сохранённые PDF"])
        XCTAssertTrue(app.navigationBars["Сохранённые PDF"].waitForExistence(timeout: 10))
        tap(app.staticTexts["Краска"])
        XCTAssertTrue(app.buttons["Поделиться PDF"].waitForExistence(timeout: 10),
                      "A share action is exposed only for a PDF loaded by PDFKit")
    }
}
