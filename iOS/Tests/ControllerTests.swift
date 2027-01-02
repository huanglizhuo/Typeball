import XCTest

/// 控制器接线：自动大写、空格回字母页、中文符号、网址/邮箱输入框。
final class ControllerTests: XCTestCase {
    private let buffer = TextBuffer()
    private let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 324))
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
        controller = TypistKeyboardController(pinyin: { $3(PinyinEngineTests.engine) })
        controller.attach(container: container, proxy: buffer)
        container.layoutIfNeeded()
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
        // 长按源上屏的 … 与 — 是 printables 里的字符 id，中文下双写、英文下原样。
        XCTAssertTrue(KeyboardLayout.printableIDs.contains("…"))
        XCTAssertTrue(KeyboardLayout.printableIDs.contains("—"))
        start("好", language: .chinese)
        press("…", "—")
        XCTAssertEqual(buffer.text, "好……——")
        // 键面上的 ^ 与 _ 现在就是本字符。
        press("numbers", "_", "symbols", "^")
        XCTAssertEqual(buffer.text, "好……——_^")
        start("a")
        press("…", "—", "numbers", "_", "symbols", "^")
        XCTAssertEqual(buffer.text, "a…—_^")
    }

    func testSpaceOnTheNumberPageCommitsTheCompositionAndReturns() {
        start(language: .chinese)
        press("n", "i", "numbers", "space")
        XCTAssertEqual(buffer.text, "你")
        XCTAssertEqual(page, .letters)
    }

    func testSymbolCommitsTheCompositionFirst() {
        for (key, symbol) in [("…", "……"), ("—", "——"), ("、", "、")] {
            start(language: .chinese)
            press("n", "i", "numbers", key)
            XCTAssertEqual(buffer.text, "你" + symbol, key)
            XCTAssertTrue(container.candidateBar.preedit.isEmpty)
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

    private func startScripted(_ language: InputLanguage) -> ScriptedHostProxy {
        let settings = KeyboardSettings()
        settings.language = language
        settings.animatesCompletions = false
        settings.automaticWordSpace = true
        let proxy = ScriptedHostProxy(text: "")
        controller = TypistKeyboardController(host: .keyboardExtension, settings: settings,
                                              pinyin: { $3(PinyinEngineTests.engine) })
        controller.attach(container: container, proxy: proxy)
        return proxy
    }

    func testSymbolShortcutsFollowLanguageAndInsertPairsInPlace() {
        let proxy = startScripted(.chinese)
        press("numbers")
        XCTAssertEqual(words, ["“”", "《》", "（）"])
        press("symbols")
        XCTAssertEqual(words, ["“”", "《》", "（）"])
        let beforeInserts = proxy.inserts
        controller.selectCandidate(at: 1)
        XCTAssertEqual(proxy.text, "《")
        XCTAssertEqual(proxy.after, "》")
        XCTAssertEqual(proxy.inserts, beforeInserts + 1, "成对符号一次上屏")
        XCTAssertEqual(page, .symbols, "停留在当前页")
        XCTAssertNil(container.candidateBar.undoTitle)

        // 成对插入后接着打中文，字落在两字符之间。
        press("letters", "n", "i", "space")
        XCTAssertEqual(proxy.text, "《你")
        XCTAssertEqual(proxy.after, "》")

        // 未上屏的拼音被快捷项打断：先出首选，再出符号，不留恢复撤销。
        let interruptProxy = startScripted(.chinese)
        press("n", "i", "numbers")
        controller.placeCandidatesForTesting([CandidateItem(word: "《》", deleteCount: 0, insertText: "《》")])
        controller.selectCandidate(at: 0)
        XCTAssertEqual(interruptProxy.text, "你《")
        XCTAssertEqual(interruptProxy.after, "》")
        XCTAssertEqual(container.candidateBar.preedit, "")
        XCTAssertNil(container.candidateBar.undoTitle)

        // 切语言立刻换快捷项；英文成对与单字符都不加空格、不离开当前页。
        press("numbers")
        XCTAssertEqual(words, ["“”", "《》", "（）"])
        press(FunctionKeyID.language)
        XCTAssertEqual(words, ["“”", "—", "…"])
        XCTAssertEqual(page, .numbers)
        controller.selectCandidate(at: 0)
        press("a")
        XCTAssertTrue(interruptProxy.text.hasSuffix("“a"))
        XCTAssertTrue(interruptProxy.after.hasPrefix("”"))
        press("numbers")
        let beforeSingle = interruptProxy.inserts
        controller.selectCandidate(at: 1)
        XCTAssertEqual(interruptProxy.inserts, beforeSingle + 1)
        XCTAssertTrue(interruptProxy.text.hasSuffix("—"))
        XCTAssertEqual(page, .numbers)

        // R41 数字后标点在快捷项插入前 settle 成全角（全角逗号键 id 才参与 R41）。
        let settleProxy = startScripted(.chinese)
        press("numbers", "3", "0", "，")
        XCTAssertEqual(settleProxy.text, "30,")
        XCTAssertEqual(words, ["“”", "《》", "（）"])
        controller.selectCandidate(at: 1)
        XCTAssertEqual(settleProxy.text, "30，《")
        XCTAssertEqual(settleProxy.after, "》")

        // 数字框不给这组快捷项。
        start(type: .numberPad)
        XCTAssertTrue(words.isEmpty)
    }

    func testChinesePunctuationKeysOutputTheirOwnFaces() {
        start("好", language: .chinese)
        press("numbers", "、")
        XCTAssertEqual(buffer.text, "好、")
        XCTAssertEqual(container.keyboardView.rows[2].first { $0.id == "、" }?.label, "、")
        press("symbols", "‘", "’", "\\")
        XCTAssertEqual(buffer.text, "好、‘’\\", "弯引号与反斜杠直出，不再配对或转顿号")
        press("numbers", "“", "”", "：")
        XCTAssertEqual(buffer.text, "好、‘’\\“”：")

        start(language: .chinese)
        press("n", "i", "、")
        XCTAssertEqual(buffer.text, "你、", "顿号打断拼音")
        XCTAssertEqual(container.candidateBar.preedit, "")

        // 中文长按 m 对应数字页的 ？。
        XCTAssertEqual(KeyboardLayout.holdSymbols(language: .chinese)["m"], "？")

        // 英文数字页的直撇号与双引号原样上屏。
        start("a", language: .english)
        press("numbers", "'", "\"")
        XCTAssertEqual(buffer.text, "a'\"")
    }

    func testChineseBottomPunctuationFacesPageLabelsAndSlotThirtyFourAccessibility() {
        start(language: .chinese)
        let bottom = container.keyboardView.rows[3]
        XCTAssertEqual(bottom[0].id, FunctionKeyID.numbers)
        XCTAssertEqual(bottom[0].label, "?123")
        XCTAssertEqual(bottom[4].id, "，")
        XCTAssertEqual(bottom[4].label, "，")
        XCTAssertEqual(bottom[5].id, "。")
        XCTAssertEqual(bottom[5].label, "。")
        XCTAssertEqual(container.keyboardView.rows[0].first { $0.id == "q" }?.label, "q")

        controller.handleKey(FunctionKeyID.shift)
        XCTAssertEqual(container.keyboardView.rows[0].first { $0.id == "q" }?.label, "Q")

        press("numbers")
        XCTAssertEqual(container.keyboardView.rows[3][0].label, "返回", "中文回字母页键面写返回，不写 ABC")
        XCTAssertEqual(container.keyboardView.rows[3].last?.id, "/")
        container.layoutIfNeeded()
        press("symbols")
        container.layoutIfNeeded()
        XCTAssertEqual(container.keyboardView.rows[3].last?.id, "\\")
        let elements = (container.keyboardView.accessibilityElements ?? []).compactMap { $0 as? UIAccessibilityElement }
        func element(_ id: String) -> UIAccessibilityElement? {
            elements.first { $0.accessibilityIdentifier == "mechanical.key.\(id)" }
        }
        XCTAssertNotNil(element("\\"), "符号页槽 34 的反斜杠读屏元素存在")
        XCTAssertEqual(elements.filter { $0.accessibilityIdentifier == "mechanical.key.<" }.count, 1)
        XCTAssertEqual(elements.filter { $0.accessibilityIdentifier == "mechanical.key.>" }.count, 1)
        if let lt = element("<")?.accessibilityFrameInContainerSpace,
           let gt = element(">")?.accessibilityFrameInContainerSpace,
           let space = element(FunctionKeyID.space)?.accessibilityFrameInContainerSpace {
            XCTAssertLessThan(lt.minX, space.minX, "符号页底行逗号位的 < 在空格左侧（视觉顺序）")
            XCTAssertLessThan(space.minX, gt.minX, "符号页底行句号位的 > 在空格右侧")
        } else { XCTFail("缺少符号页底行读屏元素") }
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
        press("n")
        XCTAssertEqual(container.candidateBar.preedit, "n")
        container.keyboardView.onKeyContact?("delete")
        controller.handleKey("delete")
        XCTAssertTrue(container.candidateBar.preedit.isEmpty)
        controller.handleDeleteRepeat(heldFor: 0.45)
        controller.handleDeleteRepeat(heldFor: 0.55)
        controller.handleDeleteRepeat(heldFor: 1.2)
        XCTAssertEqual(buffer.text, "正文", "删掉最后一个拼音字母后，同一次长按不能再删正文")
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

/// R34 字球按敲击计步（仅真实键盘）。
final class BallStepTests: XCTestCase {
    private let buffer = TextBuffer()
    private let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 258))
    private var controller: TypistKeyboardController!
    /// 字球每换一格记一次。
    private var moved: [Int] = []
    private var cell = 0
    private var calls = 0

    // 默认设置写在标准域里：撤销过的词不能留给别的用例。
    override func setUp() { KeyboardSettings().forgetKeptWords() }

    private func start(_ text: String = "", language: InputLanguage = .english,
                       host: TypistKeyboardController.Host = .keyboardExtension, animates: Bool = false) {
        let settings = KeyboardSettings()
        settings.language = language
        settings.animatesCompletions = animates
        settings.automaticWordSpace = true
        buffer.text = text
        PinyinEngineTests.engine?.reset()
        container.keyboardView.onFollowCaret = { [unowned self] fraction in
            calls += 1
            let new = Int((fraction * 18).rounded())
            if new != cell { cell = new; moved.append(new) }
        }
        controller = TypistKeyboardController(host: host, pinyin: { $3(PinyinEngineTests.engine) })
        controller.attach(container: container, proxy: buffer)
        controller.setSoundEnabled(false)
        controller.hapticFeedback = {}
    }

    override func tearDown() {
        TypistKeyboardController.clearProcessSavedCompositionForTesting()
        PinyinEngineTests.engine?.reset()
        KeyboardSettings().forgetKeptWords()
        for key in ["clothtype.language", "clothtype.animateCompletions", "clothtype.automaticWordSpace"] {
            UserDefaults.standard.removeObject(forKey: key)
            UserDefaults.standard.removeObject(forKey: key + ".changedAt")
        }
        super.tearDown()
    }

    private func press(_ keys: String...) { keys.forEach(controller.handleKey) }
    private func type(_ text: String) {
        for character in text { controller.handleKey(character == " " ? "space" : String(character)) }
    }
    private func moves(_ body: () -> Void) -> [Int] {
        moved = []
        body()
        return moved
    }
    private func drag(_ steps: Int) { container.keyboardView.onCursorStep?(steps) }
    private func slide(_ words: Int) {
        container.keyboardView.onWordDelete?(words)
        container.keyboardView.onWordDeleteEnd?(true)
    }

    func testWrapsAfterNineteenAndDeletesBackToEighteen() {
        start()
        type(String(repeating: "a", count: 18))
        XCTAssertEqual(cell, 18)
        XCTAssertEqual(moves { press("a") }, [0])
        XCTAssertEqual(moves { press("delete") }, [18])
    }

    func testDeleteToKnownEmptyAndOnAnEmptyField() {
        start()
        XCTAssertEqual(moves { press("delete"); controller.handleDeleteRepeat(heldFor: 0.5) }, [])
        type("abc")
        buffer.text = "a" // 正文比计数短。
        XCTAssertEqual(moves { press("delete") }, [0])
        type("abc")
        buffer.text = "a"
        XCTAssertEqual(moves { controller.handleDeleteRepeat(heldFor: 0.5) }, [0])
    }

    func testUnknownContextStillCountsTypingAndDeleting() {
        buffer.withholdsContext = true
        start()
        XCTAssertEqual(moves { press("a", "b") }, [1, 2])
        XCTAssertEqual(moves { press("delete", "delete", "delete") }, [1, 0, 18])
        XCTAssertEqual(moves { controller.handleDeleteRepeat(heldFor: 0.5) }, [17])
    }

    func testTruncatedOrStaleContextDoesNotMoveTheBall() {
        start()
        buffer.staleContext = "" // 迟到的 ""。
        press("h")
        XCTAssertEqual(cell, 1)
        XCTAssertEqual(moves { controller.textDidChange() }, [])
        buffer.staleContext = nil
        type("ello")
        XCTAssertEqual(cell, 5)
        buffer.staleContext = "o" // 只给末尾一段。
        XCTAssertEqual(moves { controller.textDidChange() }, [])
        XCTAssertEqual(moves { press("a") }, [6])
    }

    func testHostEmptyingTheFieldReturnsTheBallButOtherChangesDoNot() {
        start()
        type("hello")
        buffer.text = "he"
        XCTAssertEqual(moves { controller.textDidChange() }, [], "点到别处")
        buffer.text = "autofilled text"
        XCTAssertEqual(moves { controller.textDidChange() }, [])
        buffer.text = ""
        buffer.contextAfter = "autofilled text"
        XCTAssertEqual(moves { controller.textDidChange() }, [], "点到开头")
        buffer.contextAfter = nil
        buffer.text = "x"
        controller.textDidChange()
        buffer.text = ""
        XCTAssertEqual(moves { controller.textDidChange() }, [0], "发出消息")
    }

    func testHostRemovingASelectionReturnsTheBall() {
        start()
        type("abc")
        buffer.withholdsContext = true // 全选。
        controller.textDidChange()
        buffer.withholdsContext = false
        buffer.text = "" // 剪切。
        XCTAssertEqual(moves { controller.textDidChange() }, [0])
    }

    func testLateEmptyAfterTypingOverASelectionDoesNotReturnTheBall() {
        for (language, keys) in [(InputLanguage.english, ["x"]), (.chinese, [","])] {
            start(language: language)
            type("abc")
            if language == .chinese { press("space") }
            buffer.withholdsContext = true
            controller.textDidChange()
            keys.forEach { press($0) }
            buffer.withholdsContext = false
            buffer.staleContext = ""
            XCTAssertEqual(moves { controller.textDidChange() }, [])
            XCTAssertEqual(cell, 4)
            buffer.staleContext = nil
            cell = 0
        }
    }

    func testHostEmptyingTheFieldDuringACompositionReturnsTheBall() {
        start("好", language: .chinese)
        type("ni")
        buffer.text = ""
        XCTAssertEqual(moves { controller.textDidChange() }, [0])
    }

    func testCompositionInAnEmptyFieldStaysWhenEmptyIsReportedAgain() {
        start(language: .chinese)
        type("ni")
        XCTAssertEqual(moves { controller.textDidChange() }, [])
        XCTAssertEqual(cell, 2)
        XCTAssertEqual(moves { press("delete") }, [1], "组合还在")
    }

    func testFieldChangeAndReappearanceReturnTheBall() {
        buffer.documentID = UUID()
        start()
        type("abc")
        XCTAssertEqual(moves { controller.textDidChange() }, [])
        buffer.documentID = nil // 切换瞬间。
        XCTAssertEqual(moves { controller.textDidChange() }, [])
        buffer.documentID = UUID()
        XCTAssertEqual(moves { controller.textDidChange() }, [0])
        type("abc")
        buffer.keyboardType = .URL
        XCTAssertEqual(moves { controller.textDidChange() }, [0])
        type("abc")
        XCTAssertEqual(moves { controller.synchronizeField(force: true) }, [0])
    }

    func testReturnAsNewlineAndAsAction() {
        for type in [UIReturnKeyType.default, .send] {
            buffer.returnKeyType = type
            start()
            self.type("abc")
            XCTAssertEqual(moves { press("return") }, [0])
        }
    }

    func testPasteCountsCharactersAndRestartsAtNewlines() {
        start()
        XCTAssertEqual(moves { controller.pasteOffered(String(repeating: "字", count: 25), sensitive: true) }, [6])
        XCTAssertEqual(moves { controller.pasteOffered("一\n二三\n四五六七", sensitive: true) }, [4])
        XCTAssertEqual(moves { controller.restoreCandidate() }, [14], "撤销按删掉的字数退回")
    }

    func testSuggestionCommitsAtOnceAndMovesOnce() {
        for animates in [false, true] {
            start(animates: animates)
            cell = 0
            XCTAssertEqual(words, ["I’m", "I", "The"])
            moved = []
            controller.selectCandidate(at: 2)
            XCTAssertEqual(buffer.text, "The ", "回调结束即读到完整单词")
            XCTAssertEqual(moved, [4], "候选上屏只按净位移走一次")
        }
    }

    func testDemoStillTypesSuggestionKeyByKey() {
        start(host: .inAppDemo, animates: true)
        cell = 0
        moved = []
        controller.selectCandidate(at: 2)
        XCTAssertEqual(buffer.text, "The ")
    }
    private var words: [String] { controller.candidateItems.map(\.word) }

    func testCorrectionAndItsUndoAreOneMovementEach() {
        start()
        type("teh")
        XCTAssertEqual(moves { press("space") }, [4])
        XCTAssertEqual(buffer.text, "The ")
        XCTAssertEqual(moves { press("delete") }, [3])
        XCTAssertEqual(buffer.text, "Teh")
        type(" x")
        XCTAssertEqual(moves { press("space") }, [6])
        KeyboardSettings().forgetKeptWords() // R37 撤销过的词不再纠。
        start()
        type("teh ")
        XCTAssertEqual(moves { controller.restoreCandidate() }, [3], "按钮撤销")
    }

    func testPinyinCountsLettersAndNotCommits() {
        start(language: .chinese)
        XCTAssertEqual(moves { type("nihao") }, [1, 2, 3, 4, 5])
        XCTAssertEqual(moves { press("delete") }, [4])
        XCTAssertEqual(moves { controller.handleDeleteRepeat(heldFor: 0.5) }, [3])
        XCTAssertEqual(moves { press("space") }, [])
        type("ni")
        XCTAssertEqual(moves { container.onPinyinCandidate?(0) }, [])
        type("ni")
        XCTAssertEqual(moves { press("return") }, [], "回车只上屏字母")
        type("ni")
        let before = cell
        XCTAssertEqual(moves { press("language") }, [])
        press("language")
        type("ni")
        XCTAssertEqual(moves { press(",") }, [before + 3], "标点上屏拼音只计标点")
        XCTAssertEqual(moves { press("…") }, [before + 5], "…… 是两个字")
        XCTAssertEqual(moves { press("return") }, [0])
    }

    func testSlideDeleteOfWordsAndOfAComposition() {
        start()
        type("ab cd ef")
        XCTAssertEqual(moves { slide(2) }, [3])
        XCTAssertEqual(moves { controller.restoreCandidate() }, [8])
        XCTAssertEqual(moves { slide(9) }, [0])
        start("正文", language: .chinese)
        cell = 0
        type("ni")
        XCTAssertEqual(moves { slide(1) }, [0])
        XCTAssertEqual(buffer.text, "正文")
    }

    func testSpaceDragMovesTheBallAndStopsAtTheStart() {
        start()
        type("abcdef")
        buffer.contextAfter = ""
        buffer.onMove = { [unowned self] steps in
            var all = buffer.text + (buffer.contextAfter ?? "")
            let caret = max(0, min(all.count, buffer.text.count + steps))
            buffer.text = String(all.prefix(caret))
            all.removeFirst(caret)
            buffer.contextAfter = all
        }
        XCTAssertEqual(moves { drag(-2) }, [4])
        XCTAssertEqual(moves { drag(5) }, [6], "只计还有的两个字")
        XCTAssertEqual(moves { drag(-9) }, [0])
        drag(9)
        buffer.contextAfter = nil // 文末。
        XCTAssertEqual(moves { drag(3) }, [])
        drag(-9)
        buffer.onMove = nil
        buffer.withholdsContext = true
        buffer.contextAfter = nil
        XCTAssertEqual(moves { drag(-1) }, [18])
        XCTAssertEqual(moves { drag(3) }, [2])
    }

    func testRestoredPinyinCountsItsLetters() {
        buffer.documentID = UUID()
        start("开头", language: .chinese)
        type("nihao")
        controller.keyboardWillDisappear()
        controller.synchronizeField(force: true)
        XCTAssertEqual(cell, 0)
        XCTAssertEqual(moves { controller.keyboardWillAppear() }, [5])
    }

    func testTrialPageNeverGetsCallsFromTheController() {
        start(host: .inAppDemo)
        type("teh ")
        press("delete", "return")
        controller.handleDeleteRepeat(heldFor: 0.5)
        controller.pasteOffered("abc", sensitive: true)
        drag(-1)
        controller.textDidChange()
        controller.synchronizeField(force: true)
        XCTAssertEqual(calls, 0)
    }
}

/// R62 移动光标迟一步生效的宿主：测试送达时才改前后文字并回报。
final class LateHost: TypistTextProxy {
    var before: String?
    var after: String?
    var text: String { before ?? "" }
    var autocapitalizationType: UITextAutocapitalizationType = .none
    var keyboardType: UIKeyboardType = .default
    var returnKeyType: UIReturnKeyType = .default
    var autocorrectionType: UITextAutocorrectionType = .no
    var documentID: UUID?
    var secure = false
    var isSecureTextEntry: Bool { secure }
    var contextBefore: String? { before }
    var contextAfter: String? { after }
    var hasSelection = false
    private(set) var moves: [Int] = []

    init(_ before: String?, _ after: String? = nil) { (self.before, self.after) = (before, after) }
    /// true：删和插也要等 land() 才到文档。
    var late = false
    private var queued: [() -> Void] = []
    private(set) var deletes = 0
    /// 按顺序记下到达宿主的移动与编辑。
    var log: [String] = []
    private func edit(_ change: @escaping () -> Void) { if late { queued.append(change) } else { change() } }
    func land() { queued.forEach { $0() }; queued = [] }
    func discardQueued() { queued = [] }
    func insertText(_ text: String) { log.append("insert \(text)"); edit { [unowned self] in before = (before ?? "") + text } }
    func deleteBackward() {
        deletes += 1
        log.append("delete")
        edit { [unowned self] in if before?.isEmpty == false { before?.removeLast() } }
    }
    func moveCursor(by steps: Int) { moves.append(steps); log.append("move \(steps)") }
}

final class BallDragTests: XCTestCase {
    private let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 258))
    private let ticker = ManualTicker()
    private var controller: TypistKeyboardController!
    private var host: LateHost!
    /// 字球被指向的文字，一次一条。
    private var shown: [String?] = []
    private var now: TimeInterval = 0

    override func tearDown() {
        for key in ["clothtype.language", "clothtype.language.changedAt"] { UserDefaults.standard.removeObject(forKey: key) }
        super.tearDown()
    }

    private func start(_ before: String?, _ after: String? = nil, capitalizing: Bool = false,
                       language: InputLanguage = .english, kind: TypistKeyboardController.Host = .keyboardExtension) {
        KeyboardSettings().language = language
        host = LateHost(before, after)
        if capitalizing { host.autocapitalizationType = .sentences }
        controller = TypistKeyboardController(host: kind, pinyin: { $3(PinyinEngineTests.engine) })
        controller.completionTicker = ticker.factory
        controller.nowProvider = { [unowned self] in now }
        controller.attach(container: container, proxy: host)
        controller.setSoundEnabled(false)
        controller.hapticFeedback = {}
        container.keyboardView.onCursorCharacter = { [unowned self] in shown.append($0) }
    }

    private var view: MechanicalKeyboardView { container.keyboardView }
    private func grab() { view.onCursorMode?(true) }
    private func lift() { view.onCursorMode?(false) }
    private func step(_ steps: Int) { view.onCursorStep?(steps) }
    private func report(_ before: String?, _ after: String? = nil) {
        (host.before, host.after) = (before, after)
        controller.textDidChange()
    }
    private func rest() { ticker.advance(to: ticker.now + 0.15) }

    // MARK: 双击字球删除（R63）

    private func begin() { view.onEraseMode?(true) }
    private func end() { view.onEraseMode?(false) }
    private func erase(_ steps: Int) { view.onEraseStep?(steps) }
    /// R68 手指停在滑轨端点外已走完第一步，之后又停了 heldFor 秒。
    private func hold(_ direction: Int, _ heldFor: TimeInterval) { view.onEraseHold?(direction, heldFor) }
    private var undoTitle: String? { container.candidateBar.undoTitle }
    private var barTexts: [String] {
        container.candidateBar.subviews.compactMap { $0 as? UILabel }.filter { !$0.isHidden }.compactMap(\.text)
    }
    private func restoreTitle(_ text: String) -> String { String(localized: "恢复 \(text)") }
    private var eraseHint: String { String(localized: "左滑删除 · 右滑恢复") }

    func testEraseLeftAndPutBackRightThenOneUndo() {
        start("hello")
        var taps = 0
        controller.hapticFeedback = { taps += 1 }
        begin()
        XCTAssertEqual(barTexts, [eraseHint])
        erase(-3)
        XCTAssertEqual(host.text, "he")
        erase(1)
        XCTAssertEqual(host.text, "hel")
        XCTAssertEqual(barTexts, ["⌫  2"])
        XCTAssertEqual(taps, 5, "进入一次、每字一次")
        erase(-2)
        erase(1)
        XCTAssertEqual(host.text, "he")
        XCTAssertEqual(shown.last, "he", "字球指向新的光标前字")
        end()
        XCTAssertEqual(undoTitle, restoreTitle("llo"))
        controller.restoreCandidate()
        XCTAssertEqual(host.text, "hello")
    }

    func testEraseStopsAtTheStartAndPutBackRunsOut() {
        start("ab")
        var taps = 0
        controller.hapticFeedback = { taps += 1 }
        begin()
        erase(-5)
        XCTAssertEqual(host.deletes, 2)
        erase(5)
        XCTAssertEqual(host.text, "ab")
        XCTAssertEqual(taps, 5)
        end()
        XCTAssertNil(undoTitle, "全放回了就没有可撤销的")
    }

    func testOnlyADoubleTapIsNotAnEdit() {
        start("ab")
        controller.pasteOffered("cd", sensitive: true)
        let paste = undoTitle
        XCTAssertNotNil(paste)
        begin()
        end()
        XCTAssertEqual(undoTitle, paste)
    }

    func testEraseAgainstALateHostAndALateReport() {
        start("hello")
        host.late = true
        begin()
        erase(-3)
        XCTAssertEqual(shown.last, "he")
        host.before = "hell" // 迟到的中间状态。
        controller.textDidChange()
        XCTAssertEqual(shown.last, "he")
        erase(3)
        XCTAssertEqual(shown.last, "hello")
        host.before = "hello"
        host.land()
        XCTAssertEqual(host.text, "hello")
    }

    func testTheRecordRunsOutInATruncatedContextAndGoesOnAfterTheSettle() {
        start("cd")
        host.late = true
        begin()
        erase(-3)
        XCTAssertEqual(host.deletes, 2, "记录里没有的字不删")
        host.land()
        host.before = "ab" // 系统窗口之外还有字。
        rest()
        erase(-1)
        XCTAssertEqual(host.deletes, 3)
        host.land()
        erase(3)
        host.land()
        XCTAssertEqual(host.text, "abcd")
    }

    func testAnAppEditSwitchesToTheRealValue() {
        start("hello")
        host.late = true
        begin()
        erase(-2)
        host.discardQueued()
        host.before = "xyz"
        controller.textDidChange()
        XCTAssertEqual(shown.last, "xyz")
        erase(1)
        host.land()
        XCTAssertEqual(host.text, "xyz", "应用改过字就没有可放回的")
        erase(-1)
        host.land()
        XCTAssertEqual(host.text, "xy")
    }

    func testUndoWaitsForTheHostAndRestoresEveryCharacter() {
        let text = "a中\n👨‍👩‍👧b"
        start(text)
        host.late = true
        begin()
        erase(-4)
        end()
        XCTAssertNil(undoTitle)
        host.land()
        rest()
        XCTAssertEqual(host.text, "a")
        XCTAssertEqual(undoTitle, restoreTitle("中⏎👨‍👩‍👧b"))
        host.late = false
        controller.restoreCandidate()
        XCTAssertEqual(host.text, text)
    }

    func testNoUndoWhenTheHostNeverAgrees() {
        start("hello")
        host.late = true
        begin()
        erase(-2)
        end()
        now = 1.1
        rest()
        XCTAssertNil(undoTitle)
        host.land()
        controller.textDidChange()
        XCTAssertNil(undoTitle)
    }

    func testASecureFieldShowsNeitherUndoNorText() {
        start("secret")
        host.secure = true
        begin()
        erase(-2)
        XCTAssertEqual(barTexts, [eraseHint])
        erase(1)
        XCTAssertEqual(host.text, "secre")
        end()
        XCTAssertNil(undoTitle)
        XCTAssertEqual(shown.compactMap { $0 }, [])
    }

    func testWithoutContextEachStepIsABackspaceThatCannotBePutBack() {
        start(nil)
        begin()
        erase(-2)
        erase(2)
        end()
        XCTAssertEqual(host.deletes, 2)
        XCTAssertNil(host.before)
        XCTAssertNil(undoTitle)
    }

    func testASelectionMadeMidDragIsDeletedAsABackspace() {
        start("abc")
        begin()
        erase(-1)
        (host.before, host.hasSelection) = (nil, true)
        erase(-1)
        erase(2)
        end()
        XCTAssertEqual(host.deletes, 2)
        XCTAssertNil(host.before)
        XCTAssertNil(undoTitle)
    }

    func testAfterASelectionTheSettledContextIsRecorded() {
        start(nil)
        host.hasSelection = true
        begin()
        erase(-1)
        (host.before, host.hasSelection) = ("hello world", false)
        rest()
        erase(-2)
        erase(1)
        XCTAssertEqual(host.text, "hello worl")
        end()
        XCTAssertEqual(undoTitle, restoreTitle("d"))
    }

    func testAReleaseAfterASelectionWaitsForTheHost() {
        start(nil)
        host.hasSelection = true
        begin()
        erase(-1)
        end()
        controller.textDidChange() // 还是选区：不接手。
        (host.before, host.hasSelection) = ("ab", false)
        rest()
        XCTAssertEqual(shown.last, "ab")
        XCTAssertNil(undoTitle)
    }

    func testALateValueStopsBeingLateAfterOneSecond() {
        start("helpo") // 记录与迟到的值末字不同，末字相同时字球不变、不上报
        host.late = true
        begin()
        erase(-2)
        end()
        host.before = "help"
        rest()
        now = 1.1
        rest()
        XCTAssertEqual(shown.last, "help")
        XCTAssertNil(undoTitle)
    }

    func testAParagraphStartKeepsTheRecord() {
        start("ab\ncd")
        begin()
        erase(-2)
        host.before = ""
        controller.textDidChange()
        erase(-1)
        XCTAssertEqual(host.deletes, 3)
        erase(3)
        XCTAssertEqual(host.text, "\ncd")
    }

    func testAnUnconfirmedStartAllowsOneBackspaceOnly() {
        start("x")
        begin()
        erase(-1)
        host.before = nil
        rest()
        erase(-1)
        rest()
        erase(-3)
        XCTAssertEqual(host.deletes, 2)
    }

    func testPinyinIsErasedAndPutBackWithoutTouchingTheText() {
        start("前", language: .chinese)
        controller.handleKey("n")
        controller.handleKey("i")
        let typed = container.candidateBar.preedit
        XCTAssertFalse(typed.isEmpty)
        begin()
        erase(-5)
        XCTAssertEqual(container.candidateBar.preedit, "")
        XCTAssertEqual(host.deletes, 0)
        erase(5)
        XCTAssertEqual(container.candidateBar.preedit, typed)
        end()
        XCTAssertEqual(host.text, "前")
        XCTAssertNil(undoTitle)
    }

    func testEachStepShowsTheNewCharacterThoughTheHostIsStale() {
        start("abcd")
        grab()
        step(-1); step(-1); step(1)
        XCTAssertEqual(shown, ["abc", "ab", "abc"])
        // R67：第一步立即发；后两步在合并窗口内相抵，到点也不再发。
        XCTAssertEqual(host.moves, [-1])
        ticker.advance(to: TypistKeyboardController.cursorSendInterval)
        XCTAssertEqual(host.moves, [-1])
    }

    func testALateReportMidDragKeepsTheCharacter() {
        start("abcd")
        grab()
        step(-1); step(-1)
        report("abc", "d")
        XCTAssertEqual(shown, ["abc", "ab"])
    }

    func testAfterReleaseTheHostValueWins() {
        start("abcd")
        grab()
        step(-1)
        lift()
        host.before = "a"
        rest()
        XCTAssertEqual(shown, ["abc", "a"])
        now = 0.5
        report("")
        XCTAssertEqual(shown, ["abc", "a", ""], "松手后 1 s 内的回报再校准")
        now = 2
        report("xyz")
        XCTAssertEqual(shown.count, 3, "以后的回报不转字球")
    }

    func testAReportAfterAStaleSettleIsTakenThoughTheFingerRests() {
        start("abcd")
        grab()
        step(-1)
        rest() // 系统还没跟上。
        report("ab", "cd")
        XCTAssertEqual(shown.last, "ab")
    }

    func testAReportBeforeTheFirstStepOnlyRefreshesTheRecord() {
        start("abcd")
        grab()
        report("xyz", "")
        XCTAssertEqual(shown, [])
        step(-1)
        XCTAssertEqual(shown, ["xy"])
    }

    func testGrabbingAgainBeforeTheSettleKeepsTheRecord() {
        start("abcd")
        grab()
        step(-1)
        lift()
        grab()
        step(-1)
        XCTAssertEqual(shown, ["abc", "ab"])
    }

    func testKeyContactCancelsTheSettle() {
        start("abcd")
        grab()
        step(-1)
        lift()
        view.onKeyContact?("a")
        host.before = "zz"
        rest()
        report("zz")
        XCTAssertEqual(shown, ["abc"])
    }

    func testATouchWithoutAStepLeavesLaterReportsAlone() {
        start("abcd")
        grab()
        lift()
        report("ab", "cd")
        XCTAssertEqual(shown, [])
    }

    func testATruncatedContextGoesOnPastTheRecord() {
        start("ab", "")
        grab()
        step(-5)
        host.before = "xyz" // 系统窗口之外还有字。
        step(-3)
        XCTAssertEqual(host.moves, [-2], "R67：第一步立即发，紧接着的第二步先攒着")
        ticker.advance(to: TypistKeyboardController.cursorSendInterval)
        XCTAssertEqual(host.moves, [-2, -3], "到点合成一次发出")
        XCTAssertEqual(shown, [""], "超出记录后等回报")
        report("uvw")
        XCTAssertEqual(shown, ["", "uvw"])
    }

    func testTheRealStartAndEndMoveNothing() {
        start("a", nil)
        grab()
        step(1)
        step(-1)
        host.before = ""
        step(-1)
        XCTAssertEqual(host.moves, [-1])
    }

    func testAnUnknownContextWaitsForTheReport() {
        start(nil) // 有选区。
        grab()
        step(-1)
        XCTAssertEqual(shown, [])
        report("ab", "c")
        XCTAssertEqual(shown, ["ab"])
    }

    func testAPasswordFieldShowsNothing() {
        start("abcd")
        host.secure = true
        grab()
        step(-1)
        rest()
        XCTAssertEqual(Set(shown), [nil])
    }

    func testAutoShiftChangingTheWheelAimsAgain() {
        start("Hi. Yo", "", capitalizing: true)
        grab()
        step(-2) // 句号和空格后：自动大写换球。
        let before = shown.count
        report("Hi. ", "Yo")
        XCTAssertEqual(Array(shown.dropFirst(before)), ["Hi. "])
        report("Hi. ", "Yo")
        XCTAssertEqual(shown.count, before + 1, "没换球就不再对准")
    }

    // MARK: 移动合并发送（R67）

    func testTheFirstStepGoesAtOnceThenStepsMergeEverySendIntervalAndTheTimerStops() {
        let dt = TypistKeyboardController.cursorSendInterval
        start("abcdef")
        grab()
        step(-1)
        XCTAssertEqual(host.moves, [-1], "第一步立即发")
        step(-1); step(1); step(-1)
        XCTAssertEqual(host.moves, [-1], "窗口内的步先攒着")
        XCTAssertEqual(shown, ["abcde", "abcd", "abcde", "abcd"], "字球仍每步立即反应")
        ticker.advance(to: dt + 0.01)
        XCTAssertEqual(host.moves, [-1, -1], "到点把净步数合成一次")
        step(-1); step(-1)
        ticker.advance(to: dt * 1.5)
        XCTAssertEqual(host.moves, [-1, -1], "未到下一窗口且无宿主回报时不重发")
        step(-1)
        ticker.advance(to: dt * 2 + 0.01)
        XCTAssertEqual(host.moves, [-1, -1, -3])
        ticker.advance(to: dt * 3 + 0.01)
        XCTAssertEqual(host.moves, [-1, -1, -3], "没有新步就停表")
        step(1)
        XCTAssertEqual(host.moves, [-1, -1, -3, 1], "停表之后的第一步又立即发")
        lift()
    }

    func testHostReportMidDragFlushesPendingStepsEarly() {
        start("abcdef")
        grab()
        step(-1)
        step(-1); step(-1)
        XCTAssertEqual(host.moves, [-1])
        ticker.advance(to: 0.015)
        report("abcde", "f")
        XCTAssertEqual(host.moves, [-1, -2], "宿主提前回报时立即冲刷攒着的步")
        lift()
    }

    func testEmojiCursorStepUsesUTF16Offset() {
        start("a😀b", "")
        grab()
        step(-1) // skip 'b' (1 UTF-16)
        step(-1) // skip '😀' (2 UTF-16)
        lift()
        XCTAssertEqual(host.moves, [-1, -2], "emoji 占 2 个 UTF-16 单元，应发 -2")
    }

    func testHorizontalDragCrossesNewlinesSmoothly() {
        start("ab\ncd", "\nef")
        grab()
        // 向左跨过 \n 到上一行末尾，再继续向左进入上一行。
        step(-1) // 'd'
        step(-1) // 'c'
        step(-1) // '\n'
        step(-1) // 'b'
        XCTAssertEqual(shown, ["ab\nc", "ab\n", "ab", "a"])
        // 向右跨过两个 \n 进入第三行。
        step(5) // 'b', '\n', 'c', 'd', '\n'
        step(1) // 'e'
        lift()
        XCTAssertEqual(shown.last, "ab\ncd\ne")
        XCTAssertEqual(host.moves.reduce(0, +), 2)
    }

    func testOppositeStepsCancelButAnUnknownRecordSendsTheOldStepsBeforeReversing() {
        let dt = TypistKeyboardController.cursorSendInterval
        start("abc", "def")
        grab()
        step(1); step(-1); step(1)
        XCTAssertEqual(host.moves, [1])
        ticker.advance(to: dt)
        XCTAssertEqual(host.moves, [1], "正反相抵，净值为 0 不发")
        lift()
        // 记录未知（有选区）：越界的步可能被宿主裁掉，反向时先发旧的再累加新的。
        start(nil)
        grab()
        step(1); step(-1)
        step(1)
        XCTAssertEqual(host.moves, [1, -1], "反向时先把攒着的发出去")
        ticker.advance(to: ticker.now + dt)
        XCTAssertEqual(host.moves, [1, -1, 1], "新方向的步到点再发")
        lift()
    }

    func testLiftingSendsWhatIsPendingAndStopsTheTimerSoTheNextDragStartsAtOnce() {
        start("abcdef")
        grab()
        step(-1); step(-1); step(-1)
        XCTAssertEqual(host.moves, [-1])
        lift()
        XCTAssertEqual(host.moves, [-1, -2], "抬手立即发出")
        ticker.advance(to: 0.5)
        XCTAssertEqual(host.moves, [-1, -2], "抬手后停表")
        grab()
        step(-1)
        XCTAssertEqual(host.moves, [-1, -2, -1], "下一次拖动的第一步立即发")
        lift()
    }

    func testEditsSendThePendingMovesFirst() {
        start("abcdef")
        grab()
        step(-1); step(-1); step(-1)
        view.onKey?("x")
        XCTAssertEqual(host.log, ["move -1", "move -2", "insert x"], "按键：移动先于插入")
        XCTAssertEqual(host.text, "abcdefx")
        grab()
        step(-1); step(-1); step(-1)
        host.log = []
        controller.handleKey(FunctionKeyID.delete)
        XCTAssertEqual(host.log, ["move -2", "delete"], "删除：移动先到")
        grab()
        step(-1); step(-1); step(-1)
        host.log = []
        controller.pasteOffered("P", sensitive: true)
        XCTAssertEqual(host.log, ["move -2", "insert P"], "粘贴：移动先到")
        grab()
        step(-1); step(-1); step(-1)
        host.log = []
        view.onKeyContact?("a")
        XCTAssertEqual(host.log, ["move -2"], "手指碰到键就先发出")
    }

    func testAFieldChangeDismissingAndReattachingDropPendingSteps() {
        start("abcdef")
        host.documentID = UUID()
        controller.textDidChange()
        grab()
        step(-1); step(-1)
        XCTAssertEqual(host.moves, [-1])
        host.documentID = UUID()
        controller.textDidChange() // 换输入框。
        ticker.advance(to: 0.5)
        XCTAssertEqual(host.moves, [-1], "换输入框：未发的丢弃，计时器走过也不再发")
        grab()
        step(-1); step(-1)
        XCTAssertEqual(host.moves, [-1, -1])
        controller.keyboardWillDisappear()
        ticker.advance(to: 1)
        XCTAssertEqual(host.moves, [-1, -1], "收起键盘：未发的丢弃")
        controller.keyboardWillAppear()
        grab()
        step(-1); step(-1)
        XCTAssertEqual(host.moves, [-1, -1, -1])
        controller.attach(container: container, proxy: host)
        ticker.advance(to: 2)
        XCTAssertEqual(host.moves, [-1, -1, -1], "重新接入宿主：未发的丢弃")
    }

    func testTheSettleIsCountedFromTheLastSendNotTheLastStep() {
        let dt = TypistKeyboardController.cursorSendInterval
        start("abcd")
        grab()
        step(-1) // 立即发；校准排在 0.15。
        ticker.advance(to: dt - 0.01)
        step(-1) // 攒着。
        ticker.advance(to: dt) // 发出；校准改排在 dt + 0.15。
        report("xyz")
        XCTAssertEqual(shown.last, "ab")
        ticker.advance(to: dt + 0.14)
        XCTAssertEqual(shown.last, "ab", "离最后一步已过 150 ms，但校准从最后一次发送算")
        report("xyz")
        XCTAssertEqual(shown.last, "ab", "还有在途的移动时回报不改字")
        ticker.advance(to: dt + 0.15)
        XCTAssertEqual(shown.last, "xyz", "最后一次发送后 150 ms 才校准")
    }

    func testTheTrialPageMovesEveryStepAtOnce() {
        start("abc", "def", kind: .inAppDemo)
        grab()
        step(-1); step(-1); step(1)
        XCTAssertEqual(host.moves, [-1, -1, 1])
        ticker.advance(to: 0.3)
        XCTAssertEqual(host.moves, [-1, -1, 1])
        lift()
    }

    func testAMoveThatIsNotADragStillGoesAtOnce() {
        start("ab", "cd")
        controller.handleKey(FunctionKeyID.numbers)
        controller.placeCandidatesForTesting([CandidateItem(word: "《》", deleteCount: 0, insertText: "《》")])
        controller.selectCandidate(at: 0)
        XCTAssertEqual(host.log, ["insert 《》", "move -1"], "成对符号后退一格立即发")
    }

    func testAKeyContactMidDragDropsTheRecordAndTheBallWaitsForTheReport() {
        start("abcdef")
        grab()
        step(-1); step(-1)
        XCTAssertEqual(shown, ["abcde", "abcd"])
        view.onKeyContact?("a") // 碰到别的键：先发出未发的步，丢掉记录。
        XCTAssertEqual(host.moves, [-1, -1])
        step(-1); step(-1); step(-1) // 宿主还停在 abcdef。
        XCTAssertEqual(shown, ["abcde", "abcd"], "没有记录就不按滞后的系统值取字（R62.5）")
        XCTAssertEqual(host.moves, [-1, -1, -1], "格照走、照发")
        report("ab", "cdef")
        XCTAssertEqual(shown.last, "ab", "回报之后才转")
    }

    func testHoldingPastTheLeftEndStopsAtTheStartWhileTheHostStillShowsTheOldPosition() {
        start("abcde")
        grab()
        step(-1); step(-1); step(-1); step(-4)
        step(-1); step(-1); step(-2)
        XCTAssertEqual(shown.last, "")
        ticker.advance(to: 0.1)
        XCTAssertEqual(host.moves, [-1, -4], "记录走完就停，不把没跟上的系统值当成截断")
        XCTAssertEqual(host.moves.reduce(0, +), -5)
        XCTAssertEqual(barTexts, ["←  5"], "候选栏的格数也是 5")
        report("")
        ticker.advance(to: 0.25)
        step(-1); step(-1)
        ticker.advance(to: 0.5)
        XCTAssertEqual(host.moves, [-1, -4], "宿主跟上文首后照旧是 0")
    }

    func testHoldingPastTheRightEndStopsAtTheEndWhileTheHostStillShowsTheOldPosition() {
        start("", "abcde")
        grab()
        step(1); step(1); step(1); step(4)
        step(1); step(1); step(2)
        XCTAssertEqual(shown.last, "abcde")
        ticker.advance(to: 0.1)
        XCTAssertEqual(host.moves, [1, 4], "记录走完就停，不把没跟上的系统值当成截断")
        XCTAssertEqual(barTexts, ["5  →"])
        report("abcde", "")
        ticker.advance(to: 0.25)
        step(1); step(1)
        ticker.advance(to: 0.5)
        XCTAssertEqual(host.moves, [1, 4], "宿主跟上文末后照旧是 0")
    }

    func testARecordThatRanOutWaitsForTheSettleWhileTheHostStillShowsTheOldWindow() {
        start("cd", "") // 系统窗口只给到 cd，前面其实还有 ab。
        grab()
        step(-2)
        step(-1)
        ticker.advance(to: 0.1)
        XCTAssertEqual(host.moves, [-2], "系统还停在 cd：等校准，不转未知")
        XCTAssertEqual(shown.last, "")
        report("ab", "")
        ticker.advance(to: 0.15)
        XCTAssertEqual(shown.last, "ab", "校准读到新窗口")
        step(-1)
        XCTAssertEqual(host.moves, [-2, -1], "校准后接着走，不卡死")
        XCTAssertEqual(shown.last, "a")
    }

    func testTheBallIsNotZeroedAtTheStartWhileTheHostHasNotMovedYet() {
        var cells: [Int] = []
        container.keyboardView.onFollowCaret = { cells.append(Int(($0 * 18).rounded())) }
        start("", "abc") // 光标在文首。
        grab()
        XCTAssertEqual(cells.last, 0)
        step(1); step(1); step(-1)
        XCTAssertEqual(cells.last, 1, "宿主还停在文首，字球按记录停在 +1，不归零")
        step(-1)
        XCTAssertEqual(cells.last, 0, "回到文首照旧归零")
        lift()
    }

    // MARK: 端点停留加速（R68）

    func testHeldEraseTakesOneCharacterBeforeASecondThenAWordWithItsTrailingSpace() {
        start("hello world again")
        var taps = 0, wills = 0, dids = 0
        controller.hapticFeedback = { taps += 1 }
        controller.willPerformKey = { _ in wills += 1 }
        controller.didPerformKey = { dids += 1 }
        begin()
        let timers = ticker.createdTimers, aimed = shown.count
        hold(-1, 0.9)
        XCTAssertEqual(host.text, "hello world agai", "不满 1 s 删 1 字")
        hold(-1, 1.0)
        XCTAssertEqual(host.text, "hello world ", "满 1 s 删一个词：剩下的 agai")
        XCTAssertEqual(barTexts, ["⌫  5"], "计数逐字正确")
        hold(-1, 1.0)
        XCTAssertEqual(host.text, "hello ", "词后的空格一起删")
        hold(-1, 1.0)
        XCTAssertEqual(host.text, "")
        XCTAssertEqual(taps, 5, "进入一次；之后每次不论几个字只震一次")
        XCTAssertEqual(wills, 4)
        XCTAssertEqual(dids, 4)
        XCTAssertEqual(ticker.createdTimers - timers, 4, "每次只安排一次校准")
        XCTAssertEqual(shown.count - aimed, 4, "每次只对准一次字球")
    }

    func testHeldEraseTakesPunctuationOneAtATimeAndALineBreakAlone() {
        start("cd.\nab")
        begin()
        hold(-1, 1.2)
        XCTAssertEqual(host.text, "cd.\n", "行末的词一起删")
        hold(-1, 1.2)
        XCTAssertEqual(host.text, "cd.", "换行单独删")
        hold(-1, 1.2)
        XCTAssertEqual(host.text, "cd", "标点逐个删")
        hold(-1, 1.2)
        XCTAssertEqual(host.text, "")
    }

    func testHeldPutBackTakesThreeAfterASecondWhileADragPutsBackOneByOne() {
        start("one two three")
        var taps = 0
        controller.hapticFeedback = { taps += 1 }
        begin()
        hold(-1, 0.999)
        XCTAssertEqual(host.text, "one two thre")
        hold(1, 0.999)
        XCTAssertEqual(host.text, "one two three", "不满 1 s 放回 1 字")
        hold(1, 1.0)
        XCTAssertEqual(host.text, "one two three", "没有删掉的字就什么都不放回")
        XCTAssertEqual(taps, 3, "一个都没放回就不震")
        hold(-1, 1.0)
        XCTAssertEqual(host.text, "one two ", "满 1 s 删掉 three")
        XCTAssertEqual(barTexts, ["⌫  5"])
        hold(1, 1.0)
        XCTAssertEqual(host.text, "one two thr", "满 1 s 一次放回 3 字")
        XCTAssertEqual(barTexts, ["⌫  2"])
        XCTAssertEqual(taps, 5, "删一次震一次，放回一次震一次")
        erase(1)
        XCTAssertEqual(host.text, "one two thre", "滑轨内仍逐字放回")
        XCTAssertEqual(taps, 6, "滑轨内每字一次")
        end()
        XCTAssertEqual(undoTitle, restoreTitle("e"))
        controller.restoreCandidate()
        XCTAssertEqual(host.text, "one two three")
    }

    func testAHeldPutBackStopsWhenNothingIsLeftAndCountsWhatItDid() {
        start("hello")
        var taps = 0
        controller.hapticFeedback = { taps += 1 }
        begin()
        erase(-2)
        hold(1, 1.0)
        XCTAssertEqual(host.text, "hello", "只剩两个字可放回：放两个就停")
        XCTAssertEqual(taps, 4, "进入、滑轨两字各一次、整批一次")
        hold(1, 1.0)
        XCTAssertEqual(host.text, "hello")
        XCTAssertEqual(taps, 4, "一个都没放回就不震")
    }

    func testALateReportFromInsideAHeldEraseIsStillLate() {
        start("one two three")
        host.late = true
        begin()
        hold(-1, 1.0) // 5 个删除在途。
        host.discardQueued()
        host.before = "one two thre" // 迟到：词中间的状态。
        controller.textDidChange()
        host.before = "one two " // 宿主落地后的值。
        erase(1)
        host.land()
        XCTAssertEqual(host.text, "one two t", "记录没被清空，仍能逐个放回（先放最后删的 t）")
    }

    func testAHeldEraseIsAlwaysOneCharacterWithoutARecordWithASelectionOrInPinyin() {
        start(nil)
        begin()
        hold(-1, 1.5); hold(-1, 1.5)
        XCTAssertEqual(host.deletes, 2, "没有记录：每次一格退格")
        start("hello world")
        host.hasSelection = true
        begin()
        hold(-1, 1.5); hold(-1, 1.5)
        XCTAssertEqual(host.deletes, 2, "有选区：每次一字")
        start("前", language: .chinese)
        controller.handleKey("n")
        controller.handleKey("i")
        begin()
        hold(-1, 1.5)
        XCTAssertEqual(container.candidateBar.preedit, "n", "组拼音时只删一个字母")
        hold(-1, 1.5)
        XCTAssertEqual(container.candidateBar.preedit, "")
        hold(-1, 1.5)
        XCTAssertEqual(host.text, "前")
        XCTAssertEqual(host.deletes, 0, "拼音删完不接着删正文")
        hold(1, 1.5)
        XCTAssertEqual(container.candidateBar.preedit, "n", "拼音也逐个放回")
    }

    func testTextViewProxyFloatingCursorSupportsOmnidirectionalDrag() {
        let tv = UITextView(frame: CGRect(x: 0, y: 0, width: 320, height: 240))
        tv.font = .monospacedSystemFont(ofSize: 18, weight: .regular)
        tv.text = "line one\nline two\nline three\nline four\nline five"
        tv.layoutIfNeeded()
        tv.selectedRange = NSRange(location: tv.text.utf16.count, length: 0)
        let startLocation = tv.selectedRange.location
        let proxy = TextViewProxy(textView: tv)
        XCTAssertTrue(proxy.supportsFloatingCursor)
        var states: [Bool] = []
        var points: [CGPoint] = []
        proxy.onFloatingCursorChanged = { states.append($0) }
        proxy.onFloatingCursorPoint = { points.append($0) }

        let demo = TypistKeyboardController(host: .inAppDemo)
        let box = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 375, height: 280))
        box.layoutIfNeeded()
        demo.attach(container: box, proxy: proxy)
        XCTAssertTrue(box.keyboardView.usesContinuousCursorDrag)

        box.keyboardView.onCursorMode?(true)
        XCTAssertTrue(proxy.isFloatingCursorActive)
        // 连续向上跨多行拖动到第一行。
        box.keyboardView.onCursorDrag?(CGVector(dx: -30, dy: -40))
        box.keyboardView.onCursorDrag?(CGVector(dx: -20, dy: -60))
        let draggedLocation = tv.selectedRange.location
        XCTAssertLessThan(draggedLocation, 9, "向上跨多行拖动时 selectedTextRange 应同步落到第一行（当前 \(draggedLocation)）")
        box.keyboardView.onCursorMode?(false)
        XCTAssertFalse(proxy.isFloatingCursorActive)
        XCTAssertEqual(tv.selectedRange.location, draggedLocation, "松手后光标应停在拖动落点，不回弹到起始位置 \(startLocation)")
        XCTAssertEqual(states, [true, false])
        XCTAssertEqual(points.count, 2)
    }
}
