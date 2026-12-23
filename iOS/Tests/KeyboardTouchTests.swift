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

    override func setUp() {
        view.rows = engine.rows()
        view.layoutIfNeeded()
        view.onStrike = { [unowned self] in events.append("strike \($0)") }
        view.onLetterContact = { [unowned self] key, _ in events.append("contact \(key)") }
        view.onDeleteRepeat = { [unowned self] _ in events.append("repeat") }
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
        let suite = "clothtype.tests.sound.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        var settings = KeyboardSettings(suiteName: suite)
        settings.language = .english
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 286))
        let buffer = TextBuffer()
        let controller = TypistKeyboardController(host: .inAppDemo, settings: settings, pinyin: { nil })
        controller.attach(container: container, proxy: buffer)
        container.layoutIfNeeded()
        container.keyboardView.layoutIfNeeded()
        var log: [String] = [], mechanism: [String] = []
        controller.soundPlayer = { key, _ in
            if key.hasPrefix("mech-") { mechanism.append(key) } else { log.append("sound \(key)") }
        }
        container.onStrike = { key in log.append("strike \(key)") }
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

    func testBothGlobeAndLanguageKeysAreTouchableAndPageLayoutStays32Keys() {
        let keyboard = MechanicalKeyboardView(frame: CGRect(x: 0, y: 0, width: 390, height: 286))
        keyboard.setSideKey(.both)
        keyboard.setLanguage(.chinese)
        keyboard.rows = KeyboardLayout.rows(page: .letters)
        keyboard.layoutIfNeeded()
        XCTAssertFalse(keyboard.inputModeButton.isHidden, "地球键 UIButton 显示")
        XCTAssertTrue(keyboard.inputModeButton.actions(forTarget: keyboard, forControlEvent: .touchDown)?.contains("pressInputMode") == true)
        var contacts: [String] = [], keys: [String] = []
        keyboard.onKeyContact = { contacts.append($0) }
        keyboard.onKey = { keys.append($0) }
        // 点按语言键：走普通键行程并切换中英文。
        guard let langElem = keyboard.accessibilityElements?.compactMap({ $0 as? UIAccessibilityElement })
            .first(where: { $0.accessibilityIdentifier == "mechanical.key.language" }) else {
            return XCTFail("缺少 language 无障碍键")
        }
        XCTAssertEqual(langElem.accessibilityLabel, "切换中英文")
        let rect = langElem.accessibilityFrameInContainerSpace
        let touch = FakeTouch()
        touch.point = CGPoint(x: rect.midX, y: rect.midY)
        keyboard.touchesBegan([touch], with: nil)
        keyboard.touchesEnded([touch], with: nil)
        XCTAssertEqual(contacts, ["language"])
        XCTAssertEqual(keys, ["language"])
        XCTAssertGreaterThan(keyboard.inputModeButton.frame.width, 0)
        // 切到数字页后 32 个槽位不变、两个键都还在。
        keyboard.rows = KeyboardLayout.rows(page: .numbers)
        keyboard.layoutIfNeeded()
        XCTAssertNotNil(keyboard.accessibilityElements?.compactMap({ $0 as? UIAccessibilityElement })
            .first(where: { $0.accessibilityIdentifier == "mechanical.key.language" }))
        // 无地球键时外观与现在相同（语言键占 29 槽，无额外语言槽）。
        keyboard.setSideKey(.language)
        keyboard.layoutIfNeeded()
        XCTAssertTrue(keyboard.inputModeButton.isHidden)
        XCTAssertNil(keyboard.accessibilityElements?.compactMap({ $0 as? UIAccessibilityElement })
            .first(where: { $0.accessibilityIdentifier == "mechanical.key.nextKeyboard" }))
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
            let sample = page == .letters ? ("q", "Q") : (page == .numbers ? ("1", "1") : ("[", "["))
            XCTAssertEqual(lookup(sample.0)?.label, sample.1)
        }
        keyboard.rows = KeyboardLayout.rows(page: .letters)
        for (state, value) in [(ShiftState.off, nil as Any?), (.oneShot, "已开启" as Any?), (.locked, "已锁定" as Any?)] {
            keyboard.setShiftState(state)
            XCTAssertEqual(lookup("shift")?.label, "大写")
            XCTAssertEqual(lookup("shift")?.value as? String, value as? String)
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
        let suite = "clothtype.tests.haptics.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        var settings = KeyboardSettings(suiteName: suite)
        settings.language = .english
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 286))
        let buffer = TextBuffer()
        let controller = TypistKeyboardController(host: .inAppDemo, settings: settings, pinyin: { nil })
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
        container.onHaptics?(false)
        controller.handleKey("a")
        count = 0
        let c = FakeTouch()
        c.point = centerOn(keyboard, "c")
        keyboard.touchesBegan([c], with: nil)
        keyboard.touchesEnded([c], with: nil)
        XCTAssertEqual(count, 0)
        container.onHaptics?(true)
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
        XCTAssertEqual(plate.frame, SelectricLayout.keyPreviewFrame(
            key: keyFrame("q"), containerWidth: view.bounds.width, barBottom: 0))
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

    func testPreviewShowsTheFaceCapitalOrNotAndChinesePunctuation() {
        up(down("shift"))
        let a = down("a")
        XCTAssertEqual(previews, ["A"])
        up(a)
        let b = down("b")
        XCTAssertEqual(previews, [keyLabel("b")])
        up(b)
        view.setLanguage(.chinese)
        up(down("numbers")); up(down("symbols"))
        let caret = down("^")
        XCTAssertEqual(previews, ["…"])
        up(caret)
    }

    func testPreviewFollowsSlidingAndHidesOnFunctionKeysAndTheBay() {
        let finger = down("a")
        move(finger, to: "s")
        XCTAssertEqual(previews, [keyLabel("s")])
        XCTAssertEqual(view.keyPreviews.first { !$0.isHidden }!.frame.midX, keyFrame("s").midX, accuracy: 0.5)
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

    func testControllerHidesPreviewWhenOffInPasswordFieldsAndWhenDismissed() {
        let suite = "clothtype.tests.preview.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        var settings = KeyboardSettings(suiteName: suite)
        settings.language = .english
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 286))
        let field = UITextView()
        let controller = TypistKeyboardController(host: .inAppDemo, settings: settings, pinyin: { nil })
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

        container.onKeyPreview?(false)
        result = press()
        XCTAssertEqual(result.shown, 0, "设置里关闭")
        keyboard.touchesCancelled([result.finger], with: nil)
        container.onKeyPreview?(true)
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
        let suite = "clothtype.tests.switch.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        for haptics in [true, false] {
            var settings = KeyboardSettings(suiteName: suite)
            settings.language = .english
            settings.hapticsEnabled = haptics
            let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 286))
            container.showsLanguageKey = true
            let controller = TypistKeyboardController(host: .keyboardExtension, settings: settings, pinyin: { nil })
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
        let controller = TypistKeyboardController(host: .inAppDemo, settings: KeyboardSettings(suiteName: suite), pinyin: { nil })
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
        let bed = SelectricLayout.Keybed(size: view.bounds.size)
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
