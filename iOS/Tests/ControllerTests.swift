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

    func testReturnFaceMatchesDeclaredTypeAndUpdatesOnFieldChange() {
        let cases: [(UIReturnKeyType, String)] = [
            (.default, "⏎"), (.go, "前往"), (.search, "搜索"), (.google, "搜索"), (.yahoo, "搜索"),
            (.send, "发送"), (.next, "下一项"), (.done, "完成"), (.join, "加入"), (.route, "路线"),
            (.continue, "继续"), (.emergencyCall, "呼叫"),
        ]
        func returnElementLabel() -> String? {
            container.keyboardView.accessibilityElements?
                .compactMap { $0 as? UIAccessibilityElement }
                .first { $0.accessibilityIdentifier == "mechanical.key.return" }?.accessibilityLabel
        }
        start()
        for (type, face) in cases {
            buffer.returnKeyType = type
            controller.textDidChange()
            XCTAssertEqual(TypistKeyboardController.returnFace(for: type), face)
            if face != "⏎" {
                XCTAssertEqual(returnElementLabel(), face)
                XCTAssertTrue(hasLabelText(face, in: container.keyboardView), "键帽画出中文铭文 \(face)")
            }
            // 组词中按回车仍上屏拼音字母，与键面作用无关。
            if type == .send {
                start("", language: .chinese)
                buffer.returnKeyType = .send
                controller.textDidChange()
                press("n", "i", "h", "a", "o")
                press("return")
                XCTAssertEqual(buffer.text, "nihao", "R12.3 组词中回车仍上屏字母")
            }
        }
        // 同为 .default keyboardType 的两个框只改 returnKeyType 也立即更新。
        buffer.returnKeyType = .send
        controller.textDidChange()
        XCTAssertEqual(returnElementLabel(), "发送")
        buffer.returnKeyType = .go
        controller.textDidChange()
        XCTAssertEqual(returnElementLabel(), "前往")
        buffer.returnKeyType = .default
        controller.textDidChange()
        XCTAssertEqual(returnElementLabel(), "换行")
    }

    private func hasLabelText(_ text: String, in view: UIView) -> Bool {
        if let label = view as? UILabel, label.text == text, !label.isHidden { return true }
        return view.subviews.contains { hasLabelText(text, in: $0) }
    }

    func testLongDeleteEnglishChineseMixedNewlineEmojiAndNoContext() {
        start("hello world again")
        controller.handleDeleteRepeat(heldFor: 0.5)
        XCTAssertEqual(buffer.text, "hello world agai", "前 1 秒逐字删除")
        controller.handleDeleteRepeat(heldFor: 1.1)
        XCTAssertEqual(buffer.text, "hello world ")
        controller.handleDeleteRepeat(heldFor: 1.2)
        XCTAssertEqual(buffer.text, "hello ")
        controller.handleDeleteRepeat(heldFor: 1.3)
        XCTAssertEqual(buffer.text, "")

        start("abc def\nxyz", language: .english)
        controller.handleDeleteRepeat(heldFor: 1.1)
        XCTAssertEqual(buffer.text, "abc def\n", "词删不跨过换行")
        controller.handleDeleteRepeat(heldFor: 1.2)
        XCTAssertEqual(buffer.text, "abc def", "下一拍才单独删换行")
        XCTAssertEqual(TypistKeyboardController.deleteStepLength(contextBefore: "第一行\n", heldFor: 1.2), 1)

        let chinese = "今天天气很好我们一起去公园散步然后回家吃饭"
        start(chinese, language: .chinese)
        controller.handleDeleteRepeat(heldFor: 1.2)
        XCTAssertTrue(chinese.hasPrefix(buffer.text) && buffer.text.count < chinese.count && !buffer.text.isEmpty)

        start("hello世界", language: .chinese)
        controller.handleDeleteRepeat(heldFor: 1.2)
        XCTAssertTrue("hello世界".hasPrefix(buffer.text) && buffer.text.count < "hello世界".count)

        for suffix in ["🙂", "👨‍👩‍👧"] {
            start("hello" + suffix)
            controller.handleDeleteRepeat(heldFor: 1.5)
            XCTAssertEqual(buffer.text, "hello", "emoji 按一个整体删除")
        }

        buffer.withholdsContext = true
        start("abcdef")
        buffer.withholdsContext = true
        controller.handleDeleteRepeat(heldFor: 2.0)
        XCTAssertEqual(buffer.text, "abcde", "无上下文时一次只删一个字符")
    }

    func testLongDeleteRemovesAllTrailingSpacesWithOrWithoutNewline() {
        XCTAssertEqual(TypistKeyboardController.deleteStepLength(contextBefore: "   ", heldFor: 1.0), 3)
        XCTAssertEqual(TypistKeyboardController.deleteStepLength(contextBefore: "行\n   ", heldFor: 1.2), 3)
        start("   ", language: .english)
        controller.handleDeleteRepeat(heldFor: 1.0)
        XCTAssertEqual(buffer.text, "")
        start("行\n   ", language: .english)
        controller.handleDeleteRepeat(heldFor: 1.2)
        XCTAssertEqual(buffer.text, "行\n")
    }

    func testLongDeleteStaleContextFallsBackToOneCharacter() {
        start("hello world again")
        buffer.staleContext = "hello world again"
        controller.handleDeleteRepeat(heldFor: 1.1)
        XCTAssertEqual(buffer.text, "hello world ", "第一拍按词删")
        controller.handleDeleteRepeat(heldFor: 1.2)
        XCTAssertEqual(buffer.text, "hello world", "上下文未跟上时退回一次删一字（删掉行尾空格）")
    }

    func testLongDeleteEmptyReportedContextStillDeletesOneAndDoesNotVibrateEmpty() {
        XCTAssertEqual(TypistKeyboardController.deleteStepLength(contextBefore: "", heldFor: 1.2), 1)
        start("ab cd")
        var hapticCount = 0
        controller.hapticFeedback = { hapticCount += 1 }
        controller.handleDeleteRepeat(heldFor: 1.1)
        XCTAssertEqual(buffer.text, "ab ", "先按词删掉 cd")
        hapticCount = 0
        // 宿主在连删中误报光标前为 ""（例如段落开头其实还有文字）。
        buffer.staleContext = ""
        controller.handleDeleteRepeat(heldFor: 1.2)
        XCTAssertEqual(buffer.text, "ab", "上下文报空时仍按一次一字删除，不能停住")
        XCTAssertEqual(hapticCount, 0, "报告上下文为空时不震（没能确认删到了东西）")

        // 纯空字段长按也不崩、不多震。
        buffer.staleContext = nil
        start("")
        var emptyHaptics = 0
        controller.hapticFeedback = { emptyHaptics += 1 }
        controller.handleDeleteRepeat(heldFor: 1.5)
        XCTAssertEqual(emptyHaptics, 0)
    }

    // MARK: - R33 删到东西字球才动

    private func ballCalls(_ body: () -> Void) -> [String?] {
        var calls: [String?] = []
        container.keyboardView.onBackspace = { calls.append($0) }
        body()
        container.keyboardView.onBackspace = nil
        return calls
    }

    private func hold() {
        for held in [0.42, 0.5, 0.59] { controller.handleDeleteRepeat(heldFor: held) }
    }

    func testBallStaysOnAnEmptyField() {
        start("")
        XCTAssertEqual(ballCalls { press("delete"); hold() }, [])
    }

    func testBallMovesOnEveryStepWhenContextIsUnknown() {
        start("")
        buffer.withholdsContext = true
        XCTAssertEqual(ballCalls { press("delete"); hold() }.count, 4, "选区与拿不到上下文都是 nil")
    }

    func testBallMovesOnceForTheLastCharacter() {
        start("a")
        XCTAssertEqual(ballCalls { hold() }, [""])
    }

    func testBallAimsAtTheRemainingPinyin() {
        start("正", language: .chinese)
        press("w", "o")
        XCTAssertEqual(ballCalls { press("delete"); press("delete") }, ["w", "正"])
        start("", language: .chinese)
        press("w", "o")
        XCTAssertEqual(ballCalls { hold(); controller.textDidChange() }, ["w", ""])
        XCTAssertEqual(ballCalls { container.keyboardView.onKeyContact?("delete"); hold() }, [])
    }

    func testNewDeleteHoldResetsStopStateByContactNotHeldTime() {
        start("正文", language: .chinese)
        controller.setSoundEnabled(false)
        press("n")
        controller.handleDeleteRepeat(heldFor: 0.4201)
        XCTAssertTrue(container.candidateBar.preedit.isEmpty)
        XCTAssertEqual(buffer.text, "正文")
        // 松手后马上再次按下 delete（接触回调），第二拍只晚 0.0004 秒。
        container.keyboardView.onKeyContact?("delete")
        controller.handleDeleteRepeat(heldFor: 0.4205)
        XCTAssertEqual(buffer.text, "正", "新一次按住不能被上一次删完拼音的停止状态卡住")
    }

    func testLongDeleteWhileComposingStopsPermanentlyOncePinyinUsedUp() {
        start("正文", language: .chinese)
        press("n", "i", "n", "g")
        XCTAssertFalse(container.candidateBar.preedit.isEmpty)
        var haptics = 0
        controller.hapticFeedback = { haptics += 1 }
        for (index, held) in [0.5, 0.6, 0.7, 1.1, 1.3, 1.8].enumerated() {
            controller.handleDeleteRepeat(heldFor: held)
            if index == 1 {
                XCTAssertEqual(container.candidateBar.preedit, "ni")
            }
        }
        XCTAssertTrue(container.candidateBar.preedit.isEmpty, "拼音字母逐个删完")
        XCTAssertEqual(buffer.text, "正文", "删完拼音后同一次长按不再删正文")
        XCTAssertEqual(haptics, 4, "每删一个拼音字母震一次，之后不再震")
    }

    func testImpactDeleteUsingUpPinyinStopsRepeatUntilNextContact() {
        start("正文", language: .chinese)
        XCTAssertTrue(container.keyboardView.confirmsAtImpact)
        press("n")
        XCTAssertEqual(container.candidateBar.preedit, "n")
        container.keyboardView.onKeyContact?("delete")
        controller.handleKey("delete")
        XCTAssertTrue(container.candidateBar.preedit.isEmpty)
        controller.handleDeleteRepeat(heldFor: 0.45)
        controller.handleDeleteRepeat(heldFor: 0.55)
        controller.handleDeleteRepeat(heldFor: 1.2)
        XCTAssertEqual(buffer.text, "正文", "触底删掉最后一个拼音字母后，同一次长按不能再删正文")
        container.keyboardView.onKeyContact?("delete")
        controller.handleDeleteRepeat(heldFor: 0.45)
        XCTAssertEqual(buffer.text, "正", "新一次接触清除停止标记，恢复删除正文")
    }

    func testFiftyChineseCharactersDeletedWithinThreeSeconds() {
        let passage = "今天天气很好我们一起去公园散步然后回家吃饭聊天说话做事晚上看电影听音乐睡觉明天早上再起床继续工作学习锻炼身体保持健康"
        let fifty = String(passage.prefix(50))
        start(fifty, language: .chinese)
        var heldFor = 0.42
        var ticks = 0
        while !buffer.text.isEmpty && ticks < 60 {
            controller.handleDeleteRepeat(heldFor: heldFor)
            heldFor += 0.085
            ticks += 1
        }
        XCTAssertTrue(buffer.text.isEmpty)
        XCTAssertLessThanOrEqual(Double(ticks) * 0.085, 3.0, "50 个汉字连删用时 \(Double(ticks) * 0.085) 秒")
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
