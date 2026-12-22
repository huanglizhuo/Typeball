import XCTest

final class SkinWorkflowTests: XCTestCase {
    private func captureMechanism(_ name: String) {
        let frame = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        frame.name = "Selectric-" + name
        frame.lifetime = .keepAlways
        add(frame)
    }

    func testSelectricKeyTravelAndReverseTyping() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ct-draft-qa", UUID().uuidString, "-clothtype.language", "en"]
        app.launch()
        app.buttons["home.try"].tap()
        let keys = app.descendants(matching: .any)
        XCTAssertTrue(keys["mechanical.key.t"].waitForExistence(timeout: 6))
        let editor = app.textViews["trial.manuscript"]
        func press(_ id: String, expected: String) {
            keys["mechanical.key." + id].press(forDuration: 0.20)
            XCTAssertEqual((editor.value as? String) ?? "", expected)
        }

        captureMechanism("rest")
        press("t", expected: "T")
        press("y", expected: "Ty")
        press("p", expected: "Typ")
        press("e", expected: "Type")
        captureMechanism("typed")
        for text in ["Typ", "Ty", "T", ""] {
            press("delete", expected: text)
        }
        captureMechanism("reset")
    }

    func testSelectricExchangesTypeballsAcrossPages() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ct-draft-qa", UUID().uuidString, "-clothtype.language", "en"]
        app.launch()
        app.buttons["home.try"].tap()
        let keys = app.descendants(matching: .any)
        XCTAssertTrue(keys["mechanical.key.t"].waitForExistence(timeout: 6))
        let editor = app.textViews["trial.manuscript"]
        func enter(_ sequence: [String], expected: String) {
            for id in sequence { keys["mechanical.key." + id].tap() }
            XCTAssertEqual(editor.value as? String, expected)
        }
        enter(["t"], expected: "T")
        captureMechanism("T")
        enter(["y", "p", "e"], expected: "Type")
        captureMechanism("E")
        enter(["numbers", "7", "9", "@"], expected: "Type79@")
        captureMechanism("number")
        enter(["symbols", "#", "%", "+"], expected: "Type79@#%+")
        captureMechanism("symbol")
        let originalText = "Type79@#%+3rt"
        enter(["numbers", "3", "letters", "r", "t"], expected: originalText)
        keys["mechanical.key.delete"].press(forDuration: 0.65)
        let shortened = try XCTUnwrap(editor.value as? String)
        XCTAssertTrue(originalText.hasPrefix(shortened))
        XCTAssertLessThan(shortened.count, originalText.count - 1)
        XCTAssertFalse(shortened.isEmpty)
        enter(["a"], expected: shortened + "a")
    }

    func testSelectricReflowsWhenRotated() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ct-draft-qa", UUID().uuidString, "-clothtype.language", "en"]
        app.launch()
        XCUIDevice.shared.orientation = .portrait
        app.buttons["home.try"].tap()
        let keys = app.descendants(matching: .any)
        XCTAssertTrue(keys["mechanical.key.s"].waitForExistence(timeout: 6))
        defer { XCUIDevice.shared.orientation = .portrait }
        let editor = app.textViews["trial.manuscript"]
        for letter in "selectric" { keys["mechanical.key." + String(letter)].tap() }
        XCTAssertEqual(editor.value as? String, "Selectric")
        let q = keys["mechanical.key.q"], p = keys["mechanical.key.p"]
        let portraitDistance = p.frame.midX - q.frame.midX
        XCUIDevice.shared.orientation = .landscapeLeft
        let resized = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            q.isHittable && p.isHittable && p.frame.midX - q.frame.midX > portraitDistance
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [resized], timeout: 6), .completed)
        q.tap()
        p.tap()
        captureMechanism("wide")
        keys["mechanical.key.delete"].tap()
        XCTAssertEqual(editor.value as? String, "Selectricq")
    }

    func testTopRowAndSettingsHitAreaAfterCropping() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ct-draft-qa", UUID().uuidString, "-clothtype.language", "en"]
        app.launch()
        app.buttons["home.try"].tap()
        let button = app.buttons["键盘设置"]
        var previous = CGRect.null
        var stableSince = ProcessInfo.processInfo.systemUptime
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard button.exists, button.isHittable else { return false }
            let frame = button.frame
            let now = ProcessInfo.processInfo.systemUptime
            if frame != previous { previous = frame; stableSince = now }
            return now - stableSince >= 0.45
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 6), .completed)
        for id in ["q", "p"] {
            let key = app.descendants(matching: .any)["mechanical.key." + id]
            XCTAssertTrue(key.waitForExistence(timeout: 4))
            key.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
        }
        XCTAssertEqual(app.textViews["trial.manuscript"].value as? String, "Qp")
        button.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.2)).tap()
        XCTAssertTrue(app.tables.firstMatch.waitForExistence(timeout: 4))
        app.buttons["返回键盘"].tap()
    }
}
