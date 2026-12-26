import XCTest

final class EnglishCommitTests: XCTestCase {
    private let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 258))
    private var controller: TypistKeyboardController!
    private var proxy: ScriptedHostProxy!
    private var ticker: ManualTicker!

    private func start(_ text: String = "", after: String = "", host: TypistKeyboardController.Host = .keyboardExtension,
                       animates: Bool = true, autoSpace: Bool = true, partialWindow: Int? = nil) {
        cleanupDefaults()
        let settings = KeyboardSettings()
        settings.language = .english
        settings.animatesCompletions = animates
        settings.automaticWordSpace = autoSpace
        settings.autoCorrect = true
        proxy = ScriptedHostProxy(text: text, after: after)
        proxy.partialWindow = partialWindow
        container.keyboardView.onFollowCaret = nil
        controller = TypistKeyboardController(host: host, settings: settings, pinyin: { $2(nil) })
        controller.attach(container: container, proxy: proxy)
        controller.setSoundEnabled(false)
        controller.hapticFeedback = {}
        ticker = ManualTicker()
        controller.completionTicker = ticker.factory
        controller.nowProvider = { [ticker] in ticker!.now }
        controller.synchronizeField(force: true)
        controller.textDidChange()
    }

    override func tearDown() {
        controller?.stopCompletion()
        controller?.keyboardWillDisappear()
        cleanupDefaults()
        TypistKeyboardController.clearProcessSavedCompositionForTesting()
        super.tearDown()
    }

    private func cleanupDefaults() {
        for key in ["clothtype.language", "clothtype.animateCompletions", "clothtype.automaticWordSpace", "clothtype.autoCorrect"] {
            for store in [UserDefaults.standard, UserDefaults(suiteName: KeyboardSettings.appGroupID)].compactMap({ $0 }) {
                store.removeObject(forKey: key)
                store.removeObject(forKey: key + ".changedAt")
            }
        }
        KeyboardSettings().forgetKeptWords()
    }

    private func place(_ items: [CandidateItem]) {
        controller.placeCandidatesForTesting(items)
    }

    func testFullWordInHostAt0_50_115msForEveryCase() {
        let words = ["hello", "internationalization", "characteristically"]
        for animates in [true, false] {
            for word in words {
                let prefix = String(word.prefix(3))
                start(prefix, animates: animates)
                place([CandidateItem(word: word, deleteCount: 3, insertText: word)])
                let beforeInserts = proxy.inserts
                controller.selectCandidate(at: 0)
                let expected = word + " "
                XCTAssertEqual(proxy.fullDocument, expected, "回调结束即读到完整单词")
                XCTAssertEqual(proxy.insertedPayloads, [String(word.dropFirst(3)) + " "], "后缀一次插入")
                ticker.advance(to: 0.05)
                XCTAssertEqual(proxy.fullDocument, expected)
                ticker.advance(to: 0.115)
                XCTAssertEqual(proxy.fullDocument, expected)
                ticker.advance(to: 2.0)
                XCTAssertEqual(proxy.fullDocument, expected)
                XCTAssertEqual(proxy.inserts - beforeInserts, 1, "后续动画绝不二次写入宿主")
            }
        }
    }

    func testAnimationTimerCountInExtensionDependsOnlyOnVisualSetting() {
        start("hel", animates: true)
        place([CandidateItem(word: "hello", deleteCount: 3, insertText: "hello")])
        controller.selectCandidate(at: 0)
        XCTAssertEqual(ticker.createdTimers, 1)

        start("hel", animates: false)
        place([CandidateItem(word: "hello", deleteCount: 3, insertText: "hello")])
        controller.selectCandidate(at: 0)
        XCTAssertEqual(ticker.createdTimers, 0)
        XCTAssertEqual(proxy.fullDocument, "hello ")
    }

    func testTrialPageStillDemonstratesKeyByKey() {
        start("hel", host: .inAppDemo, animates: true)
        place([CandidateItem(word: "hello", deleteCount: 3, insertText: "hello")])
        controller.selectCandidate(at: 0)
        XCTAssertEqual(proxy.fullDocument, "hel", "试打台不立即写入后缀，仍按键帽演示逐字上屏")
        let deadline = Date().addingTimeInterval(4)
        while proxy.fullDocument != "hello ", Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertEqual(proxy.fullDocument, "hello ")
    }

    func testCarriageMovesOnceForNetCommitAndNeverAgainDuringAnimation() {
        for animates in [false, true] {
            start("ab hel", animates: animates)
            var cells: [Int] = []
            container.keyboardView.onFollowCaret = { fraction in cells.append(Int((fraction * 18).rounded())) }
            place([CandidateItem(word: "hello", deleteCount: 3, insertText: "hello")])
            controller.selectCandidate(at: 0)
            // R34 只计键盘自己的步数：列位从 0 起净插 "lo " 3 格 -> 列位 3，且只走一次。
            XCTAssertEqual(proxy.fullDocument, "ab hello ")
            XCTAssertEqual(cells, [3], "R34 只按净位移走一次")
            ticker.advance(to: 2.0)
            XCTAssertEqual(cells, [3], "纯表现动画不再调用 followCaret")
        }
    }

    func testSharedVectorScenariosMatchExpectations() {
        for scenario in CandidateCommitHarness.scenarios() {
            let result = CandidateCommitHarness.run(scenario)
            let texts = result["texts"] as! [String]
            switch scenario["name"] as! String {
            case "hel_hello_animates", "hel_hello_no_animation":
                XCTAssertEqual(Array(texts.prefix(3)), ["hello ", "hello ", "hello "])
            case "long_suffix_at_once":
                XCTAssertEqual(texts.first, "internationalization ")
            case "backspace_at_0ms":
                XCTAssertEqual(texts[0], "hello ")
                XCTAssertEqual(texts[1], "hello")
                XCTAssertEqual(texts.last, "hello")
            case "send_at_0ms", "send_at_115ms":
                XCTAssertEqual(texts.last, "")
            case "switch_field_at_0ms", "switch_field_at_50ms":
                XCTAssertEqual(texts.last, "other")
            default: break
            }
        }
    }

    func testConsecutiveCandidateSelectionsDoNotInterleaveOldAnimations() {
        start("hel", animates: true)
        place([CandidateItem(word: "hello", deleteCount: 3, insertText: "hello")])
        controller.selectCandidate(at: 0)
        XCTAssertEqual(proxy.fullDocument, "hello ")

        proxy.text = "hello hel"
        controller.textDidChange()
        place([CandidateItem(word: "hello", deleteCount: 3, insertText: "hello")])
        controller.selectCandidate(at: 0)
        XCTAssertEqual(proxy.fullDocument, "hello hello ")

        let payloadsAfterTwo = proxy.insertedPayloads.count
        ticker.advance(to: 3.0)
        XCTAssertEqual(proxy.fullDocument, "hello hello ")
        XCTAssertEqual(proxy.insertedPayloads.count, payloadsAfterTwo)
        XCTAssertEqual(proxy.insertedPayloads, ["lo ", "lo "])
    }

    func testPartialAndWithheldContextProtection() {
        start("0123456789 prefix hel", partialWindow: 6)
        place([CandidateItem(word: "hello", deleteCount: 3, insertText: "hello")])
        controller.selectCandidate(at: 0)
        XCTAssertEqual(proxy.fullDocument, "0123456789 prefix hello ")

        proxy.withholdsContext = true
        place([CandidateItem(word: "world", deleteCount: 5, insertText: "world")])
        let insertsBefore = proxy.inserts
        controller.selectCandidate(at: 0)
        ticker.advance(to: 1.0)
        XCTAssertEqual(proxy.inserts, insertsBefore, "宿主不提供上下文时不写入")
        XCTAssertEqual(proxy.fullDocument, "0123456789 prefix hello ")
    }

    func testUndoRestoresOriginalAndSixSecondTimerExpiresIt() {
        start("hel", animates: true)
        place([CandidateItem(word: "hello", deleteCount: 3, insertText: "hello")])
        controller.selectCandidate(at: 0)
        XCTAssertEqual(container.candidateBar.undoTitle, "恢复 hel")
        controller.restoreCandidate()
        XCTAssertEqual(proxy.fullDocument, "hel")
        XCTAssertNil(container.candidateBar.undoTitle)

        start("hel", animates: true)
        place([CandidateItem(word: "hello", deleteCount: 3, insertText: "hello")])
        controller.selectCandidate(at: 0)
        ticker.advance(to: 1.0)
        XCTAssertEqual(proxy.fullDocument, "hello ")
        let expired = XCTestExpectation(description: "six second undo expiry")
        DispatchQueue.main.asyncAfter(deadline: .now() + 6.3) { expired.fulfill() }
        wait(for: [expired], timeout: 8)
        XCTAssertNil(container.candidateBar.undoTitle)
        controller.restoreCandidate()
        XCTAssertEqual(proxy.fullDocument, "hello ", "6 秒后撤销失效")
    }

    func testSpaceAutoCorrectionAndBoundaryPunctuationStillWork() {
        start("", animates: true)
        for key in ["t", "e", "h", "space"] { controller.handleKey(key) }
        XCTAssertEqual(proxy.fullDocument, "The ")
        start("hel", animates: true)
        place([CandidateItem(word: "hello", deleteCount: 3, insertText: "hello")])
        controller.selectCandidate(at: 0)
        controller.handleKey(".")
        XCTAssertEqual(proxy.fullDocument, "hello.", "自动空格边界后紧跟标点去掉空格")
    }

    func testTenKeysPerSecondForSixtySimulatedSecondsHasNoLossDuplicationOrReorder() {
        start("", animates: true)
        proxy.autocapitalizationType = .none
        controller.synchronizeField(force: true)
        controller.textDidChange()
        var expected = ""
        let letters = Array("etaoinshrdlucmfwypvbgkjqxz")
        for index in 0..<600 {
            let t = Double(index) * 0.1
            ticker.advance(to: t)
            if index > 0, index % 15 == 0 {
                expected.append("z")
                controller.handleKey("z")
                place([CandidateItem(word: "pocket", deleteCount: 1, insertText: "pocket")])
                controller.selectCandidate(at: 0)
                expected.removeLast()
                expected.append("pocket ")
            } else {
                let ch = letters[(index * 7) % letters.count]
                expected.append(ch)
                controller.handleKey(String(ch))
            }
            XCTAssertEqual(proxy.fullDocument, expected, "第 \(index) 键（t=\(t)）文本不一致")
        }
        ticker.advance(to: 65)
        XCTAssertEqual(proxy.fullDocument, expected)
    }

    func testTraceIntervalsWithControllableClock() {
        var fakeNow: TimeInterval = 0
        let oldClock = KeyboardPerfTrace.shared.clock
        KeyboardPerfTrace.shared.clock = { fakeNow }
        defer {
            KeyboardPerfTrace.shared.clock = oldClock
            KeyboardPerfTrace.shared.reset()
        }
        KeyboardPerfTrace.shared.reset()
        KeyboardPerfTrace.shared.mark(.touch)
        fakeNow += 0.008
        KeyboardPerfTrace.shared.mark(.keyDownFirstFrame)
        fakeNow += 0.004
        KeyboardPerfTrace.shared.mark(.textCommit)
        fakeNow += 0.012
        KeyboardPerfTrace.shared.mark(.candidatesShown)
        fakeNow += 0.05
        KeyboardPerfTrace.shared.mark(.keyboardFocus)
        fakeNow += 0.03
        KeyboardPerfTrace.shared.mark(.keyboardReady)
        let m = KeyboardPerfTrace.intervals(from: KeyboardPerfTrace.shared.snapshot())
        XCTAssertEqual(m.touchToKeyDownFirstFrame[0], 0.008, accuracy: 0.0001)
        XCTAssertEqual(m.touchToTextCommit[0], 0.012, accuracy: 0.0001)
        XCTAssertEqual(m.touchToCandidatesShown[0], 0.024, accuracy: 0.0001)
        XCTAssertEqual(m.keyboardAppearToReady[0], 0.03, accuracy: 0.0001)
    }

    func testPerformanceBaseline04aOnSimulatedHost() {
        let oldClock = KeyboardPerfTrace.shared.clock
        KeyboardPerfTrace.shared.clock = { CACurrentMediaTime() }
        defer {
            KeyboardPerfTrace.shared.clock = oldClock
            KeyboardPerfTrace.shared.reset()
        }
        start("hel", animates: true)
        var commitMs: [Double] = []
        for i in 0..<200 {
            proxy.text = "hel"
            proxy.after = ""
            controller.textDidChange()
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
            place([CandidateItem(word: "hello", deleteCount: 3, insertText: "hello")])
            KeyboardPerfTrace.shared.reset()
            controller.selectCandidate(at: 0)
            let m = KeyboardPerfTrace.intervals(from: KeyboardPerfTrace.shared.snapshot())
            commitMs.append(m.touchToTextCommit.first ?? 0)
            XCTAssertEqual(proxy.fullDocument, "hello ")
        }

        // 候选显示：模拟键入触发 textDidChange 到候选条 setItems 非空。
        var shownMs: [Double] = []
        let contexts = ["poc", "hel", "typ", "wor", "int", "the", "pro", "cat"]
        for i in 0..<200 {
            let context = contexts[i % contexts.count]
            do {
                KeyboardPerfTrace.shared.reset()
                proxy.text = context
                KeyboardPerfTrace.shared.mark(.touch)
                controller.textDidChange()
                let deadline = Date().addingTimeInterval(0.5)
                while Date() < deadline {
                    if let shown = KeyboardPerfTrace.shared.snapshot().first(where: { $0.event == .candidatesShown }) {
                        if let touch = KeyboardPerfTrace.shared.snapshot().first(where: { $0.event == .touch }) {
                            shownMs.append(shown.time - touch.time)
                        }
                        break
                    }
                    RunLoop.current.run(until: Date().addingTimeInterval(0.002))
                }
            }
        }

        // 热唤起可用时间（keyboardWillAppear 内 focus -> ready）。
        var appearMs: [Double] = []
        for _ in 0..<50 {
            controller.keyboardWillDisappear()
            KeyboardPerfTrace.shared.reset()
            controller.keyboardWillAppear()
            let m = KeyboardPerfTrace.intervals(from: KeyboardPerfTrace.shared.snapshot())
            appearMs.append(m.keyboardAppearToReady.first ?? 0)
        }

        func summary(_ values: [Double]) -> [String: Any] {
            [
                "n": values.count,
                "p50_ms": (KeyboardPerfTrace.percentile(0.5, of: values) * 1_000_000).rounded() / 1000,
                "p95_ms": (KeyboardPerfTrace.percentile(0.95, of: values) * 1_000_000).rounded() / 1000,
                "max_ms": ((values.max() ?? 0) * 1_000_000).rounded() / 1000,
            ]
        }
        let report: [String: Any] = [
            "candidateCommitMs": summary(commitMs),
            "candidateShownMs": summary(shownMs),
            "keyboardReadyMs": summary(appearMs),
        ]
        let data = try! JSONSerialization.data(withJSONObject: report, options: [.sortedKeys])
        print("04A_BASELINE_JSON_IOS=" + String(data: data, encoding: .utf8)!)
        XCTAssertEqual(commitMs.count, 200)
        XCTAssertEqual(shownMs.count, 200)
        XCTAssertEqual(appearMs.count, 50)
        XCTAssertTrue(shownMs.allSatisfy { $0 >= 0 })
    }
}
