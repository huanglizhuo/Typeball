import UIKit
import XCTest

/// UIKit 不能构造触摸，用只回答位置和时间的替身驱动真实的键区。
private final class FakeTouch: UITouch {
    var point = CGPoint.zero
    var time: TimeInterval = 0
    override func location(in view: UIView?) -> CGPoint { point }
    override var timestamp: TimeInterval { time }
}

/// 落键顺序与按住 Shift（R1）。视图和状态机按控制器的方式接在一起。
final class KeyboardTouchTests: XCTestCase {
    private let view = MechanicalKeyboardView(frame: CGRect(x: 0, y: 0, width: 390, height: 220))
    private var engine = KeyboardInputEngine()
    private var events: [String] = []
    private var typed = ""
    private var clock: TimeInterval = 0

    override func setUp() {
        view.rows = engine.rows()
        view.layoutIfNeeded()
        view.onStrike = { [unowned self] in events.append("strike \($0)") }
        view.onLetterContact = { [unowned self] key, _ in events.append("contact \(key)") }
        view.onDeleteRepeat = { [unowned self] in events.append("repeat") }
        view.onCursorMode = { [unowned self] in events.append("cursor \($0)") }
        view.onShiftHold = { [unowned self] in _ = engine.holdShift($0, slidToLetter: $1) }
        view.onKey = { [unowned self] key in
            events.append("key \(key)")
            let event = engine.handleKey(key, at: clock)
            typed += event.insertedText ?? ""
            if event.pageChanged { view.rows = engine.rows() }
        }
    }

    private var keys: [String] { events.filter { $0.hasPrefix("key ") }.map { String($0.dropFirst(4)) } }

    private func center(_ id: String) -> CGPoint {
        let element = view.accessibilityElements?.compactMap { $0 as? UIAccessibilityElement }
            .first { $0.accessibilityIdentifier == "mechanical.key.\(id)" }
        let frame = element!.accessibilityFrameInContainerSpace
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    private func touch(_ id: String) -> FakeTouch {
        let touch = FakeTouch()
        touch.point = center(id)
        clock += 0.01
        touch.time = clock
        return touch
    }

    private func down(_ id: String) -> FakeTouch {
        let finger = touch(id)
        view.touchesBegan([finger], with: nil)
        return finger
    }

    private func up(_ finger: FakeTouch) { view.touchesEnded([finger], with: nil) }
    private func cancel(_ finger: FakeTouch) { view.touchesCancelled([finger], with: nil) }
    private func move(_ finger: FakeTouch, to id: String) {
        finger.point = center(id)
        view.touchesMoved([finger], with: nil)
    }
    private func wait(_ seconds: TimeInterval) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

    /// 候选网格盖住键区时，按着的手指作废，按住的 Shift 也松开。
    func testCancelledFingersNeverType() {
        let shift = down("shift"), a = down("a")
        view.cancelTouches()
        up(a); up(shift)
        XCTAssertEqual(keys, ["shift"])
        XCTAssertEqual(typed, "")
        let b = down("b"); up(b)
        XCTAssertEqual(typed.lowercased(), "b")
    }

    func testOverlapCommitsInPressOrderWhicheverFingerLiftsFirst() {
        let q = down("q"), p = down("p")
        up(q); up(p)
        let a = down("a"), l = down("l")
        up(l); up(a)
        XCTAssertEqual(typed, "qpal")
    }

    func testThreeFingerRollCommitsEachKeyOnce() {
        let a = down("a"), s = down("s"), d = down("d")
        XCTAssertEqual(keys, ["a", "s"])
        up(s); up(d); up(a)
        XCTAssertEqual(keys, ["a", "s", "d"])
        for key in ["a", "s", "d"] {
            let own = events.filter { $0.hasSuffix(" " + key) }
            XCTAssertEqual(own, ["strike \(key)", "contact \(key)", "key \(key)"])
        }
    }

    func testFingersArrivingTogetherGoByTime() {
        let q = touch("q"), p = touch("p")
        q.time = 2; p.time = 1
        view.touchesBegan([q, p], with: nil)
        up(q); up(p)
        XCTAssertEqual(typed, "pq")
    }

    func testAnEarlyCommittedKeyNoLongerSlidesAndSurvivesCancel() {
        let q = down("q"), p = down("p")
        move(q, to: "w")
        cancel(q); cancel(p)
        XCTAssertEqual(typed, "q")
    }

    func testHeldShiftCapitalisesEveryLetterThenReleases() {
        let shift = down("shift")
        XCTAssertEqual(engine.shift, .oneShot, "按下即生效")
        up(down("a")); up(down("b"))
        up(shift)
        up(down("c"))
        XCTAssertEqual(typed, "ABc")
        XCTAssertEqual(engine.shift, .off)
    }

    func testUnusedShiftKeepsItsStateAndDoubleTapHoldStaysLocked() {
        up(down("shift"))
        XCTAssertEqual(engine.shift, .oneShot)
        let shift = down("shift")
        XCTAssertEqual(engine.shift, .locked)
        up(down("a"))
        up(shift)
        XCTAssertEqual(engine.shift, .locked)
        XCTAssertEqual(typed, "A")
    }

    func testSlideFromShiftTypesOneCapital() {
        let finger = down("shift")
        move(finger, to: "g")
        up(finger)
        up(down("h"))
        XCTAssertEqual(typed, "Gh")
    }

    func testSlidingAwayAndBackDoesNotPressShiftTwice() {
        let finger = down("shift")
        move(finger, to: "z")
        move(finger, to: "shift")
        up(finger)
        XCTAssertEqual(keys, ["shift"])
        XCTAssertEqual(engine.shift, .oneShot)
    }

    func testHeldShiftThatDriftsWhileTypingStaysAModifier() {
        let shift = down("shift")
        let a = down("a")
        move(shift, to: "z")
        up(a); up(down("b")); up(shift)
        XCTAssertEqual(typed, "AB")
        XCTAssertEqual(engine.shift, .off)
    }

    func testCancelledAndDoubledShiftNeverSticks() {
        cancel(down("shift"))
        clock += 1
        let first = down("shift")
        clock += 1
        let second = down("shift")
        up(first); cancel(second)
        up(down("a")); up(down("b"))
        XCTAssertEqual(typed, "Ab")
    }

    func testHeldDeleteAndSpaceAreTypedBeforeTheNextLetter() {
        let delete = down("delete"), a = down("a")
        wait(0.6)
        up(delete); up(a)
        XCTAssertEqual(keys, ["delete", "a"])
        XCTAssertFalse(events.contains("repeat"))
        events.removeAll()
        let space = down("space"), b = down("b")
        wait(0.5)
        up(b); up(space)
        XCTAssertEqual(keys, ["space", "b"])
        XCTAssertFalse(events.contains("cursor true"))
    }

    func testRepeatingDeleteAndCursorModeAreNotCommittedAgain() {
        let delete = down("delete")
        wait(0.55)
        up(down("a")); up(delete)
        XCTAssertEqual(keys, ["a"])
        events.removeAll()
        let space = down("space")
        wait(0.5)
        up(down("b")); up(space)
        XCTAssertEqual(keys, ["b"])
    }

    func testTheNewFingerHitsThePageThatTheHeldKeyOpened() {
        let q = center("q")
        let page = down("numbers")
        let finger = touch("q")
        finger.point = q
        view.touchesBegan([finger], with: nil)
        up(page); up(finger)
        XCTAssertEqual(keys, ["numbers", "1"])
    }
}
