import UIKit
import XCTest

/// R30 空格时自动纠错；R31 打拼音时的英文词。界限与排位的取值在共享向量里。
final class AutoCorrectionTests: XCTestCase {
    private let suite = "typeball.tests.correction"
    private let buffer = TextBuffer()
    private let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 258))
    private var controller: TypistKeyboardController!
    private var bar: CandidateBarView { container.candidateBar }

    override func setUp() {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        KeyboardSettings(suiteName: suite).forgetKeptWords()
    }
    override func tearDown() {
        TypistKeyboardController.clearProcessSavedCompositionForTesting()
        PinyinEngineTests.engine?.reset()
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    private func start(_ text: String = "", language: InputLanguage = .english,
                       host: TypistKeyboardController.Host = .keyboardExtension, correct: Bool = true) {
        var settings = KeyboardSettings(suiteName: suite)
        settings.language = language
        settings.autoCorrect = correct
        settings.setSoundEnabled(false)
        buffer.text = text
        PinyinEngineTests.engine?.reset()
        controller = TypistKeyboardController(host: host, settings: settings, pinyin: { $2(PinyinEngineTests.engine) })
        controller.attach(container: container, proxy: buffer)
        controller.hapticFeedback = {}
        container.layoutIfNeeded()
    }
    private func type(_ text: String) {
        for character in text { controller.handleKey(character == " " ? "space" : String(character)) }
    }
    private func delete() { controller.handleKey("delete") }
    private func settle() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.4)) }

    // MARK: - R30

    func testSpaceCorrectsAndDeleteBringsTheTypedWordBack() {
        start("I saw ")
        type("teh ")
        XCTAssertEqual(buffer.text, "I saw the ")
        XCTAssertTrue(bar.undoTitle?.contains("teh") == true)
        delete()
        XCTAssertEqual(buffer.text, "I saw teh")
        XCTAssertNil(bar.undoTitle)
        type(" ")
        XCTAssertEqual(buffer.text, "I saw teh ", "同一处不再纠")
    }

    func testCorrectionNextToChineseCharacters() {
        XCTAssertEqual(CandidateEngine.correctableWord(before: "你好teh", after: nil), "teh")
        XCTAssertEqual(CandidateEngine.correctableWord(before: "teh", after: "你好"), "teh")
        XCTAssertEqual(CandidateEngine.correctableWord(before: "𠀀teh", after: "𠀀"), "teh")
        XCTAssertNil(CandidateEngine.correctableWord(before: "teh", after: "x"))
        XCTAssertNil(CandidateEngine.correctableWord(before: "teh", after: "2"))

        start("你好teh")
        type(" ")
        XCTAssertEqual(buffer.text, "你好the ")
        delete()
        XCTAssertEqual(buffer.text, "你好teh", "空格纠错后 ⌫ 撤销")

        KeyboardSettings(suiteName: suite).forgetKeptWords()
        start("teh")
        buffer.contextAfter = "你好"
        controller.textDidChange()
        XCTAssertEqual(engineCorrection()?.word, "the")
        type(" ")
        XCTAssertEqual(buffer.text, "the ")
        XCTAssertEqual(buffer.contextAfter, "你好")
    }

    private func engineCorrection() -> CandidateItem? {
        CandidateEngine().correction(before: buffer.text, after: buffer.contextAfter)
    }

    func testUndoButtonAndLaterDelete() {
        start()
        type("teh ")
        XCTAssertEqual(buffer.text, "The ")
        controller.restoreCandidate()
        XCTAssertEqual(buffer.text, "Teh")
        type(" ")
        XCTAssertEqual(buffer.text, "Teh ")
        type("wrold x")
        delete()
        delete()
        XCTAssertEqual(buffer.text, "Teh world", "隔了别的键，⌫ 只删字")
    }

    // MARK: - R37

    private var stored: KeyboardSettings { KeyboardSettings(suiteName: suite) }

    func testUndoneWordIsKeptEverywhereInAnyCase() {
        start("I saw ")
        type("teh ")
        delete()
        XCTAssertEqual(stored.keptWords, ["teh"])
        start("Then Teh")
        settle()
        XCTAssertFalse(bar.words.contains { $0.titleLabel!.font.fontDescriptor.symbolicTraits.contains(.traitBold) },
                       "不加粗纠正")
        type(" ")
        XCTAssertEqual(buffer.text, "Then Teh ")
    }

    func testUndoNotKeptWhenNotLearningOrSecure() {
        var settings = stored
        settings.learnsWords = false
        start()
        type("teh ")
        controller.restoreCandidate()
        XCTAssertEqual(buffer.text, "Teh")
        XCTAssertEqual(stored.keptWords, [])
        settings.learnsWords = true
        start()
        type("teh ")
        buffer.secure = true
        controller.restoreCandidate()
        XCTAssertEqual(stored.keptWords, [])
    }

    func testKeptWordsCapAndClearing() {
        let settings = stored
        for i in 0...500 { settings.keepWord("w\(i)") }
        settings.keepWord("W1")
        XCTAssertEqual(settings.keptWords.count, 500)
        XCTAssertEqual(settings.keptWords.first, "w2")
        XCTAssertEqual(settings.keptWords.last, "w1")
        start()
        container.actions.onClearWords? { _ in }
        XCTAssertEqual(stored.keptWords, [])
    }

    func testAppClearReachesKeyboardEvenWithoutEngine() {
        let app = stored
        app.keepWord("teh")
        app.recordLearnedWordsClear(writable: true)
        app.keepWord("teh")
        // 模拟键盘进程还没跟上这次清除。
        UserDefaults(suiteName: suite)?.removeObject(forKey: "clothtype.keptWordsClearedMark")
        controller = TypistKeyboardController(host: .keyboardExtension, settings: stored, pinyin: { $2(nil) })
        controller.attach(container: container, proxy: buffer)
        XCTAssertEqual(stored.keptWords, [])
        stored.keepWord("teh")
        controller.attach(container: container, proxy: buffer)
        controller.reloadSettings()
        XCTAssertEqual(stored.keptWords, ["teh"], "只清一次")
    }

    // MARK: - R39

    func testGlobeHint() {
        start()
        controller.handleKey("language")
        XCTAssertFalse(bar.showsSwitchHint, "试打页和没有长按的地方不提示")
        controller = nil
        var settings = stored
        settings.language = .chinese
        start(language: .chinese)
        controller.switchKeyboard = {}
        controller.attach(container: container, proxy: buffer)
        controller.handleKey("language") // 英文空框有开头词
        XCTAssertFalse(bar.showsSwitchHint)
        controller.handleKey("language")
        XCTAssertTrue(bar.showsSwitchHint)
        XCTAssertEqual(stored.switchHintCount, 1)
        controller.handleKey("shift")
        XCTAssertFalse(bar.showsSwitchHint, "按任意键就撤")
        for _ in 0..<8 { controller.handleKey("language") }
        XCTAssertEqual(stored.switchHintCount, 3)
        XCTAssertFalse(bar.showsSwitchHint)
        settings.switchHintCount = 0
        controller.handleKey("language")
        controller.handleKey("language")
        container.keyboardView.onLanguageLongPress?()
        XCTAssertEqual(stored.switchHintCount, 3)
        XCTAssertFalse(bar.showsSwitchHint)
    }

    func testDoubleSpaceStillGivesAFullStop() {
        start()
        type("teh  ")
        XCTAssertEqual(buffer.text, "The. ")
    }

    func testNeverCorrected() {
        func result(_ word: String, before: String = "a ", setup: () -> Void = {}) -> String {
            buffer.secure = false; buffer.keyboardType = .default; buffer.autocorrectionType = .default
            buffer.withholdsContext = false
            setup()
            start(before)
            type(word + " ")
            return String(buffer.text.dropFirst(before.count))
        }
        XCTAssertEqual(result("wrold"), "world ")
        XCTAssertEqual(result("hello"), "hello ")
        XCTAssertEqual(result("te"), "te ")
        XCTAssertEqual(result("wrold", before: "a@"), "wrold ")
        XCTAssertEqual(result("wrold") { buffer.secure = true }, "wrold ")
        for type in [UIKeyboardType.URL, .emailAddress, .numbersAndPunctuation] {
            XCTAssertEqual(result("wrold") { buffer.keyboardType = type }, "wrold ")
        }
        XCTAssertEqual(result("wrold") { buffer.autocorrectionType = .no }, "wrold ")
        buffer.autocorrectionType = .default
        start("a ", correct: false)
        type("wrold ")
        XCTAssertEqual(buffer.text, "a wrold ")
        // 不给上下文。
        buffer.withholdsContext = true
        start("a ")
        type("wrold ")
        XCTAssertEqual(buffer.text, "a wrold ")
        buffer.withholdsContext = false
    }

    func testOnlyTheSpaceKeyCorrects() {
        start("a ")
        type("wrold.")
        controller.handleKey("return")
        XCTAssertEqual(buffer.text, "a wrold.\n")
    }

    func testStripShowsTheCorrectionInSemibold() {
        start("a ")
        type("wrold")
        settle()
        let shown = bar.words.filter { $0.currentTitle == "world" }
        XCTAssertEqual(shown.count, 1)
        XCTAssertTrue(shown[0].titleLabel!.font.fontDescriptor.symbolicTraits.contains(.traitBold))
        XCTAssertFalse(bar.words[0].titleLabel!.font.fontDescriptor.symbolicTraits.contains(.traitBold))
    }

    func testSettingInThePanelSwitchesAtOnce() {
        start("a ")
        XCTAssertTrue(KeyboardSettings(suiteName: "typeball.tests.correction.none").autoCorrect)
        container.actions.onAutoCorrect?(false)
        type("wrold ")
        XCTAssertEqual(buffer.text, "a wrold ")
        XCTAssertFalse(KeyboardSettings(suiteName: suite).autoCorrect)
    }

    // MARK: - R31

    func testPlacesOfEnglishWords() {
        start(language: .chinese)
        func shown(_ letters: String) -> [String] {
            PinyinEngineTests.engine?.reset()
            start(language: .chinese)
            type(letters)
            return bar.pinyin
        }
        XCTAssertEqual(shown("hello").first, "hello")
        XCTAssertEqual(shown("iphone").first, "iPhone")
        let ipho = shown("ipho")
        // 中文候选不足两个时补全只能顺延到末尾。
        XCTAssertEqual(ipho.firstIndex(of: "iPhone"), min(2, ipho.count - 1))
        print("ipho: \(ipho.prefix(4)), iph: \(shown("iph").prefix(4)), meet: \(shown("meet").prefix(4))")
        XCTAssertEqual(shown("ok").firstIndex(of: "OK"), 1)
        XCTAssertEqual(shown("women").first, "我们")
        XCTAssertEqual(shown("women").firstIndex(of: "women"), 2)
        XCTAssertFalse(shown("nh").contains { $0.allSatisfy(\.isASCII) })
        XCTAssertFalse(shown("xi'an").contains { $0.allSatisfy(\.isASCII) })
    }

    func testSpaceAndTapEnterEnglishWithoutASpace() {
        start(language: .chinese)
        type("hello ")
        XCTAssertEqual(buffer.text, "hello")
        XCTAssertTrue(bar.preedit.isEmpty)
        type("wodeiphone")
        buffer.text = ""
        controller.handleKey("return")
        XCTAssertEqual(buffer.text, "wodeiphone")
        buffer.text = ""
        type("app")
        container.onPinyinCandidate?(1)
        XCTAssertEqual(buffer.text, "App")
        XCTAssertTrue(bar.preedit.isEmpty)
    }

    func testChineseCandidatesKeepTheirIndex() throws {
        start(language: .chinese)
        type("hello")
        let second = bar.pinyin[1]
        let engine = try XCTUnwrap(PinyinEngineTests.engine)
        XCTAssertEqual(second, engine.state.candidates[0])
        container.onLoadMore?()
        XCTAssertEqual(bar.pinyin.first, "hello")
        XCTAssertEqual(Array(bar.pinyin.dropFirst()), engine.state.candidates)
        container.onPinyinCandidate?(1)
        XCTAssertTrue(buffer.text.hasPrefix(second) || bar.preedit.hasPrefix(second))
    }

    /// 对质量检查集里的每串拼音：有没有英文，首选都一样（整词 4 字母以上且不成音节的除外）。
    func testFirstCandidateOfTheCheckSetIsUnchanged() throws {
        let data = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Vendor/pinyin-data-src")
        let candidates = CandidateEngine()
        var checked = 0, replaced: [String] = []
        for name in ["check.tsv", "variants.tsv"] {
            for line in try String(contentsOf: data.appendingPathComponent(name), encoding: .utf8).split(whereSeparator: \.isNewline) {
                guard !line.hasPrefix("#"), let letters = line.split(separator: "\t").map(String.init)
                    .first(where: { !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isLowercase } }) else { continue }
                checked += 1
                let offers = candidates.englishOffers(letters)
                if EnglishMix.merge(letters, chinese: ["甲", "乙", "丙"], offers: offers)[0].index != 0 {
                    replaced.append(letters)
                    XCTAssertTrue(letters.count >= 4 && !EnglishMix.isFullPinyin(letters) && offers.equal != nil, letters)
                }
            }
        }
        print("checked \(checked), English first: \(replaced)")
        XCTAssertGreaterThan(checked, 100)
    }
}
