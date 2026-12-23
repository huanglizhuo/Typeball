import XCTest

final class GuideWorkflowTests: XCTestCase {
    /// 时间戳盖过模拟器里此前测试写进 App Group 的值。
    private func launch(language: String, keyboards: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ct-draft-qa", UUID().uuidString, "-clothtype.language", language,
                               "-clothtype.language.changedAt", "9999999999", "-AppleKeyboards", keyboards]
        app.launch()
        XCTAssertTrue(app.buttons["home.guide"].waitForExistence(timeout: 8))
        return app
    }

    private func text(_ app: XCUIApplication, containing part: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    func testHomeNamesBothLanguagesAndGuidePracticeSucceeds() {
        let app = launch(language: "zh-Hans", keyboards: "()")
        XCTAssertTrue(app.staticTexts["中文拼音 · 英文"].exists)
        XCTAssertTrue(text(app, containing: "你好，世界").exists)
        app.buttons["home.guide"].tap()
        XCTAssertTrue(app.staticTexts["未完成"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["guide.openSettings"].exists)
        XCTAssertFalse(app.buttons["guide.practice"].exists)
        XCTAssertTrue(text(app, containing: "输入内容不会上传。").exists)

        let field = app.textFields["guide.practice.field"]
        XCTAssertEqual(field.placeholderValue, "输入 nihao，选「你好」")
        while !field.isHittable { app.swipeUp() }
        field.tap()
        XCTAssertFalse(app.staticTexts["guide.success"].exists)
        field.typeText("你好")
        XCTAssertTrue(app.staticTexts["guide.success"].waitForExistence(timeout: 4))
        // 键盘还在（或重新弹出）时，页面应滚到成功提示可见。
        let visible = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"),
                                                object: app.staticTexts["guide.success"])
        XCTAssertEqual(XCTWaiter.wait(for: [visible], timeout: 5), .completed, "键盘弹出时仍看得到成功提示")
    }

    func testEnabledEnglishGuide() {
        let app = launch(language: "en", keyboards: "(com.clothpath.typeball.keyboard)")
        XCTAssertTrue(text(app, containing: "Hello, world").exists)
        app.buttons["home.guide"].tap()
        XCTAssertTrue(app.staticTexts["已完成"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["guide.openSettings"].exists)
        app.buttons["guide.practice"].tap()
        let field = app.textFields["guide.practice.field"]
        XCTAssertEqual(field.placeholderValue, "输入 hello 试试")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
        field.typeText("Hello")
        XCTAssertTrue(app.staticTexts["guide.success"].waitForExistence(timeout: 4))
    }

    /// 首页「开启击键声」提示：声音开着且键盘没带完全访问出现过时显示，关声音后不显示。
    func testHomeSuggestsFullAccessOnlyWithSoundOn() {
        let app = XCUIApplication()
        app.launchArguments = ["-clothtype.soundEnabled", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["home.fullAccess"].waitForExistence(timeout: 6))
        app.terminate()
        app.launchArguments = ["-clothtype.soundEnabled", "NO"]
        app.launch()
        XCTAssertTrue(app.buttons["home.guide"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["home.fullAccess"].exists)
    }
}
