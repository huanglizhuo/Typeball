import CoreText
import SceneKit
import XCTest

private final class ContractTouch: UITouch {
    var point = CGPoint.zero
    var time: TimeInterval = 0
    override func location(in view: UIView?) -> CGPoint { point }
    override var timestamp: TimeInterval { time }
}

final class GboardContractTests: XCTestCase {
    private var savedWindows: [UIWindow] = []

    override func tearDown() {
        TypistKeyboardController.clearProcessSavedCompositionForTesting()
        for window in savedWindows { window.isHidden = true }
        savedWindows = []
        if let engine = PinyinEngineTests.engine {
            engine.configure(learns: true, fuzzy: [])
            engine.reset()
        }
    }

    private func attachToWindow(_ view: UIView, size: CGSize) -> UIWindow {
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.isHidden = false
        window.addSubview(view)
        view.frame = CGRect(origin: .zero, size: size)
        savedWindows.append(window)
        view.layoutIfNeeded()
        return window
    }

    private func holdIDs(_ language: InputLanguage) -> Set<String> {
        Set(KeyboardLayout.holdSymbols(language: language).keys)
    }

    private func wheel(for rows: [KeyRow]) -> TypeWheel {
        let first = rows[0][0]
        if first.id == "1" { return .numbers }
        if first.id == "q" { return first.label.first!.isUppercase ? .letters : .lowercase }
        return .symbols
    }

    // MARK: 字球与键位一致性

    func testEverySingleCharacterKeyAndHoldCharacterLivesOnWheels() {
        for language in InputLanguage.allCases {
            for page in KeyboardPage.allCases {
                let rows = KeyboardLayout.rows(page: page, shift: .off, language: language)
                let targetWheel = wheel(for: rows)
                for key in rows.flatMap({ $0 }) where key.id.count == 1 {
                    var ink = SelectricInk()
                    XCTAssertNotNil(ink.select(key.id, on: targetWheel), "\(language) \(page) key \(key.id) missing on \(targetWheel)")
                    XCTAssertNotNil(SelectricCharacterMap(key.label, on: targetWheel) ?? { () -> SelectricCharacterMap? in
                        var ink = SelectricInk(); return ink.select(key.id, on: targetWheel)
                    }(), "\(language) \(page) label \(key.label) missing on \(targetWheel)")
                }
                let shiftRows = KeyboardLayout.rows(page: page, shift: .oneShot, language: language)
                for key in shiftRows.flatMap({ $0 }) where key.id.count == 1 {
                    var ink = SelectricInk()
                    XCTAssertNotNil(ink.select(key.id, on: wheel(for: shiftRows)),
                                    "\(language) \(page) shifted key \(key.id) missing")
                }
            }
            let allGlyphs = TypeWheel.allCases.flatMap { wheel in wheel.bands.flatMap { $0 } }
            for (_, hold) in KeyboardLayout.holdSymbols(language: language) {
                let folded = SelectricCharacterMap.fold(hold)
                XCTAssertTrue(allGlyphs.contains(folded), "hold \(hold) (folded \(folded)) not on any wheel")
            }
            for source in holdIDs(language) {
                XCTAssertEqual(source.count, 1)
            }
        }
    }

    // MARK: Shift、大小写与手指

    private func makeController(language: InputLanguage,
                                pinyin: PinyinEngine? = nil) -> (TypistKeyboardController, TypistKeyboardContainerView, ScriptedHostProxy) {
        let suite = "gboard.contract.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        var settings = KeyboardSettings(local: defaults, shared: nil)
        settings.language = language
        settings.setSoundEnabled(false)
        settings.hapticsEnabled = false
        settings.animatesCompletions = false
        let proxy = ScriptedHostProxy()
        proxy.autocapitalizationType = .sentences
        proxy.keyboardType = .default
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 324))
        let controller = TypistKeyboardController(host: .inAppDemo, settings: settings) { _, _, done in done(pinyin) }
        controller.attach(container: container, proxy: proxy)
        container.layoutIfNeeded()
        return (controller, container, proxy)
    }

    private func shiftElement(_ container: TypistKeyboardContainerView) -> UIAccessibilityElement? {
        container.keyboardView.accessibilityElements?.compactMap { $0 as? UIAccessibilityElement }
            .first { $0.accessibilityIdentifier == "mechanical.key.shift" }
    }

    private func letterLabel(_ id: String, in container: TypistKeyboardContainerView) -> String? {
        letterLabel(id, in: container.keyboardView.rows)
    }

    private func letterLabel(_ id: String, in rows: [KeyRow]) -> String? {
        rows.flatMap { $0 }.first { $0.id == id }?.label
    }

    func testAutoCaseFollowsRowsWheelAndShiftLamp() {
        let (controller, container, proxy) = makeController(language: .english)
        XCTAssertEqual(controller.engine.shift, .oneShot)
        XCTAssertEqual(letterLabel("q", in: container), "Q")
        XCTAssertEqual(wheel(for: container.keyboardView.rows), .letters)

        controller.handleKey("a")
        XCTAssertEqual(proxy.text, "A")
        XCTAssertEqual(controller.engine.shift, .off)
        XCTAssertEqual(letterLabel("a", in: container), "a")
        XCTAssertEqual(wheel(for: container.keyboardView.rows), .lowercase)
        let offLamp = shiftElement(container)
        XCTAssertEqual(offLamp?.accessibilityValue, nil)
        XCTAssertFalse(offLamp?.accessibilityTraits.contains(.selected) == true)

        controller.handleKey(".")
        controller.handleKey(FunctionKeyID.space)
        XCTAssertEqual(controller.engine.shift, .oneShot)
        XCTAssertEqual(letterLabel("q", in: container), "Q")
        XCTAssertEqual(wheel(for: container.keyboardView.rows), .letters)
        XCTAssertEqual(shiftElement(container)?.accessibilityValue, "已开启")

        controller.handleKey("shift")
        controller.handleKey("shift")
        XCTAssertEqual(controller.engine.shift, .locked)
        controller.handleKey("b")
        XCTAssertTrue(proxy.text.hasSuffix("B"))
        XCTAssertEqual(controller.engine.shift, .locked)
        XCTAssertEqual(letterLabel("b", in: container), "B")
        XCTAssertEqual(shiftElement(container)?.accessibilityValue, "已锁定")
    }

    func testSameRowsDoNotRebuildAccessibilityAndCaseChangeKeepsHeldFingersAndPreviews() {
        let keyboard = MechanicalKeyboardView(frame: CGRect(x: 0, y: 0, width: 390, height: 286))
        attachToWindow(keyboard, size: keyboard.bounds.size)
        var engine = KeyboardInputEngine()
        keyboard.rows = engine.rows(language: .english, composing: false)
        keyboard.layoutIfNeeded()
        let firstElement = keyboard.accessibilityElements?.first as AnyObject
        keyboard.rows = engine.rows(language: .english, composing: false)
        let afterDuplicate = keyboard.accessibilityElements?.first as AnyObject
        XCTAssertTrue(firstElement === afterDuplicate, "identical rows rebuilt accessibility")

        var typed = ""
        keyboard.onKey = { key in
            let event = engine.handleKey(key)
            typed += event.insertedText ?? ""
        }
        let aRect = keyboard.accessibilityElements!.compactMap { $0 as? UIAccessibilityElement }
            .first { $0.accessibilityIdentifier == "mechanical.key.a" }!.accessibilityFrameInContainerSpace
        let bRect = keyboard.accessibilityElements!.compactMap { $0 as? UIAccessibilityElement }
            .first { $0.accessibilityIdentifier == "mechanical.key.b" }!.accessibilityFrameInContainerSpace

        let finger1 = ContractTouch(); finger1.point = CGPoint(x: aRect.midX, y: aRect.midY); finger1.time = 1
        keyboard.touchesBegan([finger1], with: nil)
        XCTAssertFalse(keyboard.keyPreviews[0].isHidden)
        // 第二根手指按下前，第一根手指仍按住时大小写变了：预览与手指行程都保留。
        engine.setAutoCapitalize(true, at: "start")
        keyboard.rows = engine.rows(language: .english, composing: false)
        keyboard.setShiftState(engine.shift)
        XCTAssertFalse(keyboard.keyPreviews[0].isHidden)
        XCTAssertEqual(letterLabel("a", in: keyboard.rows), "A")

        let finger2 = ContractTouch(); finger2.point = CGPoint(x: bRect.midX, y: bRect.midY); finger2.time = 1.05
        keyboard.touchesBegan([finger2], with: nil)
        finger2.time = 1.1
        keyboard.touchesEnded([finger2], with: nil)
        finger1.time = 1.15
        keyboard.touchesEnded([finger1], with: nil)
        XCTAssertEqual(typed.count, 2, "two held fingers lost a key: \(typed)")
        XCTAssertEqual(typed.lowercased(), "ab")
    }

    // MARK: 一次性大写先落墨再换球、压缩对准与反向取消

    private func elementOnWindow() -> (SelectricElement, UIWindow) {
        let element = SelectricElement(preloadInBackground: false)
        element.frame = CGRect(x: 0, y: 0, width: 60, height: 60)
        let window = attachToWindow(element, size: element.bounds.size)
        return (element, window)
    }

    func testOneShotStrikeInksBeforeBallSinksAndKeepsInkUntilSwap() {
        let (element, _) = elementOnWindow()
        element.setWheel(.letters, animated: false)
        let aSlot = SelectricCharacterMap("A", on: .letters)!.slot
        let t0 = CACurrentMediaTime()
        XCTAssertTrue(element.select("a", at: t0, duration: 0.108))
        element.advance(to: t0 + 0.05)
        element.strike(at: t0 + 0.05)
        element.setWheel(.lowercase, animated: true)

        // 冲击在 t0+0.108，色带 0.116 后离纸，球才开始换。
        element.advance(to: t0 + 0.12)
        XCTAssertEqual(element.renderedInk.slot, aSlot)
        XCTAssertGreaterThan(element.renderedInk.amount, 0.99)
        XCTAssertEqual(element.ballOffsets, [0])

        element.advance(to: t0 + 0.19)
        XCTAssertEqual(element.ballOffsets, [0])
        XCTAssertGreaterThan(element.renderedInk.amount, 0.99)

        element.advance(to: t0 + 0.26)
        XCTAssertEqual(element.outgoingWheel, .letters)
        XCTAssertEqual(element.activeWheel, .lowercase)
        XCTAssertEqual(element.outgoingInk?.slot, aSlot)
        XCTAssertGreaterThan(element.outgoingInk?.amount ?? 0, 0.99, "ink faded before old ball sank")
    }

    func testKeyDuringExchangeAlignsBeforeStrikeAtExchangeEnd() {
        let (element, _) = elementOnWindow()
        element.setWheel(.lowercase, animated: false)
        let start = CACurrentMediaTime()
        element.setWheel(.numbers, animated: true, at: start)
        element.advance(to: start + 0.06)
        XCTAssertEqual(element.ballOffsets.count, 2)

        let keyTime = start + 0.06
        let cell = SelectricCharacterMap("7", on: .numbers)!
        XCTAssertTrue(element.select("7", at: keyTime, duration: 0.108))
        element.strike(at: keyTime)
        // 击打落在换球结束时。
        element.advance(to: start + 0.21)
        XCTAssertEqual(element.strikeDepth, 0)
        element.advance(to: start + 0.24)
        XCTAssertEqual(element.strikeDepth, 1, accuracy: 0.01)

        XCTAssertEqual(element.pendingWheel, nil)
        XCTAssertEqual(element.activeWheel, .numbers)
        XCTAssertEqual(element.ballOffsets, [0])
        XCTAssertEqual(element.renderedInk.slot, cell.slot)
        let yawError = abs(atan2(sin(element.yaw - cell.yaw), cos(element.yaw - cell.yaw)))
        XCTAssertLessThan(yawError, 0.01, "ball not aligned when the exchange finished")
        XCTAssertLessThan(abs(element.tilt - cell.tilt), 0.01)
    }

    func testReverseDuringExchangeRunsBackFromWhereItIs() {
        let (element, _) = elementOnWindow()
        element.setWheel(.lowercase, animated: false)
        let start = CACurrentMediaTime()
        element.setWheel(.numbers, animated: true, at: start)
        element.advance(to: start + 0.08)
        let before = element.ballOffsets

        element.setWheel(.lowercase, animated: true, at: start + 0.08)
        XCTAssertNil(element.pendingWheel)
        XCTAssertEqual(element.activeWheel, .lowercase)
        XCTAssertEqual(element.outgoingWheel, .numbers)
        XCTAssertEqual(element.ballOffsets[0], before[1], accuracy: 0.001, "同一只球原地不跳")
        XCTAssertEqual(element.ballOffsets[1], before[0], accuracy: 0.001)
        element.advance(to: start + 0.12)
        XCTAssertGreaterThan(element.ballOffsets[0], before[1], "往回走")
        element.advance(to: start + 0.17)
        XCTAssertEqual(element.ballOffsets, [0])
        XCTAssertEqual(element.activeWheel, .lowercase)
        XCTAssertFalse(element.isAnimating)
    }

    func testThirdWheelWaitsForTheExchangeThenLatestWins() {
        let (element, _) = elementOnWindow()
        element.setWheel(.lowercase, animated: false)
        let start = CACurrentMediaTime()
        element.setWheel(.numbers, animated: true, at: start)
        element.setWheel(.letters, animated: true, at: start + 0.05)
        element.setWheel(.symbols, animated: true, at: start + 0.06)
        XCTAssertEqual(element.pendingWheel, .symbols)
        XCTAssertEqual(element.activeWheel, .numbers)
        element.advance(to: start + 0.30)
        XCTAssertEqual(element.activeWheel, .symbols)
        XCTAssertEqual(element.outgoingWheel, .numbers)
        element.advance(to: start + 0.50)
        XCTAssertEqual(element.ballOffsets, [0])
        XCTAssertFalse(element.isAnimating)
    }

    /// R55：改目标不清掉进行中的击打；最长的转动，冲击也不晚于按下后 0.090。
    func testNewAimKeepsTheStrikeAndImpactIsEarly() {
        let (element, _) = elementOnWindow()
        element.setWheel(.lowercase, animated: false)
        let t0 = CACurrentMediaTime()
        XCTAssertTrue(element.select("a", at: t0))
        element.strike(at: t0 + 0.06)
        element.advance(to: t0 + 0.07)
        let depth = element.strikeDepth
        XCTAssertGreaterThan(depth, 0.4)
        XCTAssertTrue(element.select("p", at: t0 + 0.07))
        XCTAssertEqual(element.strikeDepth, depth, "strike zeroed by a new aim")
        XCTAssertEqual(element.renderedInk.amount, 0, "旧击打不给新字上墨")
        element.advance(to: t0 + 0.08)
        XCTAssertEqual(element.strikeDepth, 1, accuracy: 0.001)

        for key in "qpzm" {
            let start = t0 + 1 + Double(key.asciiValue!)
            element.select(String(key), at: start)
            // 键按到 0.96 才击打，60Hz 下最晚约 0.067。
            element.strike(at: start + 0.067)
            element.advance(to: start + 0.087)
            XCTAssertEqual(element.strikeDepth, 1, accuracy: 0.001, String(key))
            element.advance(to: start + 0.5)
        }
    }

    /// R56：长按的符号在别的球上就换球，取消换回来，不转休止字模。
    func testHeldSymbolSwapsWheelAndComesBack() throws {
        let (element, _) = elementOnWindow()
        element.setWheel(.lowercase, animated: false)
        let symbol = try XCTUnwrap(["%", "[", "#", "_", "~"].first { SelectricCharacterMap($0, on: .lowercase) == nil })
        let t0 = CACurrentMediaTime()
        element.preview("q", at: t0)
        element.preview(symbol, at: t0 + 0.4, anyWheel: true)
        XCTAssertEqual(element.outgoingWheel, .lowercase)
        let wheel = element.activeWheel
        XCTAssertNotEqual(wheel, .lowercase)
        XCTAssertEqual(element.renderedInk.slot, SelectricCharacterMap(symbol, on: wheel)!.slot)
        element.finishPreview(commit: false, at: t0 + 1)
        element.advance(to: t0 + 2)
        XCTAssertEqual(element.activeWheel, .lowercase)
        XCTAssertFalse(element.isAnimating)

        let yaw = element.yaw
        element.preview("汉", at: t0 + 3, anyWheel: true)
        element.advance(to: t0 + 4)
        XCTAssertEqual(element.yaw, yaw, "哪只球上都没有：球不动")
        XCTAssertEqual(element.activeWheel, .lowercase)
    }

    // MARK: 中文键位、输出、R41、分词与槽 34

    func testChineseKeysOutputsDigitPunctuationAndSeparator() throws {
        let engine = try XCTUnwrap(PinyinEngineTests.engine)
        engine.reset()
        let (controller, container, proxy) = makeController(language: .chinese, pinyin: engine)
        XCTAssertEqual(letterLabel("q", in: container), "q")

        proxy.text = "3"
        controller.handleKey("，")
        XCTAssertEqual(proxy.text, "3,")
        controller.handleKey("？")
        XCTAssertEqual(proxy.text, "3，？")

        proxy.text = "3"
        controller.handleKey("。")
        controller.handleKey(FunctionKeyID.space)
        XCTAssertEqual(proxy.text, "3. ")

        proxy.text = "1"
        controller.handleKey("。")
        controller.handleKey("？")
        XCTAssertEqual(proxy.text, "1.？")

        proxy.text = "好"
        controller.handleKey("，")
        controller.handleKey("。")
        XCTAssertEqual(proxy.text, "好，。")

        controller.handleKey("…")
        controller.handleKey("—")
        XCTAssertEqual(proxy.text, "好，。……——")
        controller.handleKey("《")
        controller.handleKey("》")
        XCTAssertEqual(proxy.text, "好，。……——《》")

        engine.reset()
        controller.handleKey("n")
        controller.handleKey("i")
        XCTAssertTrue(container.keyboardView.rows[2].contains { $0.id == "'" && $0.label == "分词" })
        XCTAssertFalse(container.keyboardView.rows.flatMap { $0 }.contains { $0.id == FunctionKeyID.shift })
        controller.handleKey("'")
        XCTAssertTrue(engine.rawInput.contains("'"))
        controller.handleKey(FunctionKeyID.space)
        XCTAssertFalse(container.keyboardView.rows.flatMap { $0 }.contains { $0.id == "'" })
        XCTAssertTrue(container.keyboardView.rows[2].contains { $0.id == FunctionKeyID.shift })

    }

    func testNumbersBottomHalfwidthMarksNeverBecomeFullwidth() throws {
        let engine = try XCTUnwrap(PinyinEngineTests.engine)
        engine.reset()
        let (controller, _, proxy) = makeController(language: .chinese, pinyin: engine)
        controller.handleKey(FunctionKeyID.numbers)
        XCTAssertTrue(controller.engine.page == .numbers)
        controller.handleKey(FunctionKeyID.return)
        proxy.text = "30"
        controller.handleKey(",")
        controller.handleKey("？")
        XCTAssertEqual(proxy.text, "30,？")
    }

    func testSlotThirtyFourGeometryHitHoldNeighborAndTouch() {
        for (width, height) in [(390.0, 286.0), (320.0, 240.0), (844.0, 150.0)] {
            let bed = SelectricLayout.Keybed(size: CGSize(width: width, height: height), sideKey: .globe, secondRowCount: 10)
            XCTAssertEqual(bed.keys.count, 35)
            XCTAssertEqual(bed.secondRowCount, 10)
            let slot34 = bed.keys[34]
            XCTAssertFalse(slot34.isEmpty)
            XCTAssertEqual(slot34.minY, bed.keys[10].minY, accuracy: 0.001)
            XCTAssertEqual(slot34.width, bed.keys[0].width, accuracy: 0.001)
            XCTAssertEqual(bed.hit(CGPoint(x: slot34.midX, y: slot34.midY)), 34)
            XCTAssertTrue(bed.holds(34, at: CGPoint(x: slot34.midX, y: slot34.midY)))
            XCTAssertEqual(bed.slotRanges[1].last, 34)
            XCTAssertEqual(bed.keys[10].midX - slot34.midX, bed.keys[0].midX - bed.keys[9].midX, accuracy: 2)
        }
        let nine = SelectricLayout.Keybed(size: CGSize(width: 390, height: 286), secondRowCount: 9)
        XCTAssertTrue(nine.keys[34].isEmpty)
        XCTAssertFalse(nine.holds(34, at: CGPoint(x: 380, y: 90)))

        let keyboard = MechanicalKeyboardView(frame: CGRect(x: 0, y: 0, width: 390, height: 286))
        attachToWindow(keyboard, size: keyboard.bounds.size)
        keyboard.rows = KeyboardLayout.rows(page: .numbers, language: .english)
        keyboard.layoutIfNeeded()
        var received: [String] = []
        keyboard.onKey = { received.append($0) }
        let rect = keyboard.accessibilityElements!.compactMap { $0 as? UIAccessibilityElement }
            .first { $0.accessibilityIdentifier == "mechanical.key./" }!.accessibilityFrameInContainerSpace
        let touch = ContractTouch(); touch.point = CGPoint(x: rect.midX, y: rect.midY); touch.time = 1
        keyboard.touchesBegan([touch], with: nil)
        keyboard.touchesEnded([touch], with: nil)
        XCTAssertEqual(received, ["/"])
    }


    private func subviews<T: UIView>(_ type: T.Type, in view: UIView) -> [T] {
        view.subviews.reduce(into: []) { result, sub in
            if let match = sub as? T { result.append(match) }
            result.append(contentsOf: subviews(type, in: sub))
        }
    }

    private func inkRect(_ text: String, font: UIFont, bounds: CGRect, alignmentRight: Bool) -> CGRect {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let lineWidth = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let baselineFromTop = (bounds.height - font.lineHeight) / 2 + ascent
        let left = alignmentRight ? bounds.maxX - CGFloat(lineWidth) : bounds.minX + (bounds.width - CGFloat(lineWidth)) / 2
        let cgLeft = left + ink.minX
        let cgTop = baselineFromTop - ink.maxY
        return CGRect(x: cgLeft, y: cgTop, width: max(0, ink.width), height: max(0, ink.height))
    }

    func testLowercaseBaselinesDescendersAndHintClearance() {
        let keyboard = MechanicalKeyboardView(frame: CGRect(x: 0, y: 0, width: 390, height: 286))
        attachToWindow(keyboard, size: keyboard.bounds.size)
        keyboard.holdForSymbols = true
        keyboard.rows = KeyboardLayout.rows(page: .letters, shift: .off, language: .english)
        keyboard.layoutIfNeeded()
        let caps = subviews(SelectricKeycapView.self, in: keyboard)
        XCTAssertEqual(caps.count, 35)
        var centers: [CGFloat] = []
        var sizes: Set<CGFloat> = []
        for cap in caps {
            guard let letter = cap.subviews.compactMap({ $0 as? UILabel }).first(where: { $0.accessibilityIdentifier != "key.hint" && ($0.text?.count == 1 && $0.text!.first!.isLetter) }),
                  let text = letter.text else { continue }
            guard ("a"..."z").contains(text.first!) else { continue }
            let centerInCap = cap.convert(letter.center, from: letter.superview)
            centers.append(centerInCap.y)
            sizes.insert(letter.font.pointSize)
            let localBounds = CGRect(origin: CGPoint(x: centerInCap.x - letter.bounds.width/2, y: centerInCap.y - letter.bounds.height/2), size: letter.bounds.size)
            let baselineY = localBounds.minY + (localBounds.height - letter.font.lineHeight) / 2 + letter.font.ascender
            XCTAssertLessThan(baselineY - letter.font.descender, cap.bounds.height - 4, "\(text) descender near bottom edge")
            XCTAssertGreaterThan(baselineY - letter.font.ascender, 4, "\(text) top near cap edge")
            if let hint = cap.subviews.compactMap({ $0 as? UILabel }).first(where: { $0.accessibilityIdentifier == "key.hint" && $0.text != nil && !$0.text!.isEmpty }) {
                let hintCenter = cap.convert(hint.center, from: hint.superview)
                let hintLocal = CGRect(x: hintCenter.x - hint.bounds.width/2, y: hintCenter.y - hint.bounds.height/2, width: hint.bounds.width, height: hint.bounds.height)
                let mainInk = inkRect(text, font: letter.font, bounds: localBounds, alignmentRight: false)
                let hintInk = inkRect(hint.text!, font: hint.font, bounds: hintLocal, alignmentRight: true)
                XCTAssertFalse(mainInk.insetBy(dx: -0.5, dy: -0.5).intersects(hintInk), "hint overlaps \(text): \(mainInk) vs \(hintInk)")
            }
        }
        XCTAssertEqual(sizes.count, 1)
        for y in centers { XCTAssertEqual(y, centers.first!, accuracy: 0.01) }
    }

    func testSymbolGlyphFallbackFontsResolveAllGlyphs() {
        let base = UIFont.systemFont(ofSize: 16, weight: .medium)
        for text in ["√", "∆", "™", "©", "✓", "π", "•", "「", "」", "‘", "’", "［"] {
            let font = CTFontCreateForString(base, text as CFString, CFRange(location: 0, length: (text as NSString).length))
            var glyphs = [CGGlyph](repeating: 0, count: text.utf16.count)
            let chars = Array(text.utf16)
            let ok = CTFontGetGlyphsForCharacters(font, chars, &glyphs, glyphs.count)
            XCTAssertTrue(ok, "no fallback glyph for \(text)")
            XCTAssertTrue(glyphs.allSatisfy { $0 != 0 }, "glyph 0 for \(text)")
        }
    }

    func testUsesSystemFontsForKeycapsPreviewAndPaper() throws {
        let keyboard = MechanicalKeyboardView(frame: CGRect(x: 0, y: 0, width: 390, height: 286))
        attachToWindow(keyboard, size: keyboard.bounds.size)
        keyboard.rows = KeyboardLayout.rows(page: .letters, shift: .off, language: .english)
        keyboard.layoutIfNeeded()
        let capLabel = try XCTUnwrap(subviews(SelectricKeycapView.self, in: keyboard)
            .flatMap { subviews(UILabel.self, in: $0) }
            .first { $0.accessibilityIdentifier != "key.hint" && $0.text == "q" })
        let preview = KeyPreviewView()
        preview.show("q", in: CGRect(x: 0, y: 0, width: 60, height: 60))
        let editor = UITextView()
        let paper = TrialPaperView(editor: editor)
        _ = paper
        let paperFont = try XCTUnwrap(editor.typingAttributes[.font] as? UIFont)
        let system = UIFont.systemFont(ofSize: 16, weight: .medium).familyName
        let mono = UIFont.monospacedSystemFont(ofSize: 19, weight: .bold).familyName
        XCTAssertEqual(capLabel.font.familyName, system)
        XCTAssertEqual(preview.label.font.familyName, system)
        XCTAssertEqual(paperFont.familyName, mono)
        for font in [capLabel.font!, preview.label.font!, paperFont] {
            XCTAssertFalse(font.familyName.contains("Helvetica") || font.familyName.contains("Courier"))
        }
    }

    func testSeparatorKeyDoesNotStrikeBall() {
        let keyboard = MechanicalKeyboardView(frame: CGRect(x: 0, y: 0, width: 390, height: 286))
        attachToWindow(keyboard, size: keyboard.bounds.size)
        keyboard.rows = KeyboardLayout.rows(page: .letters, shift: .off, language: .chinese, composing: true)
        keyboard.layoutIfNeeded()
        var sounds: [SelectricSound] = []
        var keys: [String] = []
        keyboard.onMechanism = { sounds.append($0) }
        keyboard.onKey = { keys.append($0) }
        let rect = keyboard.accessibilityElements!.compactMap { $0 as? UIAccessibilityElement }
            .first { $0.accessibilityIdentifier == "mechanical.key.'" }!.accessibilityFrameInContainerSpace
        let touch = ContractTouch(); touch.point = CGPoint(x: rect.midX, y: rect.midY); touch.time = 1
        keyboard.touchesBegan([touch], with: nil)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.06))
        touch.time = 1.1
        keyboard.touchesEnded([touch], with: nil)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
        XCTAssertEqual(keys, ["'"])
        XCTAssertFalse(sounds.contains(.impact), "separator key must not strike the ball: \(sounds)")
    }

    // MARK: 机壳分带性能与四球内存增量

    func testTenKeyHousingBandRedrawTimeAndVariants() throws {
        for dark in [false, true] {
            for side: SelectricSideKey in [.globe, .hidden] {
                let chassis = SelectricChassisView()
                chassis.overrideUserInterfaceStyle = dark ? .dark : .light
                let metrics = SelectricLayout(size: CGSize(width: 390, height: 324), clearance: 0)
                chassis.frame = metrics.casting
                let bed9 = SelectricLayout.Keybed(size: metrics.bed.size, sideKey: side, secondRowCount: 9)
                let bed10 = SelectricLayout.Keybed(size: metrics.bed.size, sideKey: side, secondRowCount: 10)
                XCTAssertFalse(bed9.usesVerticalBands)
                chassis.setGeometry(metrics, keybed: bed10)
                let cached10 = chassis.layer.contents
                chassis.setGeometry(metrics, keybed: bed9)
                let cached9 = chassis.layer.contents
                XCTAssertNotNil(cached10)
                XCTAssertNotNil(cached9)
                XCTAssertTrue((cached10 as AnyObject) !== (cached9 as AnyObject), "10-key and 9-key housing must differ")

                let start = CACurrentMediaTime()
                for i in 0..<200 {
                    chassis.setGeometry(metrics, keybed: i.isMultiple(of: 2) ? bed10 : bed9)
                }
                let switchMs = (CACurrentMediaTime() - start) * 1000 / 200
                XCTAssertLessThan(switchMs, 4, "housing page switch took \(switchMs) ms")
                print("housing switch cached dark=\(dark) hidden=\(side == .hidden): \(String(format: "%.4f", switchMs)) ms")
            }
        }
    }

    private func footprint() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<natural_t>.stride)
        let kr = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return kr == KERN_SUCCESS ? info.phys_footprint : 0
    }

    func testFourWheelsMemoryIncrementAndCache() {
        let processBefore = footprint()
        let element = SelectricElement(preloadInBackground: false)
        attachToWindow(element, size: CGSize(width: 60, height: 60))
        element.setWheel(.letters, animated: false)
        element.advance(to: CACurrentMediaTime())
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        let before = footprint()

        element.preloadAllWheelsNow()
        for wheel in TypeWheel.allCases {
            element.setWheel(wheel, animated: false)
            element.layoutIfNeeded()
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
        let after = footprint()
        let deltaMB = Double(after > before ? after - before : 0) / 1_048_576
        let totalDeltaMB = Double(footprint() > processBefore ? footprint() - processBefore : 0) / 1_048_576
        print("four typeballs total cached=\(element.cachedWheelCount), footprint delta from process baseline = \(String(format: "%.2f", totalDeltaMB)) MB, over initial letters ball = \(String(format: "%.2f", deltaMB)) MB")

        XCTAssertEqual(element.cachedWheelCount, 4)
        XCTAssertLessThan(deltaMB, 80)

        for wheel in TypeWheel.allCases { element.setWheel(wheel, animated: false) }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
        let beforeRepeat = footprint()
        for _ in 0..<20 {
            for wheel in TypeWheel.allCases { element.setWheel(wheel, animated: false) }
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
        let afterRepeat = footprint()
        let repeatMB = Double(afterRepeat > beforeRepeat ? afterRepeat - beforeRepeat : 0) / 1_048_576
        // 预热后连切 20 轮再量：真泄漏每轮约 3 MB 会累计到 60 MB 以上，阈值 20 MB 只放过约 4 MB 的一次性进程波动。
        print("repeat cached wheel switches (20 rounds) footprint delta = \(String(format: "%.2f", repeatMB)) MB")
        XCTAssertLessThan(repeatMB, 20)
    }

    private final class LocalTouch: UITouch {
        var p = CGPoint.zero
        override func location(in view: UIView?) -> CGPoint { p }
    }

    func testTappingLanguageSeatSwitchesLanguageAndValue() {
        let suite = "lang.seat.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var settings = KeyboardSettings(local: defaults, shared: nil)
        settings.language = .english
        let controller = TypistKeyboardController(host: .inAppDemo, settings: settings) { _, _, done in done(nil) }
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 324))
        let proxy = TextBuffer()
        controller.attach(container: container, proxy: proxy)
        container.showsLanguageKey = true
        container.layoutIfNeeded()
        let kv = container.keyboardView
        kv.layoutIfNeeded()
        func elem() -> UIAccessibilityElement? {
            kv.accessibilityElements?.compactMap { $0 as? UIAccessibilityElement }.first { $0.accessibilityIdentifier == "mechanical.key.language" }
        }
        XCTAssertEqual(elem()?.accessibilityValue as? String, "英文")
        let f = elem()!.accessibilityFrameInContainerSpace
        let touch = LocalTouch(); touch.p = CGPoint(x: f.midX, y: f.midY)
        kv.touchesBegan([touch], with: nil)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.06))
        kv.touchesEnded([touch], with: nil)
        XCTAssertEqual(controller.engine.page, .letters)
        XCTAssertEqual(elem()?.accessibilityValue as? String, "中文")
        XCTAssertTrue(kv.rows[3].contains { $0.id == "，" })
    }

    func testPunctuationHoldDuringPinyinReplacesOnlyMark() throws {
        let engine = try XCTUnwrap(PinyinEngineTests.engine)
        engine.configure(learns: true, fuzzy: [])
        engine.reset()
        defer { engine.reset() }
        func makeTrial() -> (TypistKeyboardController, TypistKeyboardContainerView, TextBuffer) {
            let suite = "phold.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            var settings = KeyboardSettings(local: defaults, shared: nil)
            settings.language = .chinese
            settings.holdForSymbols = true
            settings.setSoundEnabled(false)
            settings.hapticsEnabled = false
            let proxy = TextBuffer()
            proxy.autocapitalizationType = .none
            let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 324))
            let controller = TypistKeyboardController(host: .inAppDemo, settings: settings) { _, _, done in done(engine) }
            controller.attach(container: container, proxy: proxy)
            container.layoutIfNeeded()
            return (controller, container, proxy)
        }
        func tap(_ id: String, on controller: TypistKeyboardController) { controller.handleKey(id) }
        let (c1, _, p1) = makeTrial()
        for ch in "ni" { tap(String(ch), on: c1) }
        tap("。", on: c1)
        engine.reset()
        // 短按结果应是 首选。；长按 。 换成 … 时只替换末尾标点得到 首选……。
        XCTAssertTrue(p1.text.hasSuffix("。") && p1.text.count >= 2, "expected candidate + 。, got \(p1.text)")
        let expected = String(p1.text.dropLast()) + "……"

        let (c2, container2, p2) = makeTrial()
        for ch in "ni" { container2.keyboardView.onKey?(String(ch)) }
        container2.keyboardView.onKey?("。")
        container2.keyboardView.onSymbolReplace?("…")
        XCTAssertEqual(p2.text, expected)
        XCTAssertTrue(p2.text.hasSuffix("……"))
        withExtendedLifetime(c2) {}
    }

}
