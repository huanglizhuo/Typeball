import XCTest

final class InputWorkflowTests: XCTestCase {
    func testEdgeContactPromotesNeighborAndDirectUndoPreservesPrefix() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ct-draft-qa", UUID().uuidString, "-clothtype.language", "en", "-clothtype.automaticWordSpace", "NO",
                               "-clothtype.animateCompletions", "NO"]
        app.launch()
        app.buttons["home.try"].tap()
        let letterV = app.descendants(matching: .any)["mechanical.key.v"]
        XCTAssertTrue(letterV.waitForExistence(timeout: 5))
        letterV.coordinate(withNormalizedOffset: CGVector(dx: 0.09, dy: 0.5)).tap()
        for letter in "ook" {
            app.descendants(matching: .any)["mechanical.key." + String(letter)].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        let typed = app.buttons["Vook"]
        let first = app.buttons["Cook"]
        XCTAssertTrue(typed.waitForExistence(timeout: 3))
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        XCTAssertLessThan(first.frame.minX, app.buttons["Book"].frame.minX)
        first.tap()
        let editor = app.textViews["trial.manuscript"]
        XCTAssertEqual(editor.value as? String, "Cook")
        app.buttons["恢复 Vook"].tap()
        XCTAssertEqual(editor.value as? String, "Vook")
    }

    func testCandidateCursorAndColdDraftReplay() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ct-draft-qa", UUID().uuidString, "-clothtype.language", "en", "-clothtype.automaticWordSpace", "YES",
                               "-clothtype.animateCompletions", "YES"]
        let editor = app.textViews["trial.manuscript"]
        func openDraft() {
            app.launch()
            let trial = app.buttons["home.try"]
            XCTAssertTrue(trial.waitForExistence(timeout: 8))
            trial.tap()
            XCTAssertTrue(editor.waitForExistence(timeout: 5))
        }
        func key(_ name: String) -> XCUICoordinate {
            let hit = app.descendants(matching: .any)["mechanical.key."+name]
            XCTAssertTrue(hit.waitForExistence(timeout: 4), name)
            return hit.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        }
        func expectText(_ text: String) {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: editor)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 4), .completed, "Expected \(text); saw \(String(describing: editor.value))")
        }
        openDraft()
        XCTAssertTrue(app.staticTexts["敲一个键，开始试打"].exists || editor.value as? String == "")
        XCTAssertFalse(app.buttons["重播打字"].isEnabled)
        for c in "gello" { key(String(c)).tap() }
        expectText("Gello")
        let hello = app.buttons["Hello"]
        XCTAssertTrue(hello.waitForExistence(timeout: 4))
        hello.tap()
        expectText("Hello ")
        app.buttons["恢复 Gello"].tap()
        expectText("Gello")
        key("space").tap()
        for c in "abcd" { key(String(c)).tap() }
        expectText("Gello abcd")
        let space = key("space")
        space.press(forDuration: 0.55)
        expectText("Gello abcd")
        space.press(forDuration: 0.55, thenDragTo: space.withOffset(CGVector(dx: -32, dy: 0)),
                    withVelocity: .slow, thenHoldForDuration: 0.1)
        expectText("Gello abcd")
        app.terminate()
        openDraft()
        expectText("Gello abcd")
        key("x").tap()
        expectText("Gello axbcd")
        let movingSpace = key("space")
        movingSpace.press(forDuration: 0.55, thenDragTo: movingSpace.withOffset(CGVector(dx: 36, dy: 0)),
                          withVelocity: .slow, thenHoldForDuration: 0.1)
        key("return").tap()
        key("k").tap()
        expectText("Gello axbcd\nK")
        app.terminate()
        openDraft()
        expectText("Gello axbcd\nK")
        let play = app.buttons["重播打字"]
        play.tap()
        let replayed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "replay-matched"), object: play)
        XCTAssertEqual(XCTWaiter.wait(for: [replayed], timeout: 20), .completed)
        expectText("Gello axbcd\nK")

        func clearFromMenu() {
            app.buttons["trial.more"].tap()
            app.buttons["清空文稿"].tap()
            XCTAssertFalse(play.isEnabled)
        }
        clearFromMenu()
        app.buttons["trial.undoClear"].tap()
        expectText("Gello axbcd\nK")
        clearFromMenu()
        app.terminate()
        openDraft()
        XCTAssertFalse(play.isEnabled)
    }
}
