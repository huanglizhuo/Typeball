import UIKit
import XCTest

private final class ShiftReviewProxy: TypistTextProxy {
    var text = ""
    var contextBefore: String? { text }
    var contextAfter: String? { "" }
    let documentID: UUID? = UUID()
    var autocapitalizationType: UITextAutocapitalizationType = .sentences
    var keyboardType: UIKeyboardType = .default

    func moveCursor(by steps: Int) {}
    func insertText(_ new: String) { text += new }
    func deleteBackward() { if !text.isEmpty { text.removeLast() } }
}

final class ShiftReviewTests: XCTestCase {
    func testManualOneShotSequencePerGboard() {
        let engine = KeyboardInputEngine()
        XCTAssertEqual(engine.shift, .off)

        let steps: [(TimeInterval, ShiftState)] = [
            (0, .oneShot),
            (0.4, .off),
            (0.8, .oneShot),
            (0.95, .locked),
            (1.4, .off),
        ]
        for (time, expected) in steps {
            let event = engine.handleKey("shift", at: time)
            XCTAssertEqual(engine.shift, expected, "t=\(time)")
            XCTAssertTrue(event.shiftChanged, "t=\(time) 应产生 Shift 状态变化")
        }

        let letter = engine.handleKey("q", at: 1.5)
        XCTAssertEqual(letter.insertedText, "q")
        XCTAssertEqual(engine.shift, .off)

        let onAgain = engine.handleKey("shift", at: 1.8)
        XCTAssertEqual(engine.shift, .oneShot)
        XCTAssertTrue(onAgain.shiftChanged)
        let lock = engine.handleKey("shift", at: 2.0)
        XCTAssertEqual(engine.shift, .locked)
        XCTAssertTrue(lock.shiftChanged)
        let unlock = engine.handleKey("shift", at: 2.5)
        XCTAssertEqual(engine.shift, .off)
        XCTAssertTrue(unlock.shiftChanged)
    }

    func testAutoShiftCancelledOnceStaysOffAtSamePosition() {
        let engine = KeyboardInputEngine()
        XCTAssertTrue(engine.setAutoCapitalize(true, at: "doc|"))
        XCTAssertEqual(engine.shift, .oneShot)

        let cancel = engine.handleKey("shift", at: 0.1)
        XCTAssertEqual(engine.shift, .off)
        XCTAssertTrue(cancel.shiftChanged)

        for _ in 0..<5 {
            XCTAssertFalse(engine.setAutoCapitalize(true, at: "doc|"))
            XCTAssertEqual(engine.shift, .off)
        }

        let suiteName = "ShiftReviewTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var settings = KeyboardSettings(local: defaults, shared: nil)
        settings.language = .english
        settings.setSoundEnabled(false)
        settings.hapticsEnabled = false
        settings.animatesCompletions = false

        let proxy = ShiftReviewProxy()
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 324))
        let controller = TypistKeyboardController(settings: settings, pinyin: { _, _, done in done(nil) })
        controller.attach(container: container, proxy: proxy)
        container.layoutIfNeeded()
        container.keyboardView.layoutIfNeeded()

        XCTAssertEqual(controller.engine.shift, .oneShot)
        controller.handleKey("shift")
        XCTAssertEqual(controller.engine.shift, .off)

        for _ in 0..<3 {
            controller.textDidChange()
            XCTAssertEqual(controller.engine.shift, .off)
        }

        let qKey = container.keyboardView.rows.flatMap { $0 }.first { $0.id == "q" }
        XCTAssertEqual(qKey?.label, "q")

        container.keyboardView.layoutIfNeeded()
        let shiftElement = (container.keyboardView.accessibilityElements ?? [])
            .compactMap { $0 as? UIAccessibilityElement }
            .first { $0.accessibilityIdentifier == "mechanical.key.shift" }
        XCTAssertNotNil(shiftElement)
        XCTAssertNil(shiftElement?.accessibilityValue)
        XCTAssertFalse(shiftElement?.accessibilityTraits.contains(.selected) ?? true)
    }

    func testDigitMarkRevisableRequiresASCIIDigitPredecessor() {
        XCTAssertTrue(ChinesePunctuation.isRevisable(",", after: "3"))
        XCTAssertFalse(ChinesePunctuation.isRevisable(",", after: "好"))
        XCTAssertFalse(ChinesePunctuation.isRevisable(",", after: ""))
        XCTAssertFalse(ChinesePunctuation.isRevisable(",", after: "３"))
        XCTAssertFalse(ChinesePunctuation.isRevisable(".", after: "3"))
        XCTAssertTrue(ChinesePunctuation.isRevisable(".", after: "共3"))
        XCTAssertTrue(ChinesePunctuation.isRevisable(":", after: "10"))
        XCTAssertFalse(ChinesePunctuation.isRevisable("。", after: "3"))
    }
}
