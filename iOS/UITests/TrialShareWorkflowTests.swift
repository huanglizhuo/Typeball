import XCTest

final class TrialShareWorkflowTests: XCTestCase {
    func testShareNeedsTextAndKeepsTheDraft() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ct-draft-qa", UUID().uuidString, "-clothtype.language", "en",
                               "-clothtype.automaticWordSpace", "NO"]
        app.launch()
        XCTAssertTrue(app.buttons["home.try"].waitForExistence(timeout: 8))
        app.buttons["home.try"].tap()
        let editor = app.textViews["trial.manuscript"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let key = app.descendants(matching: .any)["mechanical.key.h"]
        XCTAssertTrue(key.waitForExistence(timeout: 5))
        let share = app.buttons["分享稿纸"]

        app.buttons["trial.more"].tap()
        XCTAssertTrue(share.waitForExistence(timeout: 3))
        XCTAssertFalse(share.isEnabled)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.3)).tap()

        key.tap()
        app.buttons["trial.more"].tap()
        XCTAssertTrue(share.waitForExistence(timeout: 3))
        XCTAssertTrue(share.isEnabled)
        share.tap()
        let sheet = app.otherElements["ActivityListView"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 8))
        // A popover without a close button on newer systems, a sheet with one on older ones.
        let outside = app.otherElements["PopoverDismissRegion"]
        if outside.exists {
            outside.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        } else {
            app.buttons["header.closeButton"].tap()
        }
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        XCTAssertTrue(key.waitForExistence(timeout: 5))
        XCTAssertTrue(key.isHittable)
        key.tap()
        XCTAssertEqual(editor.value as? String, "Hh")
    }
}
