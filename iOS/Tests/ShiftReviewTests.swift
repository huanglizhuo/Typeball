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
            (0.5, .off),
            (1.0, .oneShot),
            (1.15, .locked),
            (1.6, .off),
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
        let controller = TypistKeyboardController(settings: settings, pinyin: { _, _, _, done in done(nil) })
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

    private final class ShiftTestTouch: UITouch {
        var point = CGPoint.zero
        var time: TimeInterval = 0
        override func location(in view: UIView?) -> CGPoint { point }
        override var timestamp: TimeInterval { time }
    }

    func testDoubleTapShiftLocksAtNaturalTouchCadence() {
        let suiteName = "ShiftReviewTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var settings = KeyboardSettings(local: defaults, shared: nil)
        settings.language = .english
        settings.setSoundEnabled(false)
        settings.hapticsEnabled = false
        settings.animatesCompletions = false

        let proxy = ShiftReviewProxy()
        proxy.text = "hello "
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 324))
        let controller = TypistKeyboardController(host: .inAppDemo, settings: settings, pinyin: { _, _, _, done in done(nil) })
        controller.attach(container: container, proxy: proxy)
        container.layoutIfNeeded()
        container.keyboardView.layoutIfNeeded()

        let view = container.keyboardView
        func center(_ id: String) -> CGPoint {
            let element = view.accessibilityElements?.compactMap { $0 as? UIAccessibilityElement }
                .first { $0.accessibilityIdentifier == "mechanical.key.\(id)" }
            let frame = element!.accessibilityFrameInContainerSpace
            return CGPoint(x: frame.midX, y: frame.midY)
        }
        func tap(_ id: String, hold: TimeInterval) {
            let t = ShiftTestTouch()
            t.point = center(id)
            t.time = ProcessInfo.processInfo.systemUptime
            view.touchesBegan([t], with: nil)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: hold))
            t.time = ProcessInfo.processInfo.systemUptime
            view.touchesEnded([t], with: nil)
        }

        // 按下 0.09s + 松开间隔 0.22s ≈ 0.31s 两次按下间隔：超过旧 0.3s 阈值，仍应判定为双击锁定。
        tap("shift", hold: 0.09)
        XCTAssertEqual(controller.engine.shift, .oneShot)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.22))
        tap("shift", hold: 0.09)
        XCTAssertEqual(controller.engine.shift, .locked)
        XCTAssertEqual(view.rows[2].first?.label, "⇪")

        tap("a", hold: 0.06)
        XCTAssertEqual(proxy.text, "hello A")
        XCTAssertEqual(controller.engine.shift, .locked)

        tap("shift", hold: 0.06)
        XCTAssertEqual(controller.engine.shift, .off)
        XCTAssertEqual(view.rows[2].first?.label, "⇧")

        // 超过 0.4s 的慢速第二击仍熄灭一次性 Shift。
        tap("shift", hold: 0.06)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.45))
        tap("shift", hold: 0.06)
        XCTAssertEqual(controller.engine.shift, .off)
    }

    private final class BallCursorProxy: TypistTextProxy {
        var text = ""
        var cursor = 0
        var contextBefore: String? { String(text.prefix(cursor)) }
        var contextAfter: String? { String(text.dropFirst(cursor)) }
        let documentID: UUID? = UUID()
        var autocapitalizationType: UITextAutocapitalizationType = .none
        var keyboardType: UIKeyboardType = .default

        func moveCursor(by steps: Int) { cursor = max(0, min(text.count, cursor + steps)) }
        func insertText(_ new: String) {
            let head = String(text.prefix(cursor)), tail = String(text.dropFirst(cursor))
            text = head + new + tail
            cursor += new.count
        }
        func deleteBackward() {
            guard cursor > 0 else { return }
            text.remove(at: text.index(text.startIndex, offsetBy: cursor - 1))
            cursor -= 1
        }
    }

    func testDragTypeballThroughControllerMovesCaretInText() {
        let suiteName = "ShiftReviewTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var settings = KeyboardSettings(local: defaults, shared: nil)
        settings.language = .english
        settings.setSoundEnabled(false)
        settings.hapticsEnabled = false
        settings.animatesCompletions = false

        let proxy = BallCursorProxy()
        proxy.text = "hello world"
        proxy.cursor = 11
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 324))
        let controller = TypistKeyboardController(host: .inAppDemo, settings: settings, pinyin: { _, _, _, done in done(nil) })
        controller.attach(container: container, proxy: proxy)
        container.layoutIfNeeded()
        container.keyboardView.layoutIfNeeded()

        let view = container.keyboardView
        let start = CGPoint(x: view.loupeBounds.midX, y: view.loupeBounds.midY)
        let finger = ShiftTestTouch()
        finger.point = start
        finger.time = ProcessInfo.processInfo.systemUptime
        view.touchesBegan([finger], with: nil)
        for i in 1...4 {
            finger.point = CGPoint(x: start.x - CGFloat(i) * 12, y: start.y)
            view.touchesMoved([finger], with: nil)
        }
        finger.point = CGPoint(x: start.x - 48, y: start.y)
        view.touchesEnded([finger], with: nil)
        XCTAssertEqual(proxy.cursor, 7, "左拖 48pt 应把光标从 11 左移 4 格到 7")

        let xKey = view.accessibilityElements?.compactMap { $0 as? UIAccessibilityElement }
            .first { $0.accessibilityIdentifier == "mechanical.key.x" }!
        let xFrame = xKey!.accessibilityFrameInContainerSpace
        let tapTouch = ShiftTestTouch()
        tapTouch.point = CGPoint(x: xFrame.midX, y: xFrame.midY)
        tapTouch.time = ProcessInfo.processInfo.systemUptime
        view.touchesBegan([tapTouch], with: nil)
        tapTouch.time = ProcessInfo.processInfo.systemUptime
        view.touchesEnded([tapTouch], with: nil)
        XCTAssertEqual(proxy.text, "hello wxorld")
        XCTAssertEqual(proxy.cursor, 8)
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
