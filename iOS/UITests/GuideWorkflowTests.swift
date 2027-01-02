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
        XCTAssertTrue(app.buttons["guide.practice"].exists)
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
        XCTAssertTrue(app.staticTexts["当前步骤"].exists)
        XCTAssertTrue(app.buttons["guide.openSettings"].exists)
        let practice = app.buttons["guide.practice"]
        while !practice.isHittable { app.swipeUp() }
        practice.tap()
        let field = app.textFields["guide.practice.field"]
        XCTAssertEqual(field.placeholderValue, "输入 hello 试试")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
        field.typeText("Hello")
        XCTAssertTrue(app.staticTexts["guide.success"].waitForExistence(timeout: 4))
    }

    func testSettingsPrivacyAndAboutSubpages() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["home.settings"].waitForExistence(timeout: 6))
        app.buttons["home.settings"].tap()
        XCTAssertTrue(app.tables.firstMatch.waitForExistence(timeout: 4))
        let animation = app.switches["候选动画"]
        for _ in 0..<3 where !animation.isHittable { app.tables.firstMatch.swipeUp() }
        XCTAssertTrue(animation.exists)

        let privacy = app.descendants(matching: .any)["settings.privacy"]
        while !privacy.isHittable { app.swipeUp() }
        privacy.tap()
        XCTAssertTrue(text(app, containing: "输入内容不会上传。").waitForExistence(timeout: 4))
        tapBack(in: app)

        let about = app.descendants(matching: .any)["settings.about"]
        while !about.isHittable { app.swipeUp() }
        about.tap()
        XCTAssertTrue(app.buttons["about.link.librime"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.descendants(matching: .any)["about.version"].exists)
        tapBack(in: app)
        XCTAssertTrue(app.tables.firstMatch.waitForExistence(timeout: 4))
    }

    private func tapBack(in app: XCUIApplication) {
        let back = app.navigationBars.firstMatch.buttons["返回"]
        if back.exists { back.tap() } else { app.navigationBars.firstMatch.buttons.element(boundBy: 0).tap() }
    }

    /// 首页「开启击键声」提示：仅在键盘已启用、声音开着且键盘没带完全访问出现过时显示。
    func testHomeSuggestsFullAccessOnlyWithSoundOn() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleKeyboards", "(com.clothpath.typeball.keyboard)", "-clothtype.soundEnabled", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["home.fullAccess"].waitForExistence(timeout: 6))
        app.terminate()
        app.launchArguments = ["-AppleKeyboards", "(com.clothpath.typeball.keyboard)", "-clothtype.soundEnabled", "NO"]
        app.launch()
        XCTAssertTrue(app.buttons["home.guide"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["home.fullAccess"].exists)
        app.terminate()
        app.launchArguments = ["-AppleKeyboards", "()", "-clothtype.soundEnabled", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["home.guide"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["home.fullAccess"].exists)
    }
}
