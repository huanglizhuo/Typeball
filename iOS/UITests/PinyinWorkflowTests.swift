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
        press("numbers"); press("！"); press("letters")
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

    func testExpandedCandidatesAndChineseSettings() {
        continueAfterFailure = false
        let device = XCUIDevice.shared
        device.orientation = .portrait
        device.appearance = .light
        defer {
            device.orientation = .portrait
            device.appearance = .light
        }
        let app = XCUIApplication()
        app.launchArguments = ["-ct-draft-qa", UUID().uuidString, "-clothtype.automaticWordSpace", "NO",
                               "-clothtype.animateCompletions", "NO"]
        app.launch()
        XCTAssertTrue(app.buttons["home.try"].waitForExistence(timeout: 15))
        app.buttons["home.try"].tap()
        let editor = app.textViews["trial.manuscript"]
        func key(_ name: String) -> XCUIElement { app.descendants(matching: .any)["mechanical.key." + name] }
        func type(_ text: String) {
            for c in text {
                XCTAssertTrue(key(String(c)).waitForExistence(timeout: 4), String(c))
                key(String(c)).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
        }
        XCTAssertTrue(key("language").waitForExistence(timeout: 5))
        if key("language").value as? String != "中文" { key("language").tap() }

        let expand = app.buttons["pinyin.expand"]
        let grid = app.collectionViews["pinyin.grid"]
        XCTAssertFalse(expand.exists)
        type("yi")
        XCTAssertEqual(expand.label, "展开候选")
        attach("bar-expand")
        expand.tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 3))
        XCTAssertEqual(expand.label, "收起候选")
        XCTAssertFalse(key("q").isHittable)
        attach("grid-light")
        device.appearance = .dark
        sleep(1)
        attach("grid-dark")
        device.appearance = .light
        for _ in 0..<6 { grid.swipeUp() }
        attach("grid-scrolled")
        let later = grid.buttons.allElementsBoundByIndex.first {
            $0.isHittable && (Int($0.identifier.dropFirst("pinyin.grid.".count)) ?? 0) >= 50
        }
        guard let later else { return XCTFail("没有滚到第二页候选") }
        let word = later.label
        later.tap()
        let chosen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", word), object: editor)
        XCTAssertEqual(XCTWaiter.wait(for: [chosen], timeout: 4), .completed)
        XCTAssertFalse(grid.exists)
        XCTAssertTrue(key("q").isHittable)

        // 部分选词后网格留着，显示剩余拼音的候选（已在栏里完整露出的不重复进面板）。
        type("nihao")
        expand.tap()
        let barNi = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'pinyin.candidate.' AND label == '你'")).firstMatch
        if barNi.exists && barNi.isHittable { barNi.tap() } else { grid.buttons.matching(NSPredicate(format: "label == '你'")).firstMatch.tap() }
        XCTAssertTrue(grid.exists)
        let remaining = grid.buttons.allElementsBoundByIndex.first {
            $0.isHittable && $0.identifier.hasPrefix("pinyin.grid.")
        }
        guard let remaining else { return XCTFail("部分选词后网格没有剩余候选") }
        attach("grid-partial")
        remaining.tap()
        XCTAssertFalse(grid.exists)

        device.orientation = .landscapeLeft
        sleep(1)
        type("shi")
        attach("landscape-bar")
        expand.tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 3))
        attach("grid-landscape")
        grid.swipeUp()
        expand.tap()
        XCTAssertFalse(grid.exists)
        // R59：组词时齿轮让位给拼音，删空后回来。
        for _ in 0..<3 { key("delete").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        app.buttons["键盘设置"].tap()
        XCTAssertTrue(app.tables.firstMatch.waitForExistence(timeout: 4))
        attach("panel-landscape-top")
        app.tables.firstMatch.swipeUp()
        attach("panel-landscape-bottom")
        app.buttons["返回键盘"].tap()
        device.orientation = .portrait
        sleep(1)

        // 键盘内设置面板。
        app.buttons["键盘设置"].tap()
        let table = app.tables.firstMatch
        XCTAssertTrue(table.waitForExistence(timeout: 4))
        attach("panel-top")
        let clear = app.buttons["清除已学词语"]
        for _ in 0..<4 where !clear.isHittable { table.swipeUp() }
        attach("panel-chinese")
        clear.tap()
        let confirm = app.buttons["再点一次确认清除"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 2))
        attach("panel-confirm")
        confirm.tap()
        XCTAssertTrue(app.buttons["已清除"].waitForExistence(timeout: 2))
        XCTAssertTrue(clear.waitForExistence(timeout: 4))
        table.swipeUp()
        attach("panel-bottom")
        app.buttons["返回键盘"].tap()

        // App 设置页。
        app.terminate()
        app.launch()
        app.buttons["home.settings"].tap()
        XCTAssertTrue(app.tables.firstMatch.waitForExistence(timeout: 4))
        attach("settings-top")
        for _ in 0..<5 where !clear.isHittable { app.tables.firstMatch.swipeUp() }
        attach("settings-chinese")
        clear.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 2))
        confirm.tap()
        XCTAssertTrue(app.buttons["已清除"].waitForExistence(timeout: 2))
        attach("settings-cleared")
        app.tables.firstMatch.swipeUp()
        app.tables.firstMatch.swipeUp()
        attach("settings-bottom")
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
