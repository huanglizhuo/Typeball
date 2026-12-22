import XCTest

/// 控制器接线：自动大写、空格回字母页、中文符号、网址/邮箱输入框。
final class ControllerTests: XCTestCase {
    private let buffer = TextBuffer()
    private let container = TypistKeyboardContainerView()
    private var controller: TypistKeyboardController!

    private func start(_ text: String = "", type: UIKeyboardType = .default,
                       language: InputLanguage = .english) {
        let settings = KeyboardSettings()
        settings.language = language
        settings.animatesCompletions = false
        settings.automaticWordSpace = true
        buffer.text = text
        buffer.keyboardType = type
        PinyinEngineTests.engine?.reset()
        controller = TypistKeyboardController(pinyin: { PinyinEngineTests.engine })
        controller.attach(container: container, proxy: buffer)
    }

    override func tearDown() {
        for key in ["clothtype.language", "clothtype.animateCompletions", "clothtype.automaticWordSpace"] {
            UserDefaults.standard.removeObject(forKey: key)
            UserDefaults.standard.removeObject(forKey: key + ".changedAt")
        }
        super.tearDown()
    }

    private var shift: ShiftState { controller.engine.shift }
    private var page: KeyboardPage { controller.engine.page }
    private var words: [String] { controller.candidateItems.map(\.word) }

    private func press(_ keys: String...) {
        for key in keys { controller.handleKey(key) }
    }

    /// 宿主对同一状态重复回调。
    private func hostCallbacks() {
        for _ in 0..<3 { controller.textDidChange() }
    }

    func testCancelledAutoShiftStaysOffSoIPhoneCanStartASentence() {
        start()
        XCTAssertEqual(shift, .oneShot)
        press("shift")
        XCTAssertEqual(shift, .off)
        hostCallbacks()
        XCTAssertEqual(shift, .off)
        press("i")
        hostCallbacks()
        press("shift", "p", "h", "o", "n", "e")
        XCTAssertEqual(buffer.text, "iPhone")
    }

    func testStaleCallbackDoesNotCapitaliseTheSecondLetter() {
        start()
        buffer.staleContext = ""  // 宿主迟迟没有跟上插入。
        press("h")
        controller.textDidChange()
        XCTAssertEqual(shift, .off)
        press("i")
        buffer.staleContext = nil
        controller.textDidChange()
        XCTAssertEqual(buffer.text, "Hi")
        XCTAssertEqual(shift, .off)
    }

    func testAllCharactersKeepsEveryLetterUpperCaseWhateverTheContext() {
        buffer.autocapitalizationType = .allCharacters
        for withholds in [false, true] {
            buffer.withholdsContext = withholds
            buffer.staleContext = withholds ? nil : "" // 迟到的宿主。
            start()
            press("a", "b")
            hostCallbacks()
            press("c", "shift")
            XCTAssertEqual(shift, .off)
            hostCallbacks()
            XCTAssertEqual(shift, .off)
            press("d", "e", "f")
            XCTAssertEqual(buffer.text, "ABCdEF")
        }
    }

    func testAutoShiftFollowsSentenceStarts() {
        start()
        press("h", "i")
        XCTAssertEqual(buffer.text, "Hi")
        XCTAssertEqual(shift, .off)
        press(".", "space")
        XCTAssertEqual(shift, .oneShot)
        press("delete", "delete", "delete", "delete")
        XCTAssertEqual(buffer.text, "")
        XCTAssertEqual(shift, .oneShot, "退回开头重新点亮")
        press("return")
        XCTAssertEqual(shift, .oneShot)
    }

    func testCaretMovesClearOnlyTheAutomaticShift() {
        start()
        buffer.text = "abc"
        controller.textDidChange()
        XCTAssertEqual(shift, .off)
        press("shift")
        buffer.text = "ab"
        controller.textDidChange()
        XCTAssertEqual(shift, .oneShot, "手动 Shift 不受光标影响")
    }

    func testDoubleTapLocksFromTheAutomaticShift() {
        start()
        press("shift", "shift")
        XCTAssertEqual(shift, .locked)
        press("a", "b")
        XCTAssertEqual(buffer.text, "AB")
    }

    func testNoAutoShiftWithoutContextOrCapitalizationOrInChinese() {
        buffer.withholdsContext = true
        start()
        XCTAssertEqual(shift, .off)
        buffer.withholdsContext = false
        buffer.autocapitalizationType = .none
        start()
        XCTAssertEqual(shift, .off)
        buffer.autocapitalizationType = .sentences
        start(language: .chinese)
        XCTAssertEqual(shift, .off)
    }

    func testSpaceReturnsToLettersFromBothPages() {
        start("a")
        press("numbers", "1", "space")
        XCTAssertEqual(page, .letters)
        press("numbers", "symbols", "space")
        XCTAssertEqual(page, .letters)
        press("numbers", "return")
        XCTAssertEqual(page, .numbers)
    }

    func testSpaceStaysOnNumberFields() {
        start(type: .numberPad)
        press("1", "space")
        XCTAssertEqual(page, .numbers)
    }

    func testEllipsisAndDashInChineseButNotEnglish() {
        start("好", language: .chinese)
        press("numbers", "symbols", "^", "_")
        XCTAssertEqual(buffer.text, "好……——")
        start("a")
        press("numbers", "symbols", "^", "_")
        XCTAssertEqual(buffer.text, "a^_")
    }

    func testSpaceOnTheNumberPageCommitsTheCompositionAndReturns() {
        start(language: .chinese)
        press("n", "i", "numbers", "space")
        XCTAssertEqual(buffer.text, "你")
        XCTAssertEqual(page, .letters)
    }

    func testSymbolCommitsTheCompositionFirst() {
        for (key, symbol) in [("^", "……"), ("_", "——")] {
            start(language: .chinese)
            press("n", "i", "numbers", "symbols", key)
            XCTAssertEqual(buffer.text, "你" + symbol)
        }
    }

    func testAddressFieldsOfferShortcutsAndNoSentenceHelp() {
        for (type, first) in [(UIKeyboardType.emailAddress, "@"), (.URL, "/")] {
            start(type: type)
            XCTAssertEqual(words, [first, ".", ".com"])
            XCTAssertEqual(shift, .off)
            press("a")
            controller.selectCandidate(at: 0)
            buffer.text = "a"
            press("space", "space")
            XCTAssertEqual(buffer.text, "a  ", "不替换成句号")
            buffer.text = "a"
            controller.textDidChange()
            press("numbers")
            XCTAssertEqual(words, [first, ".", ".com"])
            controller.selectCandidate(at: 2)
            XCTAssertEqual(buffer.text, "a.com", "原样插入，不带空格")
            XCTAssertEqual(page, .numbers)
        }
    }

    func testAddressCompletionAddsNoSpace() {
        for type in [UIKeyboardType.emailAddress, .URL] {
            start("pock", type: type)
            let deadline = Date().addingTimeInterval(10)
            while !words.contains("pocket"), Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            }
            guard let index = words.firstIndex(of: "pocket") else { return XCTFail("没有补全：\(words)") }
            controller.selectCandidate(at: index)
            XCTAssertEqual(buffer.text, "pocket")
        }
    }
}
