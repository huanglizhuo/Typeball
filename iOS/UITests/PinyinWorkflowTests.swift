import XCTest

final class PinyinWorkflowTests: XCTestCase {
    func testPinyinAndSwitchingBackToEnglish() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ct-draft-qa", UUID().uuidString, "-clothtype.automaticWordSpace", "NO",
                               "-clothtype.animateCompletions", "NO"]
        app.launch()
        app.buttons["home.try"].tap()
        let editor = app.textViews["trial.manuscript"]
        func key(_ name: String) -> XCUIElement { app.descendants(matching: .any)["mechanical.key." + name] }
        func press(_ name: String) {
            XCTAssertTrue(key(name).waitForExistence(timeout: 4), name)
            key(name).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        func type(_ text: String) { for c in text { press(String(c)) } }
        func expectText(_ text: String, line: UInt = #line) {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: editor)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 4), .completed,
                           "Expected \(text); saw \(String(describing: editor.value))", line: line)
        }
        func switchLanguage(to value: String) {
            XCTAssertTrue(key("language").waitForExistence(timeout: 5))
            if key("language").value as? String != value { press("language") }
            switchedTo(value)
        }
        func switchedTo(_ value: String) {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: key("language"))
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 3), .completed)
        }

        switchLanguage(to: "中文")
        type("nihao")
        XCTAssertEqual(app.staticTexts["pinyin.preedit"].label, "ni hao")
        XCTAssertEqual(app.buttons["pinyin.candidate.0"].label, "你好")
        attach("composing")
        press("space")
        expectText("你好")

        // 句中标点先上屏首选，再输出全角标点。
        type("shijie")
        press("numbers"); press("!"); press("letters")
        expectText("你好世界！")

        // 退格先删拼音，删空后才删正文；回车按字母上屏。
        type("ab")
        press("delete"); press("delete")
        expectText("你好世界！")
        press("delete")
        expectText("你好世界")
        type("ok"); press("return")
        expectText("你好世界ok")

        // 点选较短的候选后继续选剩余拼音。
        type("women")
        let we = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'pinyin.candidate' AND label == '我们'")).firstMatch
        XCTAssertTrue(we.waitForExistence(timeout: 3))
        we.tap()
        expectText("你好世界ok我们")

        // 切换语言时未选的拼音按字母保留，之后恢复英文联想。
        type("ni")
        switchLanguage(to: "英文")
        expectText("你好世界ok我们ni")
        press("space"); type("hello")
        expectText("你好世界ok我们ni hello")
        XCTAssertFalse(app.staticTexts["pinyin.preedit"].exists)
        attach("english")

        // 中文稿可以重播；键盘设置面板里也能切换语言。
        let play = app.buttons["重播打字"]
        play.tap()
        let replayed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "replay-matched"), object: play)
        XCTAssertEqual(XCTWaiter.wait(for: [replayed], timeout: 20), .completed)
        expectText("你好世界ok我们ni hello")
        app.buttons["键盘设置"].tap()
        XCTAssertTrue(app.tables.firstMatch.waitForExistence(timeout: 4))
        app.segmentedControls.buttons["中文"].tap()
        app.buttons["返回键盘"].tap()
        switchedTo("中文")
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
