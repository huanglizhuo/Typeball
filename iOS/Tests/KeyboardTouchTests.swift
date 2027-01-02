import UIKit
import XCTest

/// UIKit 不能构造触摸，用只回答位置和时间的替身驱动真实的键区。
private final class FakeTouch: UITouch {
    var point = CGPoint.zero
    var time: TimeInterval = 0
    override func location(in view: UIView?) -> CGPoint { point }
    override var timestamp: TimeInterval { time }

    func withPoint(_ value: CGPoint) -> FakeTouch { point = value; return self }
}

/// 落键顺序与按住 Shift（R1）。视图和状态机按控制器的方式接在一起。
final class KeyboardTouchTests: XCTestCase {
    private let view = MechanicalKeyboardView(frame: CGRect(x: 0, y: 0, width: 390, height: 220))
    private var engine = KeyboardInputEngine()
    private var events: [String] = []
    private var typed = ""
    private var clock: TimeInterval = 0
    private var language: InputLanguage = .english

    override func setUp() {
        refreshRows()
        view.layoutIfNeeded()
        view.onStrike = { [unowned self] in events.append("strike \($0)") }
        view.onLetterContact = { [unowned self] key, _ in events.append("contact \(key)") }
        view.onDeleteRepeat = { [unowned self] _ in events.append("repeat") }
        view.onCursorMode = { [unowned self] in events.append("cursor \($0)") }
        view.onShiftHold = { [unowned self] in
            _ = engine.holdShift($0, slidToLetter: $1)
            refreshRows()
        }
        view.onKey = { [unowned self] key in
            events.append("key \(key)")
            let event = engine.handleKey(key, at: clock)
            typed += event.insertedText ?? ""
            if event.pageChanged || event.shiftChanged { refreshRows() }
        }
    }

    private func refreshRows() {
        view.rows = engine.rows(language: language, composing: false)
        view.setShiftState(engine.shift)
    }

    private func setLanguage(_ language: InputLanguage) {
        self.language = language
        view.setLanguage(language)
        refreshRows()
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

    private func up(_ finger: FakeTouch) {
        finger.time = max(finger.time, clock)
        view.touchesEnded([finger], with: nil)
    }
    private func cancel(_ finger: FakeTouch) { view.touchesCancelled([finger], with: nil) }

    // MARK: 双击字球删除（R63）

    private func watchErase() {
        view.onEraseMode = { [unowned self] in events.append("erase \($0)") }
        view.onEraseStep = { [unowned self] in events.append("erase step \($0)") }
        view.onEraseHold = { [unowned self] in events.append("erase hold \($0) \($1)") }
        view.onCursorStep = { [unowned self] in events.append("cursor step \($0)") }
    }
    private func ball() -> FakeTouch {
        let finger = FakeTouch()
        finger.point = CGPoint(x: view.loupeBounds.midX, y: view.loupeBounds.midY)
        clock += 0.01
        finger.time = clock
        view.touchesBegan([finger], with: nil)
        return finger
    }
    private func drag(_ finger: FakeTouch, _ dx: CGFloat) {
        finger.point.x += dx
        finger.time = max(finger.time, clock)
        view.touchesMoved([finger], with: nil)
    }
    private func tapBall() { up(ball()) }
    private var erasing: [String] { events.filter { $0.hasPrefix("erase") || $0.hasPrefix("cursor") } }

    func testDoubleTapThenDragInTheSamePressErases() {
        watchErase()
        tapBall()
        events = []
        let finger = ball()
        drag(finger, -36)
        up(finger)
        XCTAssertEqual(erasing, ["erase true", "erase step -3", "erase false"])
        XCTAssertFalse(view.isErasing)
    }

    func testDoubleTapLiftThenDragErases() {
        watchErase()
        tapBall()
        tapBall()
        XCTAssertTrue(view.isErasing)
        wait(0.5)
        events = []
        let finger = ball()
        drag(finger, -24)
        drag(finger, 12)
        up(finger)
        XCTAssertEqual(erasing, ["erase step -2", "erase step 1", "erase false"])
    }

    func testOnlyAQuickStillAloneFirstTapArms() {
        watchErase()
        let slow = ball()
        clock += 0.3
        up(slow)
        tapBall()
        XCTAssertFalse(view.isErasing, "第一下按得久")

        clock += 1
        let moved = ball()
        drag(moved, -24)
        up(moved)
        tapBall()
        XCTAssertFalse(view.isErasing, "第一下拖动过")

        clock += 1
        tapBall()
        clock += 0.35
        tapBall()
        XCTAssertFalse(view.isErasing, "第二下太晚")

        clock += 1
        tapBall()
        up(down("a"))
        tapBall()
        XCTAssertFalse(view.isErasing, "中间按过键")

        clock += 1
        let held = down("a")
        tapBall()
        up(held)
        tapBall()
        XCTAssertFalse(view.isErasing, "还有别的手指")
        XCTAssertFalse(events.contains("erase true"))
    }

    func testEraseModeEndsAfterThreeIdleSecondsButNotUnderAFinger() {
        watchErase()
        XCTAssertEqual(view.eraseIdleDelay, 3)
        view.eraseIdleDelay = 0.05
        tapBall()
        let finger = ball()
        wait(0.4)
        XCTAssertTrue(view.isErasing, "按着不算超时")
        up(finger)
        XCTAssertTrue(view.isErasing)
        wait(0.1)
        XCTAssertFalse(view.isErasing)
        XCTAssertEqual(events.last, "erase false")
    }

    func testASingleTapACancelAndAPageChangeEndEraseMode() {
        watchErase()
        tapBall()
        tapBall()
        tapBall()
        XCTAssertFalse(view.isErasing, "再单点一下")

        clock += 1
        tapBall()
        cancel(ball())
        XCTAssertFalse(view.isErasing, "触摸被取消")

        tapBall()
        tapBall()
        view.cancelTouches()
        XCTAssertFalse(view.isErasing, "键区被盖住")

        tapBall()
        tapBall()
        up(down(FunctionKeyID.numbers))
        XCTAssertFalse(view.isErasing, "换页")
    }

    func testAKeyPressMidDragEndsEraseAndLeavesTheBallFingerDead() {
        watchErase()
        tapBall()
        let finger = ball()
        drag(finger, -12)
        events = []
        let key = down("a")
        XCTAssertEqual(events.first, "erase false", "先结束删除")
        drag(finger, -48)
        wait(0.4)
        up(finger)
        up(key)
        XCTAssertEqual(erasing, ["erase false"])
        XCTAssertTrue(events.contains("key a"))
    }

    func testHeldPastTheEndErasesAtTheBackspaceRate() {
        watchErase()
        tapBall()
        let finger = ball()
        drag(finger, -400)
        events = []
        wait(0.6)
        let holds = events.filter { $0.hasPrefix("erase hold") }
        // 0.26 s 后每 0.085 s 一次约 4–5 次；移光标的 0.05 s 会有 7 次以上。
        XCTAssertGreaterThanOrEqual(holds.count, 2)
        XCTAssertLessThanOrEqual(holds.count, 5)
        XCTAssertTrue(holds.allSatisfy { $0.hasPrefix("erase hold -1 ") }, "停在左端只往左删")
        XCTAssertFalse(events.contains { $0.hasPrefix("erase step") }, "端点外不走滑轨内的每步回调")
        // R68.1 停留时间从第一步算起：第一步为 0，之后单调递增。
        let held = holds.map { Double($0.split(separator: " ")[3])! }
        XCTAssertEqual(held, held.sorted())
        XCTAssertLessThan(held.first ?? 1, 0.05)
        up(finger)
    }

    func testOverdragCursorStepsGrowAfterOneAndTwoSeconds() {
        XCTAssertEqual(MechanicalKeyboardView.overdragCursorSteps(heldFor: 0), 1)
        XCTAssertEqual(MechanicalKeyboardView.overdragCursorSteps(heldFor: 0.999), 1)
        XCTAssertEqual(MechanicalKeyboardView.overdragCursorSteps(heldFor: 1), 2)
        XCTAssertEqual(MechanicalKeyboardView.overdragCursorSteps(heldFor: 1.999), 2)
        XCTAssertEqual(MechanicalKeyboardView.overdragCursorSteps(heldFor: 2), 4)
        XCTAssertEqual(MechanicalKeyboardView.overdragCursorSteps(heldFor: 5), 4)
    }

    func testHoldingPastTheEndSpeedsUpAfterASecondAndRestartsFromOne() {
        var steps: [Int] = []
        view.onCursorStep = { steps.append($0) }
        let lens = view.loupeBounds, track = view.railTrack
        let start = CGPoint(x: lens.midX, y: lens.midY)
        let finger = touch("shift").withPoint(start)
        view.touchesBegan([finger], with: nil)
        finger.withPoint(CGPoint(x: start.x + track + 40, y: start.y))
        view.touchesMoved([finger], with: nil)
        let out = steps.count // 这一下拖动本身在滑轨内走出的格。
        wait(0.6)
        XCTAssertGreaterThanOrEqual(steps.count - out, 3)
        XCTAssertEqual(Set(steps.dropFirst(out)), [1], "停留不满 1 s 每次 1 格")
        let slow = steps.count
        wait(0.8) // 距第一步超过 1 s，不到 2 s。
        XCTAssertTrue(steps.dropFirst(slow).contains(2), "满 1 s 每次 2 格")
        XCTAssertTrue(steps.dropFirst(slow).allSatisfy { $0 == 1 || $0 == 2 }, "不满 2 s 不出 4 格")

        // 回到滑轨内立即停（这一下拖动本身可能走出几格）。
        finger.withPoint(CGPoint(x: start.x + track - 24, y: start.y))
        view.touchesMoved([finger], with: nil)
        let back = steps.count
        wait(0.15)
        XCTAssertEqual(steps.count, back, "回到滑轨内立即停")

        // 再越出：之后的连步从 1 格重新开始。
        finger.withPoint(CGPoint(x: start.x + track + 40, y: start.y))
        view.touchesMoved([finger], with: nil)
        let again = steps.count
        wait(0.5)
        XCTAssertTrue(steps.dropFirst(again).allSatisfy { $0 == 1 }, "再越出从 1 格重新开始 \(steps.dropFirst(again))")
        XCTAssertGreaterThanOrEqual(steps.count - again, 2)
        up(finger)
    }

    private func move(_ finger: FakeTouch, to id: String) {
        finger.point = center(id)
        finger.time = max(finger.time, clock)
        view.touchesMoved([finger], with: nil)
    }
    private func wait(_ seconds: TimeInterval) {
        stall(seconds)
        clock += seconds
    }
    /// 主线程晚到：定时器走过了，之后送到的触摸时间戳仍在原处。
    private func stall(_ seconds: TimeInterval) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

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

    func testDraggingTypeballMovesCursorWithoutStrikingKeys() {
        var cursorSteps: [Int] = []
        view.onCursorStep = { cursorSteps.append($0) }
        let lens = view.loupeBounds
        let start = CGPoint(x: lens.midX, y: lens.midY)
        let finger = touch("shift").withPoint(start)
        view.touchesBegan([finger], with: nil)
        XCTAssertTrue(events.contains("cursor true"))

        let right = finger.withPoint(CGPoint(x: start.x + 36, y: start.y))
        view.touchesMoved([right], with: nil)
        XCTAssertEqual(view.loupeBounds.midX - lens.midX, 36, accuracy: 1.5, "拖动中球头应 1:1 跟手")
        view.followCaret(0.9, animated: true)
        XCTAssertEqual(view.loupeBounds.midX - lens.midX, 36, accuracy: 1.5, "拖动中不被控制器动画抢走球头")
        let back = right.withPoint(start)
        view.touchesMoved([back], with: nil)
        up(finger)

        XCTAssertTrue(events.contains("cursor false"))
        XCTAssertEqual(cursorSteps.filter { $0 > 0 }.reduce(0, +), 3, "右拖 36pt = +3 格")
        XCTAssertEqual(cursorSteps.reduce(0, +), 0, "往返拖动净位移为 0")
        XCTAssertTrue(keys.isEmpty, "拖球头不应打出按键 \(keys)")
        XCTAssertTrue(typed.isEmpty)
        XCTAssertFalse(events.contains(where: { $0.hasPrefix("strike ") }), "拖球头不应击打球 \(events)")
    }

    func testNonContinuousCursorDragIgnoresVerticalFingerMotion() {
        var cursorSteps: [Int] = []
        view.usesContinuousCursorDrag = false
        view.onCursorStep = { cursorSteps.append($0) }
        let lens = view.loupeBounds
        let start = CGPoint(x: lens.midX, y: lens.midY)
        let finger = touch("shift").withPoint(start)
        view.touchesBegan([finger], with: nil)
        finger.withPoint(CGPoint(x: start.x, y: start.y + 42))
        view.touchesMoved([finger], with: nil)
        finger.withPoint(CGPoint(x: start.x, y: start.y - 42))
        view.touchesMoved([finger], with: nil)
        up(finger)
        XCTAssertTrue(cursorSteps.isEmpty, "非连续模式（键盘扩展）竖向拖动不应触发光标跳转")

        // 长按空格同样只响应横向位移。
        let space = down("space")
        wait(0.4)
        let sp = space.point
        space.withPoint(CGPoint(x: sp.x, y: sp.y - 36))
        view.touchesMoved([space], with: nil)
        space.withPoint(CGPoint(x: sp.x, y: sp.y + 36))
        view.touchesMoved([space], with: nil)
        up(space)
        XCTAssertTrue(cursorSteps.isEmpty, "长按空格竖向拖动不应触发光标跳转")
    }

    func testContinuousCursorDragForwardsRaw2DDeltaWithoutDiscretizing() {
        var deltas: [CGVector] = []
        var discreteSteps: [Int] = []
        view.usesContinuousCursorDrag = true
        view.onCursorDrag = { deltas.append($0) }
        view.onCursorStep = { discreteSteps.append($0) }
        let lens = view.loupeBounds
        let start = CGPoint(x: lens.midX, y: lens.midY)
        let finger = touch("shift").withPoint(start)
        view.touchesBegan([finger], with: nil)
        finger.withPoint(CGPoint(x: start.x + 5, y: start.y - 7))
        view.touchesMoved([finger], with: nil)
        up(finger)
        XCTAssertEqual(deltas.count, 1)
        XCTAssertEqual(deltas[0].dx, 5, accuracy: 0.01)
        XCTAssertEqual(deltas[0].dy, -7, accuracy: 0.01)
        XCTAssertTrue(discreteSteps.isEmpty, "连续浮点光标模式下不发 12pt 离散步")
    }

    func testTypeballDragHardStopsAtWindowEndsAndReversesImmediately() {
        let pane = view.paneBounds
        let lens = view.loupeBounds
        let start = CGPoint(x: lens.midX, y: lens.midY)
        let track = view.railTrack
        let railEndMidX = lens.midX + track
        let finger = touch("shift").withPoint(start)
        view.touchesBegan([finger], with: nil)

        finger.withPoint(CGPoint(x: start.x + track + 160, y: start.y))
        view.touchesMoved([finger], with: nil)
        XCTAssertEqual(view.loupeBounds.midX, railEndMidX, accuracy: 1.5, "R48 到尽头硬停，不再阻尼越界")
        XCTAssertEqual(view.paneBounds.width, pane.width, accuracy: 1.5)
        view.followCaret(0.05, animated: true)
        XCTAssertEqual(view.loupeBounds.midX, railEndMidX, accuracy: 1.5, "拖动中不被控制器比例抢走")

        // 反向拉回滑轨内立即跟手
        finger.withPoint(CGPoint(x: start.x + track - 24, y: start.y))
        view.touchesMoved([finger], with: nil)
        XCTAssertEqual(view.loupeBounds.midX, railEndMidX - 24, accuracy: 1.5, "反向拉动立即跟手")

        finger.withPoint(CGPoint(x: start.x + track + 600, y: start.y))
        view.touchesMoved([finger], with: nil)
        up(finger)
        XCTAssertEqual(view.loupeBounds.midX, railEndMidX, accuracy: 2, "松手停在滑轨端点，不飞回 column 比例")
        XCTAssertTrue(keys.isEmpty)
    }

    func testTypeballDragCancelReturnsToControllerCaret() {
        let lens = view.loupeBounds
        let start = CGPoint(x: lens.midX, y: lens.midY)
        let finger = touch("shift").withPoint(start)
        view.touchesBegan([finger], with: nil)
        finger.withPoint(CGPoint(x: start.x + 60, y: start.y))
        view.touchesMoved([finger], with: nil)
        view.followCaret(0.0, animated: false)
        view.touchesCancelled([finger], with: nil)
        stall(0.5)
        XCTAssertEqual(view.loupeBounds.midX, lens.midX, accuracy: 2, "取消才回控制器光标位置")
    }

    func testTypeballDragInsideRailStaysWhereReleasedWhenControllerFractionDiffers() {
        let lens = view.loupeBounds
        let start = CGPoint(x: lens.midX, y: lens.midY)
        let finger = touch("shift").withPoint(start)
        view.touchesBegan([finger], with: nil)
        finger.withPoint(CGPoint(x: start.x + 48, y: start.y))
        view.touchesMoved([finger], with: nil)
        view.followCaret(0.85, animated: true)
        up(finger)
        XCTAssertEqual(view.loupeBounds.midX, lens.midX + 48, accuracy: 2, "滑轨内松手停在原地，不回弹到列号比例")
    }

    func testHoldingTypeballPastRailEndAutoRepeatsCursorUntilMovedBackOrReleased() {
        var cursorSteps: [Int] = []
        view.onCursorStep = { cursorSteps.append($0) }
        let lens = view.loupeBounds
        let track = view.railTrack
        let start = CGPoint(x: lens.midX, y: lens.midY)
        let finger = touch("shift").withPoint(start)
        view.touchesBegan([finger], with: nil)

        finger.withPoint(CGPoint(x: start.x + track + 40, y: start.y))
        view.touchesMoved([finger], with: nil)
        let beforeHold = cursorSteps.reduce(0, +)
        stall(0.7)
        XCTAssertGreaterThanOrEqual(cursorSteps.reduce(0, +) - beforeHold, 5, "停在右端外不动应连续右移光标")

        finger.withPoint(CGPoint(x: start.x + 24, y: start.y))
        view.touchesMoved([finger], with: nil)
        let afterReturn = cursorSteps.reduce(0, +)
        stall(0.4)
        XCTAssertEqual(cursorSteps.reduce(0, +), afterReturn, "拉回滑轨内立即停止自动步进")

        finger.withPoint(CGPoint(x: start.x - 80, y: start.y))
        view.touchesMoved([finger], with: nil)
        let beforeLeft = cursorSteps.reduce(0, +)
        stall(0.7)
        XCTAssertLessThanOrEqual(cursorSteps.reduce(0, +) - beforeLeft, -5, "停在左端外不动应连续左移光标")

        up(finger)
        let afterUp = cursorSteps.reduce(0, +)
        stall(0.4)
        XCTAssertEqual(cursorSteps.reduce(0, +), afterUp, "松手后定时器必须取消")
    }

    func testSlidingRowOneKeyUpIntoTypeballStillCancelsInsteadOfDraggingCursor() {
        var steps = 0
        view.onCursorStep = { steps += $0 }
        let q = down("q")
        q.point = CGPoint(x: view.loupeBounds.midX, y: view.loupeBounds.midY)
        view.touchesMoved([q], with: nil)
        up(q)
        XCTAssertEqual(keys, [], "首行键向上滑进球头区仍是取消")
        XCTAssertEqual(steps, 0)
        XCTAssertFalse(events.contains("cursor true"))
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

    private func centerOn(_ keyboard: MechanicalKeyboardView, _ id: String) -> CGPoint {
        let element = keyboard.accessibilityElements?.compactMap { $0 as? UIAccessibilityElement }
            .first { $0.accessibilityIdentifier == "mechanical.key.\(id)" }
        let frame = element!.accessibilityFrameInContainerSpace
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    func testContactCallbackFiresOnceBeforeStrokeAndNeverOnSlideOrProgrammatic() {
        var log: [String] = []
        view.onKeyContact = { log.append("keyContact \($0)") }
        view.onStrokeBegan = { log.append("began \($0)") }
        let f = touch("t")
        view.touchesBegan([f], with: nil)
        XCTAssertEqual(Array(log.prefix(2)), ["keyContact t", "began t"], "接触回调在行程开始之前")
        f.point = centerOn(view, "y")
        view.touchesMoved([f], with: nil)
        up(f)
        XCTAssertEqual(log.filter { $0.hasPrefix("keyContact") }, ["keyContact t"])

        log.removeAll()
        view.animateKey("g") {}
        XCTAssertFalse(log.contains { $0.hasPrefix("keyContact") }, "程序补打不回调接触")
    }

    func testContactSoundOnceBeforeStrikeAndProgrammaticSoundAtImpact() {
        let suite = "typeball.tests.sound.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        var settings = KeyboardSettings(suiteName: suite)
        settings.language = .english
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 286))
        let buffer = TextBuffer()
        let controller = TypistKeyboardController(host: .inAppDemo, settings: settings, pinyin: { $3(nil) })
        controller.attach(container: container, proxy: buffer)
        container.layoutIfNeeded()
        container.keyboardView.layoutIfNeeded()
        var log: [String] = [], mechanism: [String] = []
        controller.soundPlayer = { key, _ in
            if key.hasPrefix("mech-") { mechanism.append(key) } else { log.append("sound \(key)") }
        }
        container.keyboardView.onStrike = { key in log.append("strike \(key)") }
        let keyboard = container.keyboardView

        // 真实手指：接触即响，滑动/触底/抬起不重复响。
        let f = FakeTouch()
        f.point = centerOn(keyboard, "t")
        keyboard.touchesBegan([f], with: nil)
        XCTAssertEqual(log, ["sound t"], "接触立即发声，不等触底")
        f.point = centerOn(keyboard, "y")
        keyboard.touchesMoved([f], with: nil)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))
        keyboard.touchesEnded([f], with: nil)
        XCTAssertEqual(log.filter { $0.hasPrefix("sound") }, ["sound t"])
        XCTAssertTrue(log.contains("strike y"), "滑动改键仍在触底触发 onStrike")

        // 双指提前提交也不重复发声。
        log.removeAll()
        let a = FakeTouch(), s = FakeTouch()
        a.point = centerOn(keyboard, "a"); a.time = 1
        s.point = centerOn(keyboard, "s"); s.time = 2
        keyboard.touchesBegan([a], with: nil)
        keyboard.touchesBegan([s], with: nil)
        keyboard.touchesEnded([a, s], with: nil)
        XCTAssertEqual(log.filter { $0.hasPrefix("sound") }, ["sound a", "sound s"])

        // 程序补打：声音与 onStrike（墨迹）一起在触底时出现。
        log.removeAll()
        keyboard.animateKey("t") {}
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
        XCTAssertEqual(log, ["sound t", "strike t"], "程序补打在触底同时出声")

        // 关掉按键音后接触也不响。
        log.removeAll()
        mechanism.removeAll()
        controller.setSoundEnabled(false)
        let b = FakeTouch()
        b.point = centerOn(keyboard, "b")
        keyboard.touchesBegan([b], with: nil)
        keyboard.touchesEnded([b], with: nil)
        XCTAssertTrue(log.filter { $0.hasPrefix("sound") }.isEmpty && mechanism.isEmpty)
    }

    func testFunctionKeySpokenNamesAcrossPagesAndShiftStates() {
        let keyboard = MechanicalKeyboardView(frame: CGRect(x: 0, y: 0, width: 390, height: 286))
        keyboard.layoutIfNeeded()
        func lookup(_ id: String) -> (label: String?, value: Any?)? {
            for item in keyboard.accessibilityElements ?? [] {
                if let element = item as? UIAccessibilityElement, element.accessibilityIdentifier == "mechanical.key.\(id)" {
                    return (element.accessibilityLabel, element.accessibilityValue)
                }
                if let button = item as? UIButton, button.accessibilityIdentifier == "mechanical.key.\(id)" {
                    return (button.accessibilityLabel, button.accessibilityValue)
                }
            }
            return nil
        }
        for page in [KeyboardPage.letters, .numbers, .symbols] {
            keyboard.rows = KeyboardLayout.rows(page: page)
            keyboard.layoutIfNeeded()
            XCTAssertEqual(lookup("delete")?.label, "删除")
            XCTAssertEqual(lookup("space")?.label, "空格")
            XCTAssertEqual(lookup("return")?.label, "换行")
            XCTAssertEqual(lookup("nextKeyboard")?.label, "切换键盘")
            switch page {
            case .letters:
                XCTAssertEqual(lookup("numbers")?.label, "数字")
                XCTAssertNil(lookup("letters"))
            case .numbers:
                XCTAssertEqual(lookup("letters")?.label, "字母")
                XCTAssertEqual(lookup("symbols")?.label, "符号")
            case .symbols:
                XCTAssertEqual(lookup("letters")?.label, "字母")
                XCTAssertEqual(lookup("numbers")?.label, "数字")
            }
            // 标识符与键 id 不变，字母与标点名称不变。
            let sample = page == .letters ? ("q", "q") : (page == .numbers ? ("1", "1") : ("[", "["))
            XCTAssertEqual(lookup(sample.0)?.label, sample.1)
        }
        for (state, value) in [(ShiftState.off, nil as Any?), (.oneShot, "已开启" as Any?), (.locked, "已锁定" as Any?)] {
            keyboard.rows = KeyboardLayout.rows(page: .letters, shift: state)
            keyboard.setShiftState(state)
            XCTAssertEqual(lookup("shift")?.label, "大写")
            XCTAssertEqual(lookup("shift")?.value as? String, value as? String)
            let letterSample = state == .off ? "q" : "Q"
            XCTAssertEqual(lookup("q")?.label, letterSample)
            let shiftSelected = (keyboard.accessibilityElements ?? [])
                .compactMap { $0 as? UIAccessibilityElement }
                .first { $0.accessibilityIdentifier == "mechanical.key.shift" }?
                .accessibilityTraits.contains(.selected) ?? false
            XCTAssertEqual(shiftSelected, state != .off)
        }
        keyboard.setReturnLegend("发送")
        XCTAssertEqual(lookup("return")?.label, "发送", "R12/R11 回车名称与键面一致")
        keyboard.setSideKey(.language)
        keyboard.setLanguage(.chinese)
        XCTAssertEqual(lookup("language")?.label, "切换中英文")
        keyboard.setLanguage(.english)
        XCTAssertEqual(lookup("language")?.label, "切换中英文")
    }

    func testDeleteRepeatTimerPassesGrowingHeldDurationAndStopsOnRelease() {
        var held: [TimeInterval] = []
        view.onDeleteRepeat = { held.append($0) }
        let finger = down("delete")
        wait(0.75)
        up(finger)
        let countAtRelease = held.count
        XCTAssertGreaterThanOrEqual(countAtRelease, 2)
        XCTAssertGreaterThanOrEqual(held.first ?? 0, 0.4)
        XCTAssertEqual(held, held.sorted(), "按住时长单调递增")
        wait(0.2)
        XCTAssertEqual(held.count, countAtRelease, "松手立即停止连删")
    }

    func testHapticsOnContactOnlyAndPerRepeatDeletion() {
        let suite = "typeball.tests.haptics.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        var settings = KeyboardSettings(suiteName: suite)
        settings.language = .english
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 286))
        let buffer = TextBuffer()
        let controller = TypistKeyboardController(host: .inAppDemo, settings: settings, pinyin: { $3(nil) })
        var count = 0
        controller.hapticFeedback = { count += 1 }
        controller.attach(container: container, proxy: buffer)
        container.layoutIfNeeded()
        container.keyboardView.layoutIfNeeded()
        let keyboard = container.keyboardView

        let f = FakeTouch()
        f.point = centerOn(keyboard, "a")
        keyboard.touchesBegan([f], with: nil)
        XCTAssertEqual(count, 1, "接触震一次")
        f.point = centerOn(keyboard, "s")
        keyboard.touchesMoved([f], with: nil)
        keyboard.touchesEnded([f], with: nil)
        XCTAssertEqual(count, 1, "滑动、触底、抬手不再震")

        // 程序补打不震。
        keyboard.animateKey("b") {}
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))
        XCTAssertEqual(count, 1, "程序补打不震")

        // 地球键 UIButton 的 touchDown 也震一次。
        XCTAssertTrue(keyboard.inputModeButton.actions(forTarget: keyboard, forControlEvent: .touchDown)?
            .contains("contactInputMode") == true)
        keyboard.perform(NSSelectorFromString("contactInputMode"))
        XCTAssertEqual(count, 2, "地球键触点震一次")

        // 长按退格每删一次震一次；删空后不再震。
        buffer.text = "ab"
        count = 0
        controller.handleDeleteRepeat()
        controller.handleDeleteRepeat()
        controller.handleDeleteRepeat()
        XCTAssertEqual(count, 2)
        XCTAssertEqual(buffer.text, "")

        // 开关关闭后不震，重开恢复。
        container.actions.onHaptics?(false)
        controller.handleKey("a")
        count = 0
        let c = FakeTouch()
        c.point = centerOn(keyboard, "c")
        keyboard.touchesBegan([c], with: nil)
        keyboard.touchesEnded([c], with: nil)
        XCTAssertEqual(count, 0)
        container.actions.onHaptics?(true)
        let g = FakeTouch()
        g.point = centerOn(keyboard, "d")
        keyboard.touchesBegan([g], with: nil)
        keyboard.touchesEnded([g], with: nil)
        XCTAssertEqual(count, 1)
    }

    // MARK: - 按键预览（R20）

    private var previews: [String] { view.keyPreviews.filter { !$0.isHidden }.map { $0.label.text ?? "" }.sorted() }

    func testPreviewAppearsOnContactAboveTheKeyAndHidesOnLiftAndCancel() {
        let q = down("q")
        XCTAssertEqual(previews, [keyLabel("q")])
        let plate = view.keyPreviews.first { !$0.isHidden }!
        let expected = SelectricLayout.keyPreviewFrame(
            key: keyFrame("q"), containerWidth: view.bounds.width, barBottom: 0, pane: view.paneBounds)
        XCTAssertEqual(plate.frame.minX, expected.minX, accuracy: 0.001)
        XCTAssertEqual(plate.frame.minY, expected.minY, accuracy: 0.001)
        XCTAssertEqual(plate.frame.width, expected.width, accuracy: 0.001)
        XCTAssertEqual(plate.frame.height, expected.height, accuracy: 0.001)
        XCTAssertFalse(plate.isUserInteractionEnabled)
        XCTAssertTrue(plate.accessibilityElementsHidden)
        up(q)
        XCTAssertEqual(previews, [])
        let w = down("w"); cancel(w)
        XCTAssertEqual(previews, [])
        _ = down("e"); view.cancelTouches()
        XCTAssertEqual(previews, [])
        XCTAssertEqual(view.keyPreviews.count, 2, "视图复用")
    }

    func testPreviewShowsTheFaceCapitalOrNotAndChineseMarks() {
        up(down("shift"))
        let a = down("a")
        XCTAssertEqual(previews, ["A"])
        up(a)
        let b = down("b")
        XCTAssertEqual(previews, [keyLabel("b")])
        up(b)
        setLanguage(.chinese)
        up(down("numbers")); up(down("symbols"))
        let caret = down("^")
        XCTAssertEqual(previews, ["^"])
        up(caret)
    }

    func testPreviewFollowsSlidingAndHidesOnFunctionKeysAndTheBay() {
        let finger = down("a")
        move(finger, to: "s")
        XCTAssertEqual(previews, [keyLabel("s")])
        XCTAssertEqual(view.keyPreviews.first { !$0.isHidden }!.frame,
                       SelectricLayout.keyPreviewFrame(key: keyFrame("s"), containerWidth: view.bounds.width,
                                                       barBottom: 0, pane: view.paneBounds))
        move(finger, to: "space")
        XCTAssertEqual(previews, [])
        move(finger, to: "g")
        XCTAssertEqual(previews, [keyLabel("g")])
        finger.point = CGPoint(x: keyFrame("g").midX, y: -20)
        view.touchesMoved([finger], with: nil)
        XCTAssertEqual(previews, [])
        up(finger)
    }

    func testFunctionKeysHaveNoPreviewAndTwoFingersHaveTwo() {
        for id in ["shift", "delete", "numbers", "space", "return"] {
            let finger = down(id)
            XCTAssertEqual(previews, [], id)
            // 换页键抬起才换页。
            if id == "numbers" { up(finger); up(down("letters")) } else { cancel(finger) }
        }
        let q = down("q"), p = down("p")
        XCTAssertEqual(previews.count, 2)
        up(q)
        XCTAssertEqual(previews.count, 1)
        up(p)
        XCTAssertEqual(previews, [])
    }

    func testPreviewHidesWhenThePageChangesOrTheViewLeaves() {
        let a = down("a")
        view.rows = KeyboardLayout.rows(page: .numbers)
        XCTAssertEqual(previews, [])
        cancel(a)
        _ = down("1")
        view.willMove(toWindow: nil)
        XCTAssertEqual(previews, [])
    }

    func testNoPreviewForAutomaticStrikesOrScreenReader() {
        view.animateKey("g") {}
        view.animateCompletionCharacter("h")
        XCTAssertEqual(previews, [])
        view.assistiveTouchRunning = { true }
        let finger = down("a")
        XCTAssertEqual(previews, [])
        up(finger)
    }

    func testFirstRowPreviewClearsThePaneAtBothKeyboardHeights() {
        for height in [CGFloat(286), CGFloat(164)] {
            let keyboard = MechanicalKeyboardView(frame: CGRect(x: 0, y: 0, width: 390, height: height))
            keyboard.rows = KeyboardLayout.rows(page: .letters)
            keyboard.layoutIfNeeded()
            keyboard.followCaret(0.5, animated: false)
            let finger = FakeTouch()
            finger.point = centerOn(keyboard, "y")
            keyboard.touchesBegan([finger], with: nil)
            let shown = keyboard.keyPreviews.filter { !$0.isHidden }
            XCTAssertEqual(shown.count, 1, "height \(height)")
            let plate = shown[0].frame, pane = keyboard.paneBounds
            XCTAssertFalse(plate.intersects(pane), "preview \(plate) over pane \(pane) at \(height)")
            XCTAssertTrue(plate.minX >= 0 && plate.maxX <= keyboard.bounds.width)
            keyboard.touchesEnded([finger], with: nil)
        }
    }

    /// R57：浮窗按下时定位，字车走动时不动。
    func testKeyPlateStaysPutWhileTheCarriageMoves() {
        let finger = down("y")
        let plate = view.keyPreviews.first { !$0.isHidden }!
        let frame = plate.frame
        view.followCaret(0.9, animated: true)
        for _ in 0..<20 {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
            XCTAssertEqual(plate.frame, frame)
        }
        up(finger)
    }

    func testControllerHidesPreviewWhenOffInPasswordFieldsAndWhenDismissed() {
        let suite = "typeball.tests.preview.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        var settings = KeyboardSettings(suiteName: suite)
        settings.language = .english
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 286))
        let field = UITextView()
        let controller = TypistKeyboardController(host: .inAppDemo, settings: settings, pinyin: { $3(nil) })
        controller.attach(container: container, proxy: TextViewProxy(textView: field))
        container.layoutIfNeeded()
        let keyboard = container.keyboardView
        func press() -> (finger: FakeTouch, shown: Int) {
            let finger = FakeTouch()
            finger.point = centerOn(keyboard, "a")
            keyboard.touchesBegan([finger], with: nil)
            return (finger, keyboard.keyPreviews.filter { !$0.isHidden }.count)
        }
        var result = press()
        XCTAssertEqual(result.shown, 1)
        controller.keyboardWillDisappear()
        XCTAssertTrue(keyboard.keyPreviews.allSatisfy(\.isHidden), "键盘收起")
        keyboard.touchesCancelled([result.finger], with: nil)

        result = press()
        container.setSettingsPanel(visible: true)
        XCTAssertTrue(keyboard.keyPreviews.allSatisfy(\.isHidden), "设置面板")
        keyboard.touchesCancelled([result.finger], with: nil)
        container.setSettingsPanel(visible: false)

        field.isSecureTextEntry = true
        result = press()
        XCTAssertEqual(result.shown, 0, "密码框")
        keyboard.touchesCancelled([result.finger], with: nil)
        field.isSecureTextEntry = false

        container.actions.onKeyPreview?(false)
        result = press()
        XCTAssertEqual(result.shown, 0, "设置里关闭")
        keyboard.touchesCancelled([result.finger], with: nil)
        container.actions.onKeyPreview?(true)
        result = press()
        XCTAssertEqual(result.shown, 1)
        keyboard.touchesEnded([result.finger], with: nil)
    }

    // MARK: - 长按中/英（R24）

    /// 中/英 键在视图上，`switches` 记长按触发次数。
    private func languageKeyboard(switches: @escaping () -> Void = {}) {
        view.setSideKey(.language)
        view.layoutIfNeeded()
        view.onLanguageLongPress = { [unowned self] in events.append("switch"); switches() }
    }
    private var switched: Int { events.filter { $0 == "switch" }.count }

    func testShortPressOfTheLanguageKeyCommitsOnLift() {
        languageKeyboard()
        let finger = down("language")
        XCTAssertEqual(keys, [])
        up(finger)
        wait(0.6)
        XCTAssertEqual(keys, ["language"])
        XCTAssertEqual(switched, 0)
    }

    func testLongPressSwitchesOnceAndLiftingDoesNotToggle() {
        languageKeyboard()
        let finger = down("language")
        wait(0.4)
        XCTAssertEqual(switched, 0)
        wait(0.8)
        XCTAssertEqual(switched, 1)
        move(finger, to: "a")
        let other = down("s")
        up(finger); up(other)
        XCTAssertEqual(switched, 1)
        XCTAssertEqual(keys, ["s"])
    }

    func testLongPressDroppedBySlidingAwayCancelAndSecondFinger() {
        languageKeyboard()
        let slide = down("language")
        move(slide, to: "a")
        wait(0.6)
        cancel(slide)
        cancel(down("language"))
        let first = down("language"), second = down("a")
        wait(0.6)
        up(first); up(second)
        XCTAssertEqual(switched, 0)
        XCTAssertEqual(keys, ["language", "a"], "第二指落下时照旧提前提交")
    }

    func testSlidingOntoTheLanguageKeyStartsTheTimeThere() {
        languageKeyboard()
        let finger = down("a")
        wait(0.3)
        move(finger, to: "language")
        wait(0.3)
        XCTAssertEqual(switched, 0)
        wait(0.4)
        XCTAssertEqual(switched, 1)
        up(finger)
        XCTAssertEqual(keys, [])
    }

    func testWithoutTheActionHoldingAndLiftingTogglesAsBefore() {
        view.setSideKey(.language)
        view.layoutIfNeeded()
        let finger = down("language")
        wait(0.6)
        up(finger)
        XCTAssertEqual(keys, ["language"])
        XCTAssertNil(languageElement(view)?.accessibilityCustomActions)
    }

    private func languageElement(_ keyboard: MechanicalKeyboardView) -> UIAccessibilityElement? {
        keyboard.accessibilityElements?.compactMap { $0 as? UIAccessibilityElement }
            .first { $0.accessibilityIdentifier == "mechanical.key.language" }
    }

    func testControllerOffersTheActionOnlyWithTheHostAndVibratesByTheSetting() {
        let suite = "typeball.tests.switch.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        for haptics in [true, false] {
            var settings = KeyboardSettings(suiteName: suite)
            settings.language = .english
            settings.hapticsEnabled = haptics
            let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 286))
            container.showsLanguageKey = true
            let controller = TypistKeyboardController(host: .keyboardExtension, settings: settings, pinyin: { $3(nil) })
            var ticks = 0, switches = 0
            controller.hapticFeedback = { ticks += 1 }
            controller.switchKeyboard = { switches += 1 }
            controller.attach(container: container, proxy: TextViewProxy(textView: UITextView()))
            container.layoutIfNeeded()
            let action = languageElement(container.keyboardView)?.accessibilityCustomActions?.first
            XCTAssertEqual(action?.name, "切换键盘")
            XCTAssertEqual(action?.actionHandler?(action!), true)
            XCTAssertEqual(switches, 1)
            XCTAssertEqual(ticks, haptics ? 1 : 0)
        }
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 286))
        container.showsLanguageKey = true
        let controller = TypistKeyboardController(host: .inAppDemo, settings: KeyboardSettings(suiteName: suite), pinyin: { $3(nil) })
        controller.attach(container: container, proxy: TextViewProxy(textView: UITextView()))
        container.layoutIfNeeded()
        XCTAssertNotNil(languageElement(container.keyboardView))
        XCTAssertNil(languageElement(container.keyboardView)?.accessibilityCustomActions)
    }

    private func keyLabel(_ id: String) -> String {
        view.accessibilityElements?.compactMap { $0 as? UIAccessibilityElement }
            .first { $0.accessibilityIdentifier == "mechanical.key.\(id)" }?.accessibilityLabel ?? ""
    }

    private func keyFrame(_ id: String) -> CGRect {
        let element = view.accessibilityElements?.compactMap { $0 as? UIAccessibilityElement }
            .first { $0.accessibilityIdentifier == "mechanical.key.\(id)" }
        return element!.accessibilityFrameInContainerSpace
    }

    func testSevenPointsPastBoundaryHoldsAndNinePointsRetargetsInBothAxes() {
        // 横向：右边界中点两侧。
        let a = keyFrame("a"), s = keyFrame("s")
        let midX = (a.maxX + s.minX) / 2
        let f1 = down("a")
        f1.point = CGPoint(x: midX + 7, y: a.midY)
        view.touchesMoved([f1], with: nil)
        up(f1)
        XCTAssertEqual(typed, "a", "横向 7 pt 仍上原键")

        let f2 = down("a")
        f2.point = CGPoint(x: midX + 9, y: a.midY)
        view.touchesMoved([f2], with: nil)
        up(f2)
        XCTAssertEqual(typed, "as", "横向 9 pt 滑到邻键")

        // 纵向：q 与下一行之间的命中带边界。
        let boundY = (keyFrame("q").maxY + a.minY) / 2
        let f3 = down("q")
        f3.point = CGPoint(x: keyFrame("q").midX, y: boundY - 7)
        view.touchesMoved([f3], with: nil)
        up(f3)
        XCTAssertEqual(typed, "asq", "纵向 7 pt 仍上原键")

        let f4 = down("q")
        f4.point = CGPoint(x: keyFrame("q").midX, y: boundY + 9)
        view.touchesMoved([f4], with: nil)
        up(f4)
        XCTAssertEqual(typed.count, 4)
        XCTAssertFalse(typed.hasSuffix("q"), "纵向 9 pt 改键后上屏的是新键而非 q")
    }

    func testEdgeTapsTypeAndSlideOffLeftRightDownKeepsWhileUpCancels() {
        let bed = SelectricLayout.Keybed.forDisplay(size: view.bounds.size)
        // 首行正上方（球头区下沿与旧行带之间）与底行最下沿。
        let above = CGPoint(x: bed.keys[0].midX, y: bed.bay.maxY + 2)
        let bottom = CGPoint(x: bed.keys[30].midX, y: view.bounds.height - 1)
        XCTAssertEqual(bed.hit(above), 0)
        XCTAssertEqual(bed.hit(bottom), 30)
        for point in [above, bottom] {
            let finger = FakeTouch()
            finger.point = point
            view.touchesBegan([finger], with: nil)
            up(finger)
        }
        XCTAssertEqual(typed, "q ")

        for (id, point) in [
            ("h", CGPoint(x: -30, y: keyFrame("h").midY)),
            ("g", CGPoint(x: view.bounds.width + 30, y: keyFrame("g").midY)),
            ("f", CGPoint(x: keyFrame("f").midX, y: view.bounds.height + 30)),
        ] as [(String, CGPoint)] {
            let f = down(id)
            f.point = point
            view.touchesMoved([f], with: nil)
            up(f)
        }
        XCTAssertEqual(typed, "q hgf")

        for y in [bed.bay.maxY - 5, -20] as [CGFloat] {
            let f = down("j")
            f.point = CGPoint(x: keyFrame("j").midX, y: y)
            view.touchesMoved([f], with: nil)
            up(f)
        }
        XCTAssertEqual(typed, "q hgf", "向上滑进球头区或候选栏取消")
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

/// R28 长按字母输入符号、R29 ⌫ 左滑按词删除。
extension KeyboardTouchTests {
    private func holding() { view.holdForSymbols = true }

    func testChineseKeycapsPreviewHintsAndAccessibilitySharePrintedMarks() {
        setLanguage(.chinese)
        view.rows = KeyboardLayout.rows(page: .numbers, language: .chinese)
        XCTAssertEqual(keyLabel(","), ",")
        XCTAssertEqual(keyLabel("."), ".")
        XCTAssertEqual(keyLabel("？"), "？")
        XCTAssertEqual(keyLabel("！"), "！")
        XCTAssertEqual(keyLabel("（"), "（")
        XCTAssertEqual(keyLabel("）"), "）")
        XCTAssertEqual(keyLabel("“"), "“")
        XCTAssertEqual(element("？").accessibilityLabel, "？")
        view.rows = KeyboardLayout.rows(page: .symbols, language: .chinese)
        XCTAssertEqual(keyLabel("\\"), "\\")
        XCTAssertEqual(keyLabel("<"), "<")
        XCTAssertEqual(keyLabel(">"), ">")
        XCTAssertEqual(faceLabel("^"), "^")
        XCTAssertEqual(faceLabel("［"), "［")

        holding()
        view.rows = KeyboardLayout.rows(page: .symbols, language: .chinese)
        XCTAssertEqual(hint("<"), "《")
        XCTAssertEqual(hint(">"), "》")
        XCTAssertEqual(element("<").accessibilityCustomActions?.first?.name, "输入 《")

        view.rows = KeyboardLayout.rows(page: .numbers, language: .chinese)
        XCTAssertEqual(hint("_"), "—")
        XCTAssertEqual(element("_").accessibilityCustomActions?.first?.name, "输入 —")

        view.rows = KeyboardLayout.rows(page: .letters, language: .chinese)
        XCTAssertEqual(hint("d"), "$")
        XCTAssertEqual(hint("k"), "（")
        XCTAssertEqual(hint("l"), "）")
        XCTAssertEqual(hint("m"), "？")
        XCTAssertEqual(hint("。"), "…")
        XCTAssertEqual(element("m").accessibilityCustomActions?.first?.name, "输入 ？")
        let finger = down("k")
        wait(0.6)
        XCTAssertEqual(previews, ["（"])
        up(finger)
        XCTAssertEqual(keys.last, "（")

        setLanguage(.english)
        view.rows = KeyboardLayout.rows(page: .numbers, language: .english)
        XCTAssertEqual(keyLabel(","), ",")
        XCTAssertEqual(keyLabel("'"), "'")
        XCTAssertEqual(keyLabel("\""), "\"")
        XCTAssertNil(hint("_"))
        view.rows = KeyboardLayout.rows(page: .letters, language: .english)
        XCTAssertEqual(hint("m"), "?")
        XCTAssertEqual(hint("k"), "(")
    }

    func testChineseFullwidthMarksStayCenteredInPortraitAndLandscape() {
        let pages: [(KeyboardPage, [String])] = [
            (.numbers, ["（", "）", "、", "“", "”", "：", "；", "！", "？"]),
            (.symbols, ["［", "］"]),
            (.letters, ["，", "。"]),
        ]
        for size in [CGSize(width: 390, height: 844), CGSize(width: 844, height: 390),
                     CGSize(width: 667, height: 375)] {
            for (page, marks) in pages {
                let kb = MechanicalKeyboardView(frame: CGRect(origin: .zero, size: size))
                kb.setLanguage(.chinese)
                kb.rows = KeyboardLayout.rows(page: page, language: .chinese)
                kb.layoutIfNeeded()
                for subview in kb.subviews { subview.layoutIfNeeded() }
                let format = UIGraphicsImageRendererFormat()
                format.scale = 3
                format.preferredRange = .standard
                let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
                    kb.layer.render(in: ctx.cgContext)
                }
                var maxOffset: CGFloat = 0
                for mark in marks {
                    let frame = kb.accessibilityElements!
                        .compactMap { $0 as? UIAccessibilityElement }
                        .first { $0.accessibilityIdentifier == "mechanical.key.\(mark)" }!
                        .accessibilityFrameInContainerSpace
                    guard let cg = image.cgImage, let data = cg.dataProvider?.data,
                          let bytes = CFDataGetBytePtr(data) else { continue }
                    let width = cg.width, height = cg.height, bpp = cg.bitsPerPixel / 8
                    let scale = 3.0
                    let x0 = Int((frame.minX + 5) * scale), x1 = Int((frame.maxX - 5) * scale)
                    let y0 = Int((frame.minY + 5) * scale), y1 = Int((frame.maxY - 8) * scale)
                    var minX = width, maxX = 0
                    for y in y0..<min(y1, height) {
                        for x in x0..<min(x1, width) where x >= 0 && y >= 0 {
                            let i = y * cg.bytesPerRow + x * bpp
                            let r = Int(bytes[i]), g = Int(bytes[i + 1]), b = Int(bytes[i + 2])
                            if r + g + b < 420 {
                                minX = min(minX, x); maxX = max(maxX, x)
                            }
                        }
                    }
                    XCTAssertLessThan(minX, maxX, "字墨应渲染出来：\(mark)")
                    let offset = CGFloat(minX + maxX) / 2 / scale - frame.midX
                    maxOffset = max(maxOffset, abs(offset))
                }
                print("CENTERING size=\(Int(size.width))x\(Int(size.height)) page=\(page) maxAbsDxPt=\(maxOffset)")
                XCTAssertLessThan(maxOffset, 1.2, "横竖屏全角标字墨都应居中")
            }
        }
    }

    private func faceLabel(_ id: String) -> String? {
        view.layoutIfNeeded()
        let center = center(id)
        let cap = allViews(view).first { $0 is SelectricKeycapView && $0.convert($0.bounds, to: view).contains(center) }!
        return cap.subviews.compactMap { $0 as? UILabel }.first { $0.accessibilityIdentifier != "key.hint" }?.text
    }
    /// ⌫ 左沿容差线再往左 `past` 点。
    private func slide(_ finger: FakeTouch, past: CGFloat) {
        finger.point = CGPoint(x: keyFrame("delete").minX - 8 - past, y: keyFrame("delete").midY)
        view.touchesMoved([finger], with: nil)
    }
    private func recordWords() {
        view.onWordDelete = { [unowned self] in events.append("words \($0)") }
        view.onWordDeleteEnd = { [unowned self] in events.append("end \($0)") }
    }
    private var wordEvents: [String] { events.filter { $0.hasPrefix("words") || $0.hasPrefix("end") || $0 == "repeat" } }

    func testHoldSymbolsPerLanguage() {
        let english: [String: String] = [
            "q": "1", "w": "2", "e": "3", "r": "4", "t": "5",
            "y": "6", "u": "7", "i": "8", "o": "9", "p": "0",
            "a": "@", "s": "#", "d": "$", "f": "_", "g": "&",
            "h": "-", "j": "+", "k": "(", "l": ")",
            "z": "*", "x": "\"", "c": "'", "v": ":", "b": ";",
            "n": "!", "m": "?",
        ]
        var chinese: [String: String] = [
            "q": "1", "w": "2", "e": "3", "r": "4", "t": "5",
            "y": "6", "u": "7", "i": "8", "o": "9", "p": "0",
            "a": "@", "s": "#", "d": "$", "f": "_", "g": "&",
            "h": "-", "j": "+", "k": "（", "l": "）",
            "z": "、", "x": "“", "c": "”", "v": "：", "b": "；",
            "n": "！", "m": "？",
        ]
        chinese.merge(["。": "…", "_": "—", "<": "《", ">": "》", "［": "【", "］": "】"]) { _, new in new }
        // R69.4：长按 1–9 打出该数字。
        for digit in "123456789" { chinese[NineKey.id(digit)] = String(digit) }
        XCTAssertEqual(KeyboardLayout.holdSymbols(language: .english), english)
        XCTAssertEqual(KeyboardLayout.holdSymbols(language: .english).count, 26)
        XCTAssertEqual(KeyboardLayout.holdSymbols(language: .chinese), chinese)
        XCTAssertEqual(KeyboardLayout.holdSymbols(language: .chinese).count, 41)
    }

    func testHoldEntersTheSymbolOnLiftInPlaceOfTheLetter() {
        holding()
        var ticks = 0
        view.onSymbolHold = { ticks += 1 }
        let q = down("q")
        wait(0.6)
        XCTAssertEqual(previews, ["1"])
        XCTAssertEqual(keys, [], "抬起才上屏")
        XCTAssertEqual(ticks, 1)
        view.touchesMoved([q.withPoint(CGPoint(x: keyFrame("q").maxX + 6, y: keyFrame("q").midY))], with: nil)
        up(q)
        XCTAssertEqual(keys, ["1"])
        XCTAssertFalse(events.contains("contact q"))
        up(down("q"))
        XCTAssertEqual(keys, ["1", "q"], "短按照旧")
    }

    func testSecondThumbBeforeOrAfterTheHoldTime() {
        holding()
        let a = down("a")
        let b = down("b")
        wait(0.6)
        up(a); up(b)
        XCTAssertEqual(keys, ["a", ";"], "第一指在时间前被带上屏是字母；第二指一直按着才变符号")
        events = []
        let c = down("c")
        wait(0.6)
        let d = down("d")
        XCTAssertEqual(keys, ["'"], "时间到了之后第二指落下，上屏符号")
        up(c); up(d)
        XCTAssertEqual(keys, ["'", "d"])
    }

    func testALiftOrSecondFingerBeforeTheHoldTimeStaysALetterHoweverLateItIsHandled() {
        holding()
        let q = down("q")
        stall(0.6)
        up(q)
        XCTAssertEqual(keys, ["q"], "抬起的时间在长按之前")
        events = []
        let a = down("a")
        stall(0.6)
        let b = down("b")
        XCTAssertEqual(keys, ["a"], "第二指的时间在长按之前")
        up(a); up(b)
        events = []
        let c = down("c")
        stall(0.6)
        let miss = touch("c")
        miss.point.y = -20
        view.touchesBegan([miss], with: nil)
        XCTAssertEqual(keys, ["c"])
        XCTAssertEqual(previews, [keyLabel("c")], "预览换回字母")
        up(c)
    }

    func testSlidingOffAFiredHoldDropsTheSymbol() {
        holding()
        let finger = down("a")
        wait(0.6)
        move(finger, to: "s")
        XCTAssertEqual(previews, [keyLabel("s")])
        wait(0.6)
        XCTAssertEqual(previews, ["#"], "新键自己计时")
        finger.point = CGPoint(x: keyFrame("s").midX, y: -20)
        view.touchesMoved([finger], with: nil)
        up(finger)
        XCTAssertEqual(keys, [])
        let other = down("a")
        wait(0.6)
        move(other, to: "d")
        up(other)
        XCTAssertEqual(keys, ["d"])
    }

    func testHoldSettingOffLeavesKeysAsTheyWere() {
        let finger = down("q")
        wait(0.6)
        up(finger)
        XCTAssertEqual(keys, ["q"])
        XCTAssertNil(hint("q"))
        XCTAssertNil(element("q").accessibilityCustomActions)
        holding()
        XCTAssertEqual(hint("q"), "1")
        XCTAssertEqual(hint("m"), "?")
        XCTAssertNil(hint("space"))
        let action = element("q").accessibilityCustomActions![0]
        XCTAssertEqual(action.name, String(localized: "输入 \("1")"))
        _ = action.actionHandler?(action)
        XCTAssertEqual(keys, ["q", "1"])
        view.rows = KeyboardLayout.rows(page: .numbers)
        XCTAssertNil(hint("1"))
        XCTAssertNil(hint("@"))

        // 非字母页同样按 id 查长按表并出提示。
        setLanguage(.chinese)
        view.rows = KeyboardLayout.rows(page: .numbers, language: .chinese)
        XCTAssertEqual(hint("_"), "—")
        let mark = down("_")
        wait(0.6)
        XCTAssertEqual(previews, ["—"])
        up(mark)
        XCTAssertEqual(Array(keys.suffix(1)), ["—"])
    }

    private func element(_ id: String) -> UIAccessibilityElement {
        view.accessibilityElements!.compactMap { $0 as? UIAccessibilityElement }
            .first { $0.accessibilityIdentifier == "mechanical.key.\(id)" }!
    }

    private func hint(_ id: String) -> String? {
        view.layoutIfNeeded()
        let center = center(id)
        let cap = allViews(view).first { $0 is SelectricKeycapView && $0.convert($0.bounds, to: view).contains(center) }!
        return cap.subviews.compactMap { ($0 as? UILabel) }.first { $0.accessibilityIdentifier == "key.hint" }?.text
    }

    private func allViews(_ root: UIView) -> [UIView] { [root] + root.subviews.flatMap(allViews) }

    func testSlidingLeftOnDeleteSelectsWordsAndNeverRepeatsOrDeletes() {
        recordWords()
        let finger = down("delete")
        slide(finger, past: 1)
        slide(finger, past: 30)
        slide(finger, past: 30)
        wait(0.6)
        slide(finger, past: -40)
        up(finger)
        XCTAssertEqual(wordEvents, ["words 1", "words 2", "words 0", "end true"])
        XCTAssertEqual(keys, [], "退回零词抬起，一个字也不删")
        up(down("delete"))
        XCTAssertEqual(keys, ["delete"], "普通点按照旧")
    }

    func testWordModeDropsOnSecondThumbOrCancel() {
        recordWords()
        let first = down("delete")
        slide(first, past: 5)
        let a = down("a")
        XCTAssertEqual(wordEvents, ["words 1", "end false"])
        up(a); up(first)
        XCTAssertEqual(keys, ["a"])
        events = []
        let second = down("delete")
        slide(second, past: 5)
        cancel(second)
        XCTAssertEqual(wordEvents, ["words 1", "end false"])
        XCTAssertEqual(keys, [])
    }

    func testRepeatingOrSlidInDeleteHasNoWordMode() {
        recordWords()
        let held = down("delete")
        wait(0.5)
        slide(held, past: 30)
        up(held)
        XCTAssertFalse(events.contains { $0.hasPrefix("words") })
        XCTAssertTrue(events.contains("repeat"))
        events = []
        let other = down("m")
        move(other, to: "delete")
        slide(other, past: 30)
        up(other)
        XCTAssertEqual(wordEvents, [])
    }
}

/// R28、R29 接到控制器和试打页。
final class HoldAndWordDeleteTests: XCTestCase {
    private let buffer = TextBuffer()
    private let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 258))
    private var controller: TypistKeyboardController!
    private var haptics = 0

    private func start(_ text: String = "", language: InputLanguage = .english,
                       host: TypistKeyboardController.Host = .keyboardExtension) {
        let settings = KeyboardSettings()
        settings.language = language
        settings.animatesCompletions = false
        settings.holdForSymbols = true
        buffer.text = text
        PinyinEngineTests.engine?.reset()
        controller = TypistKeyboardController(host: host, pinyin: { $3(PinyinEngineTests.engine) })
        controller.attach(container: container, proxy: buffer)
        controller.setSoundEnabled(false)
        controller.hapticFeedback = { [unowned self] in haptics += 1 }
        container.layoutIfNeeded()
    }

    override func tearDown() {
        KeyboardSettings().holdForSymbols = true
        for key in ["clothtype.language", "clothtype.animateCompletions", "clothtype.holdForSymbols"] {
            UserDefaults.standard.removeObject(forKey: key)
            UserDefaults.standard.removeObject(forKey: key + ".changedAt")
        }
        super.tearDown()
    }

    private var view: MechanicalKeyboardView { container.keyboardView }
    private func press(_ keys: String...) { keys.forEach(controller.handleKey) }
    private func find(_ id: String) -> UIView? {
        func walk(_ root: UIView) -> UIView? {
            root.accessibilityIdentifier == id ? root : root.subviews.lazy.compactMap(walk).first
        }
        return walk(container)
    }
    private var struck: String? {
        let label = find("delete.selection") as! UILabel
        return label.isHidden ? nil : label.text
    }
    private var undoTitle: String? { container.candidateBar.undoTitle }

    /// 按住字母直到长按时间，再抬起。
    private func hold(_ id: String) {
        let element = view.accessibilityElements!.compactMap { $0 as? UIAccessibilityElement }
            .first { $0.accessibilityIdentifier == "mechanical.key.\(id)" }!
        let finger = HoldTouch()
        finger.point = CGPoint(x: element.accessibilityFrameInContainerSpace.midX, y: element.accessibilityFrameInContainerSpace.midY)
        // 按下震一次，长按到时再震一次：等长按真的到时，不赌固定时长（主线程忙时定时器会迟到）。
        let fired = haptics + 2
        view.touchesBegan([finger], with: nil)
        let deadline = Date(timeIntervalSinceNow: 10)
        while haptics < fired, Date() < deadline { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
        view.touchesEnded([finger], with: nil)
    }

    func testSettingDefaultsOnAndSwitchesAtOnce() {
        start()
        XCTAssertTrue(view.holdForSymbols)
        container.actions.onHoldForSymbols?(false)
        XCTAssertFalse(view.holdForSymbols)
        XCTAssertFalse(KeyboardSettings().holdForSymbols)
    }

    func testSymbolTakesTheNumberPagePathAndKeepsShift() {
        start("Hi")
        press("shift")
        hold("q")
        XCTAssertEqual(buffer.text, "Hi1")
        XCTAssertEqual(controller.engine.shift, .oneShot, "符号不用掉单次 Shift")
        XCTAssertEqual(controller.engine.page, .letters)
        XCTAssertEqual(haptics, 2, "按下一次，长按到时一次")
    }

    func testChineseSymbolAfterPinyin() {
        start(language: .chinese)
        press("w", "o")
        hold("x")
        XCTAssertEqual(buffer.text, "我“")
        hold("z")
        XCTAssertEqual(buffer.text, "我“、")
    }

    func testChineseHoldEllipsisDoublesOnCommit() {
        start("好", language: .chinese)
        hold("。")
        XCTAssertEqual(buffer.text, "好……")
    }

    func testTrialPageReplacesTheLetterAlreadyEntered() {
        start("Hi", host: .inAppDemo)
        press("shift")
        hold("q")
        XCTAssertEqual(buffer.text, "Hi1")
        XCTAssertEqual(controller.engine.shift, .oneShot, "手动的单次 Shift 还在")
    }

    func testTrialPageReplacesALetterThatWentIntoPinyin() {
        start(language: .chinese, host: .inAppDemo)
        press("w")
        hold("o")
        XCTAssertFalse(buffer.text.contains("o"))
        XCTAssertTrue(buffer.text.hasSuffix("9"))
        XCTAssertTrue(container.candidateBar.preedit.isEmpty)
    }

    func testThreeWordsGoAndComeBackWithUndo() {
        start("one two three four")
        view.onWordDelete?(1)
        XCTAssertEqual(struck, "four")
        view.onWordDelete?(3)
        XCTAssertEqual(struck, "two three four")
        XCTAssertEqual(haptics, 2)
        XCTAssertEqual(buffer.text, "one two three four", "抬起之前不动正文")
        view.onWordDeleteEnd?(true)
        XCTAssertNil(struck)
        XCTAssertEqual(buffer.text, "one ")
        XCTAssertEqual(undoTitle, String(localized: "恢复 \("two three four")"))
        controller.restoreCandidate()
        XCTAssertEqual(buffer.text, "one two three four")
    }

    func testLineBreakIsItsOwnStepAndSelectionStopsAtTheStart() {
        start("ab\ncd")
        view.onWordDelete?(2)
        XCTAssertEqual(struck, "⏎cd")
        view.onWordDelete?(9)
        XCTAssertEqual(struck, "ab⏎cd")
        view.onWordDeleteEnd?(true)
        XCTAssertEqual(buffer.text, "")
        controller.restoreCandidate()
        XCTAssertEqual(buffer.text, "ab\ncd")
    }

    func testNothingSelectedCancelledOrChangedHostDeletesNothing() {
        start("one two")
        view.onWordDelete?(1)
        view.onWordDelete?(0)
        XCTAssertNil(struck)
        view.onWordDeleteEnd?(true)
        view.onWordDelete?(1)
        view.onWordDeleteEnd?(false)
        view.onWordDelete?(1)
        buffer.text = "one two!"
        view.onWordDeleteEnd?(true)
        XCTAssertEqual(buffer.text, "one two!")
        XCTAssertNil(undoTitle)
    }

    func testFirstStepTakesTheWholeComposition() {
        start("正文", language: .chinese)
        press("n", "i", "h", "a", "o")
        view.onWordDelete?(4)
        XCTAssertEqual(struck, "nihao")
        view.onWordDeleteEnd?(true)
        XCTAssertTrue(container.candidateBar.preedit.isEmpty)
        XCTAssertEqual(buffer.text, "正文")
        XCTAssertNil(undoTitle)
    }

    func testPasswordFieldShowsDotsAndKeepsNoUndo() {
        buffer.secure = true
        start("abc def")
        view.onWordDelete?(1)
        XCTAssertEqual(struck, "•••")
        view.onWordDeleteEnd?(true)
        XCTAssertEqual(buffer.text, "abc ")
        XCTAssertNil(undoTitle)
    }
}

private final class HoldTouch: UITouch {
    var point = CGPoint.zero
    override var timestamp: TimeInterval { ProcessInfo.processInfo.systemUptime }
    override func location(in view: UIView?) -> CGPoint { point }
}
