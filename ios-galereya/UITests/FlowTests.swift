import XCTest

/// Uses the app as a person would, on a fresh simulator. Leaves photo access granted for the unit tests.
final class FlowTests: XCTestCase {
    private func shot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/galereya-\(name).png"))
    }

    func testSortPhotosIntoAlbum() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        let alerts = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = alerts.buttons["Allow Full Access"]
        if allow.waitForExistence(timeout: 20) { shot("0-ruxsat"); allow.tap() }

        let photos = app.buttons.matching(NSPredicate(format: "label == 'Rasm'"))
        XCTAssertTrue(photos.firstMatch.waitForExistence(timeout: 20), app.debugDescription)
        sleep(2); shot("1-rasmlar")

        app.tabBars.buttons["Albomlar"].tap()
        app.buttons["Tayyor papkalarni yaratish"].tap()
        XCTAssertTrue(app.staticTexts["Yangi albom"].exists || app.buttons.containing(NSPredicate(format: "label CONTAINS 'Mebel'")).firstMatch.waitForExistence(timeout: 15))
        shot("2-albomlar")

        app.tabBars.buttons["Rasmlar"].tap()
        let before = photos.count
        photos.element(boundBy: 0).press(forDuration: 0.8)
        XCTAssertTrue(app.navigationBars["1 ta tanlandi"].waitForExistence(timeout: 5), app.debugDescription)
        photos.element(boundBy: 1).tap()
        XCTAssertTrue(app.navigationBars["2 ta tanlandi"].waitForExistence(timeout: 5))
        shot("3-tanlash")
        app.buttons["Albomga ko'chirish"].tap()
        let target = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Kompyuter stollari'")).firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5), app.debugDescription)
        sleep(1); shot("4-qayerga")
        target.tap()
        XCTAssertTrue(app.navigationBars["Rasmlar"].waitForExistence(timeout: 15))
        XCTAssertEqual(photos.count, before - 2, "moved photos leave the main screen")
        shot("5-kochgandan-keyin")

        app.tabBars.buttons["Albomlar"].tap()
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'Mebel'")).firstMatch.tap()
        let album = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Kompyuter stollari'")).firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 5))
        sleep(1); shot("6-mebel")
        album.tap()
        XCTAssertTrue(app.navigationBars["Kompyuter stollari"].waitForExistence(timeout: 5))
        XCTAssertTrue(photos.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(photos.count, 2)
        photos.firstMatch.tap()
        XCTAssertTrue(app.buttons["Ko'chirish"].waitForExistence(timeout: 5), app.debugDescription)
        sleep(2); shot("7-korish")
    }
}
