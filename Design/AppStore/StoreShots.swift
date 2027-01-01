import XCTest

/// Copied into a scratch copy of iOS/UITests by capture.sh; not part of the app project.
final class StoreShots: XCTestCase {
    private var app = XCUIApplication()
    private let env = ProcessInfo.processInfo.environment
    private var locale: String { env["STORE_LOCALE"]! }
    private var zh: Bool { locale == "zh-Hans" }

    private func launch(_ input: String) {
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(zh ? "zh-Hans" : "en"))", "-AppleLocale", zh ? "zh_CN" : "en_US",
            "-clothtype.language", input, "-clothtype.language.changedAt", "9999999999",
            "-clothtype.ballHintSeen", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["home.try"].waitForExistence(timeout: 20))
    }
    private func shot(_ name: String) {
        sleep(2)
        try! XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: env["STORE_OUT"]! + "/" + name + ".png"))
    }
    private func key(_ name: String) {
        let k = app.descendants(matching: .any)["mechanical.key." + name]
        XCTAssertTrue(k.waitForExistence(timeout: 10), name)
        k.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }
    private func type(_ s: String) { for c in s { key(c == " " ? "space" : String(c)) } }
    private func punct(_ p: String) { key(p) }

    private func openTrial(_ input: String) {
        launch(input)
        app.buttons["home.try"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["mechanical.key.q"].waitForExistence(timeout: 15))
        sleep(3)
        let editor = app.textViews["trial.manuscript"]
        if (editor.value as? String)?.isEmpty == false {
            app.buttons["trial.more"].tap()
            app.buttons[zh ? "清空文稿" : "Clear text"].firstMatch.tap()
            sleep(10)
        }
    }

    func testShots() {
        continueAfterFailure = false
        openTrial(locale == "zh-Hans" ? "zh-Hans" : "en")
        if zh {
            type("chuangwaixiayule "); punct("，"); key("return")
            type("womenyiqihechaba ")
            // A new composition replaces the undo chip (raw pinyin) in the candidate bar.
            type("manman")
            XCTAssertTrue(app.buttons["pinyin.candidate.0"].waitForExistence(timeout: 10))
        } else {
            type("rain on the window"); punct(","); key("return"); type("a pot of tea"); punct(","); key("return")
            type("one letter at a ti")
        }
        shot("01-type")

        openTrial("zh-Hans")
        type("zaoshanghao "); punct("，"); key("return")
        type("jintiantianqihenhao "); punct("。"); key("return")
        type("zhognwen")
        XCTAssertTrue(app.buttons["pinyin.candidate.0"].waitForExistence(timeout: 10))
        shot("02-pinyin")

        openTrial("en")
        type("good morning"); punct("."); key("return"); type("please pass teh ")
        shot("03-autocorrect")
        // Caption 3: one backspace after the correction restores what was typed.
        let manuscript = app.textViews["trial.manuscript"]
        func text() -> String { (manuscript.value as? String ?? "").trimmingCharacters(in: .whitespaces) }
        XCTAssertTrue(text().hasSuffix("pass the"), text())
        key("delete")
        sleep(1)
        XCTAssertTrue(text().hasSuffix("pass teh"), text())

        launch(zh ? "zh-Hans" : "en")
        shot("04-home")

        app.buttons["home.settings"].tap()
        XCTAssertTrue(app.tables.firstMatch.waitForExistence(timeout: 5))
        shot("05-settings")
    }
}
