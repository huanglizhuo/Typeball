import UIKit
import XCTest

private final class FakeProxy: TypistTextProxy {
    var text = ""
    var withholdBefore = false
    var contextBefore: String? { withholdBefore ? nil : text }
    var afterText: String?
    var contextAfter: String? { afterText }
    var docID: UUID?
    var documentID: UUID? { docID }
    var autocapitalizationType: UITextAutocapitalizationType { .none }
    func moveCursor(by steps: Int) {}
    func insertText(_ new: String) { text += new }
    func deleteBackward() { _ = text.popLast() }
}

/// 设置项、清除交接、候选栏与展开网格、不可用与重试。引擎与 PinyinEngineTests 共用。
final class PinyinInterfaceTests: XCTestCase {
    private let sharedSuite = "typeball.tests.ui.shared"
    private let localSuite = "typeball.tests.ui.local"
    private var shared: UserDefaults!
    private var local: UserDefaults!
    private var engine: PinyinEngine!
    private let proxy = FakeProxy()
    private let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 324))
    private var controller: TypistKeyboardController!
    private var available = true

    override func setUpWithError() throws {
        engine = try XCTUnwrap(PinyinEngineTests.engine)
        engine.configure(learns: true, fuzzy: [])
        engine.reset()
        for suite in [sharedSuite, localSuite] { UserDefaults.standard.removePersistentDomain(forName: suite) }
        shared = UserDefaults(suiteName: sharedSuite)
        local = UserDefaults(suiteName: localSuite)
    }

    override func tearDown() {
        TypistKeyboardController.clearProcessSavedCompositionForTesting()
        engine.configure(learns: true, fuzzy: [])
        engine.reset()
        for suite in [sharedSuite, localSuite] { UserDefaults.standard.removePersistentDomain(forName: suite) }
    }

    private var keyboardStore: KeyboardSettings { KeyboardSettings(local: local, shared: shared) }
    private var appStore: KeyboardSettings { KeyboardSettings(local: shared, shared: shared) }

    private func start(_ host: TypistKeyboardController.Host = .inAppDemo) {
        var settings = keyboardStore
        settings.language = .chinese
        settings.setSoundEnabled(false)
        controller = TypistKeyboardController(host: host, settings: settings) { [unowned self] _, _, done in
            done(available ? engine : nil)
        }
        controller.attach(container: container, proxy: proxy)
        container.layoutIfNeeded()
    }

    private func type(_ text: String) { for c in text { controller.handleKey(String(c)) } }
    private var bar: CandidateBarView { container.candidateBar }
    /// 让 willDisplay 排到下一轮的“快到末尾”执行。
    private func settle(_ seconds: TimeInterval = 0.05) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

    // MARK: - R21 邻键纠错

    /// 逐键打字，[at] 处的字母带着偏向 [neighbor] 的落点。
    private func tap(_ letters: String, at: Int, neighbor: String) {
        for (index, letter) in letters.enumerated() {
            let key = String(letter)
            container.keyboardView.onLetterContact?(key, index == at ? neighbor : nil)
            controller.handleKey(key)
        }
    }

    func testCorrectionIsOfferedButNeverCommittedBySpace() throws {
        start()
        tap("nihso", at: 3, neighbor: "a")
        let index = try XCTUnwrap(bar.pinyin.firstIndex(of: "你好"))
        XCTAssertGreaterThan(index, 0)
        XCTAssertEqual(bar.preedit.replacingOccurrences(of: " ", with: ""), "nihso")
        let first = bar.pinyin[0]
        controller.handleKey(FunctionKeyID.space)
        XCTAssertEqual(proxy.text, first)

        proxy.text = ""
        tap("nihso", at: 3, neighbor: "a")
        container.onPinyinCandidate?(try XCTUnwrap(bar.pinyin.firstIndex(of: "你好")))
        XCTAssertEqual(proxy.text, "你好")
        XCTAssertTrue(bar.preedit.isEmpty)
    }

    func testRestoringACorrectionBringsBackItsNeighbours() throws {
        start()
        tap("nihso", at: 3, neighbor: "a")
        let shown = bar.pinyin
        container.onPinyinCandidate?(try XCTUnwrap(shown.firstIndex(of: "你好")))
        XCTAssertEqual(bar.undoTitle, "恢复 nihso")
        controller.restoreCandidate()
        XCTAssertEqual(proxy.text, "")
        XCTAssertEqual(bar.pinyin, shown)
    }

    func testNeighboursFollowTypingAndDeletion() {
        start()
        // 删掉偏向的字母后重打（不带落点），旧落点不能沿用。
        tap("nihs", at: 3, neighbor: "a")
        controller.handleKey(FunctionKeyID.delete)
        type("so")
        XCTAssertFalse(bar.pinyin.contains("你好"))
        controller.handleKey(FunctionKeyID.return)

        // 删掉后面的字母，前面的落点还在。
        tap("nihsoo", at: 3, neighbor: "a")
        controller.handleKey(FunctionKeyID.delete)
        XCTAssertTrue(bar.pinyin.contains("你好"))
        controller.handleKey(FunctionKeyID.return)

        // 别的键留下的落点不算到下一个字母上。
        type("nih")
        container.keyboardView.onLetterContact?("x", "a")
        type("so")
        XCTAssertFalse(bar.pinyin.contains("你好"))
    }

    func testRestoredPinyinHasNoNeighbours() {
        proxy.text = "开头 "
        proxy.docID = UUID()
        start()
        tap("nihso", at: 3, neighbor: "a")
        XCTAssertTrue(bar.pinyin.contains("你好"))
        controller.keyboardWillDisappear()
        controller.keyboardWillAppear()
        XCTAssertFalse(bar.preedit.isEmpty)
        XCTAssertFalse(bar.pinyin.contains("你好"))
    }

    // MARK: - R14 收起后保留拼音

    func testKeptPinyinRestoresWithinMinuteAndKeepsExpandedGridClosed() {
        proxy.text = "开头 "
        proxy.docID = UUID()
        start()
        var clock: TimeInterval = 1000
        controller.nowProvider = { clock }
        type("nihao")
        let preedit = bar.preedit
        XCTAssertFalse(preedit.isEmpty)
        XCTAssertFalse(bar.pinyin.isEmpty)
        container.setExpanded(true)
        XCTAssertTrue(container.isExpanded)
        let bodyBefore = proxy.text

        controller.keyboardWillDisappear()
        XCTAssertTrue(bar.preedit.isEmpty)
        XCTAssertFalse(container.isExpanded)

        clock += 30
        controller.keyboardWillAppear()
        XCTAssertEqual(bar.preedit, preedit, "一分钟内同位置恢复拼音")
        XCTAssertFalse(bar.pinyin.isEmpty, "恢复候选")
        XCTAssertEqual(proxy.text, bodyBefore, "恢复不上屏拼音字母")
        XCTAssertFalse(container.isExpanded, "恢复后展开网格保持关闭")
    }

    func testKeptPinyinBoundaryAtSixtySecondsAndDropsAfter() {
        for (elapsed, expectedRestore) in [(60.0, true), (60.1, false)] as [(TimeInterval, Bool)] {
            proxy.text = ""
            proxy.afterText = nil
            proxy.docID = UUID()
            start()
            var clock: TimeInterval = 500
            controller.nowProvider = { clock }
            type("ni")
            controller.keyboardWillDisappear()
            clock += elapsed
            controller.keyboardWillAppear()
            XCTAssertEqual(bar.preedit.isEmpty == false, expectedRestore, "间隔 \(elapsed) 秒")
            controller.keyboardWillDisappear()
        }
    }

    func testKeptPinyinDropsOnTextOrCaretChangeAndRestoresIfDocumentIDRotates() {
        func checkDrop(before: String? = nil, after: String? = nil, restores: Bool) {
            proxy.text = "abc"
            proxy.afterText = "尾"
            proxy.docID = UUID()
            start()
            var clock: TimeInterval = 100
            controller.nowProvider = { clock }
            type("ni")
            controller.keyboardWillDisappear()
            if let before { proxy.text = before }
            if let after { proxy.afterText = after }
            clock += 1
            controller.keyboardWillAppear()
            XCTAssertEqual(bar.preedit.isEmpty == false, restores)
            XCTAssertEqual(proxy.text.hasPrefix("ni"), false, "丢弃时不把拼音上屏")
            controller.keyboardWillDisappear()
            proxy.afterText = nil
        }
        checkDrop(restores: true)
        checkDrop(before: "abcd", restores: false)
        checkDrop(after: "另一个位置", restores: false)

        // documentIdentifier 跨收起变化但光标前后文字不变：仍可恢复。
        proxy.text = "abc"; proxy.afterText = "尾"
        proxy.docID = UUID()
        start()
        type("ni")
        controller.keyboardWillDisappear()
        proxy.docID = UUID()
        controller.keyboardWillAppear()
        XCTAssertFalse(bar.preedit.isEmpty, "documentIdentifier 变化时按光标前后文字判定")
        controller.keyboardWillDisappear()
        proxy.afterText = nil
    }

    func testKeptPinyinDropsWhenLanguageSwitchedOrWordsClearedWhileHiddenAndStaysInMemory() {
        start()
        type("ni")
        controller.keyboardWillDisappear()
        appStore.language = .english
        controller.reloadSettings()
        controller.keyboardWillAppear()
        XCTAssertTrue(bar.preedit.isEmpty, "收起期间切到英文则丢弃")

        appStore.language = .chinese
        start()
        type("ni")
        controller.keyboardWillDisappear()
        container.actions.onLanguage?(.english)
        container.actions.onLanguage?(.chinese)
        controller.keyboardWillAppear()
        XCTAssertTrue(bar.preedit.isEmpty, "收起期间切过英文则丢弃")

        start()
        type("ni")
        controller.keyboardWillDisappear()
        appStore.recordLearnedWordsClear(writable: true)
        controller.keyboardWillAppear()
        XCTAssertTrue(bar.preedit.isEmpty, "收起期间清除已学词语则丢弃")

        // 只保存在内存：进程内存清空（模拟进程被杀）后无法恢复。
        start()
        type("ni")
        controller.keyboardWillDisappear()
        TypistKeyboardController.clearProcessSavedCompositionForTesting()
        controller.keyboardWillAppear()
        XCTAssertTrue(bar.preedit.isEmpty, "进程内存清空后不持久化拼音")
        controller.keyboardWillDisappear()
    }

    func testKeptPinyinSurvivesNewControllerInstanceInSameProcess() {
        proxy.text = "abc "
        proxy.afterText = nil
        proxy.docID = UUID()
        start()
        var clock: TimeInterval = 1000
        controller.nowProvider = { clock }
        type("ni")
        let preedit = bar.preedit
        controller.keyboardWillDisappear()

        // iOS 扩展在重新弹出时会重新走 viewDidLoad 并新建 TypistKeyboardController，但进程还在。
        let newContainer = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 324))
        var settings = keyboardStore
        settings.language = .chinese
        settings.setSoundEnabled(false)
        let second = TypistKeyboardController(host: .keyboardExtension, settings: settings) { [unowned self] in $2(engine) }
        second.nowProvider = { clock }
        second.attach(container: newContainer, proxy: proxy)
        proxy.docID = UUID() // documentIdentifier 在真机收起后也会变，周围文字未变即可
        clock += 2
        second.keyboardWillAppear()
        XCTAssertEqual(newContainer.candidateBar.preedit, preedit, "同一进程内新控制器实例仍能恢复拼音")

        // 模拟进程被杀：进程内内存清空后不再恢复。
        second.keyboardWillDisappear()
        TypistKeyboardController.clearProcessSavedCompositionForTesting()
        let third = TypistKeyboardController(host: .keyboardExtension, settings: settings) { [unowned self] in $2(engine) }
        third.nowProvider = { clock }
        third.attach(container: newContainer, proxy: proxy)
        third.keyboardWillAppear()
        XCTAssertTrue(newContainer.candidateBar.preedit.isEmpty)
    }

    func testKeptPinyinWaitsForLateContextAfterViewWillAppear() {
        proxy.text = "前文 "
        proxy.afterText = "后文"
        proxy.docID = UUID()
        start()
        var clock: TimeInterval = 1000
        controller.nowProvider = { clock }
        type("ni")
        let preedit = bar.preedit
        controller.keyboardWillDisappear()

        clock += 5
        proxy.withholdBefore = true // viewWillAppear 时宿主还没给出 documentContextBeforeInput
        controller.keyboardWillAppear()
        XCTAssertTrue(bar.preedit.isEmpty, "上下文未到时先不恢复也不误上屏")

        clock += 0.2
        proxy.withholdBefore = false
        controller.textDidChange()
        XCTAssertEqual(bar.preedit, preedit, "上下文稍后到达时仍能恢复")

        // 迟到上下文与保存位置不符（光标已移动）则直接丢弃，之后再来上下文也不恢复。
        proxy.text = "前文 "
        proxy.afterText = "后文"
        start()
        controller.nowProvider = { clock }
        type("ni")
        controller.keyboardWillDisappear()
        clock += 1
        proxy.withholdBefore = true
        controller.keyboardWillAppear()
        proxy.text = "别的位置"
        proxy.withholdBefore = false
        controller.textDidChange()
        XCTAssertTrue(bar.preedit.isEmpty, "迟到上下文证明光标位置变了则丢弃")
        proxy.text = "前文 "
        controller.textDidChange()
        XCTAssertTrue(bar.preedit.isEmpty, "一旦判定不符就丢弃，不能来回恢复")
    }

    func testKeptPinyinDocumentIdentifierAndEmptySurroundingRules() {
        func run(before: String, after: String? = nil, saveID: UUID?, appearID: UUID?) -> Bool {
            proxy.text = before
            proxy.afterText = after
            proxy.docID = saveID
            start()
            type("ni")
            controller.keyboardWillDisappear()
            proxy.docID = appearID
            controller.keyboardWillAppear()
            let restored = !bar.preedit.isEmpty
            controller.keyboardWillDisappear()
            proxy.afterText = nil
            proxy.docID = nil
            return restored
        }
        let id1 = UUID(), id2 = UUID()
        XCTAssertFalse(run(before: "", saveID: id1, appearID: id2), "两个空输入框 id 不同则丢弃")
        XCTAssertTrue(run(before: "", saveID: id1, appearID: id1), "同一输入框 id 不变且周围文字为空也恢复")
        XCTAssertFalse(run(before: "", saveID: nil, appearID: nil), "无 id 且周围文字为空则丢弃")
        XCTAssertFalse(run(before: "", saveID: id1, appearID: nil), "一侧无 id 且周围文字为空则丢弃")
        XCTAssertTrue(run(before: "abc", after: "def", saveID: id1, appearID: id2), "id 变了但周围非空文字完全相同则恢复")
    }

    // MARK: - 设置

    func testLearningAndFuzzySettingsRoundTrip() {
        let settings = keyboardStore
        XCTAssertTrue(settings.learnsWords)
        XCTAssertEqual(settings.fuzzyPinyin, [])
        XCTAssertNil(settings.learnedWordsClearedAt)
        settings.learnsWords = false
        settings.fuzzyPinyin = [.nl, .zcs]
        XCTAssertFalse(keyboardStore.learnsWords)
        XCTAssertEqual(keyboardStore.fuzzyPinyin, [.zcs, .nl])
        XCTAssertEqual(local.string(forKey: "clothtype.fuzzyPinyin"), "zl")
        local.set("xnq", forKey: "clothtype.fuzzyPinyin")
        shared.removeObject(forKey: "clothtype.fuzzyPinyin")
        XCTAssertEqual(keyboardStore.fuzzyPinyin, [.nasal])
    }

    // MARK: - 清除的交接

    func testKeyboardClearsOncePerTimestampAndRetriesAfterFailure() {
        var calls = 0, succeeds = false
        func appear() { keyboardStore.applyPendingClear { calls += 1; return succeeds } }
        appear()
        XCTAssertEqual(calls, 0, "没清除过就不清")
        appStore.recordLearnedWordsClear(writable: true)
        appear()
        appear()
        XCTAssertEqual(calls, 2, "失败后下次再试")
        succeeds = true
        appear()
        appear()
        XCTAssertEqual(calls, 3)
        settle()
        appStore.recordLearnedWordsClear(writable: true)
        appear()
        XCTAssertEqual(calls, 4)
    }

    func testClearingInTheKeyboard() {
        appStore.recordLearnedWordsClear(writable: true)
        let before = appStore.learnedWordsClearedAt
        settle()
        // 写不了共享存储：时间不变，但自己刚清过，不必再清一次。
        keyboardStore.recordLearnedWordsClear(writable: false)
        XCTAssertEqual(appStore.learnedWordsClearedAt, before)
        keyboardStore.applyPendingClear { XCTFail(); return true }
        keyboardStore.recordLearnedWordsClear(writable: true)
        XCTAssertNotEqual(appStore.learnedWordsClearedAt, before)
        keyboardStore.applyPendingClear { XCTFail(); return true }
    }

    /// 用户词典是否还记得：清除后 userdb 会重建，用改过的文件时间不可靠，所以看交接标记。
    private var mark: Double { local.double(forKey: "clothtype.learnedWordsClearedMark") }

    func testExtensionAppliesTheAppsClearEvenIfPinyinLoadsLater() {
        appStore.recordLearnedWordsClear(writable: true)
        available = false
        start(.keyboardExtension)
        XCTAssertEqual(mark, 0)
        available = true
        container.onRetryPinyin?()
        XCTAssertEqual(mark, appStore.learnedWordsClearedAt)
    }

    func testAppNeverClearsForItsOwnTimestamp() {
        appStore.recordLearnedWordsClear(writable: true)
        start(.inAppDemo)
        XCTAssertEqual(mark, 0)
    }

    // MARK: - 两次点按

    func testClearNeedsTwoTapsAndReportsTheResult() {
        let view = MachineSettingsView(inApp: false)
        var calls = 0, succeeds = true
        view.actions.onClearWords = { calls += 1; $0(succeeds) }
        var title: String? { view.clearWords.title(for: .normal) }
        view.tapClearWords()
        XCTAssertEqual(title, "再点一次确认清除")
        XCTAssertEqual(calls, 0)
        view.cancelClear()
        XCTAssertEqual(title, "清除已学词语")
        view.tapClearWords()
        XCTAssertEqual(calls, 0, "离开页面后要重新确认")
        view.tapClearWords()
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(title, "已清除")
        succeeds = false
        view.tapClearWords()
        view.tapClearWords()
        XCTAssertEqual(title, "清除失败，请重试")
        view.cancelClear()
        view.tapClearWords()
        settle(3.2)
        XCTAssertEqual(title, "清除已学词语", "3 秒后复原")
        view.tapClearWords()
        XCTAssertEqual(calls, 2)
    }

    func testClearingInTheKeyboardPanelKeepsTypingWorking() {
        start(.keyboardExtension)
        type("ni")
        var cleared = false
        container.actions.onClearWords? { cleared = $0 }
        XCTAssertTrue(cleared)
        XCTAssertEqual(proxy.text, "ni")
        XCTAssertGreaterThan(mark, 0)
        type("nihao")
        XCTAssertEqual(bar.pinyin.first, "你好")
    }

    // MARK: - 设置立即生效

    func testChangingFuzzyOrLearningAppliesAtOnce() {
        start()
        type("ni")
        container.actions.onFuzzy?([.zcs])
        XCTAssertEqual(engine.fuzzy, [.zcs])
        XCTAssertEqual(proxy.text, "ni", "组合按字母上屏")
        XCTAssertEqual(bar.pinyin, [])
        XCTAssertTrue(bar.pinyinRow.isHidden)
        type("cifan")
        XCTAssertEqual(bar.pinyin.first, "吃饭")
        container.actions.onLearnsWords?(false)
        XCTAssertFalse(engine.learns)
        XCTAssertEqual(proxy.text, "nicifan")
    }

    // MARK: - 展开网格

    func testGridOpensOnlyForChineseCandidatesAndKeepsKeyboardHeight() {
        start()
        XCTAssertTrue(bar.expand.isHidden)
        container.setExpanded(true)
        XCTAssertFalse(container.isExpanded)
        type("vvv")
        XCTAssertEqual(bar.expand.isHidden, bar.pinyin.isEmpty)
        for _ in "vvv" { controller.handleKey(FunctionKeyID.delete) }
        type("yi")
        XCTAssertFalse(bar.expand.isHidden)
        XCTAssertEqual(bar.expand.accessibilityLabel, "展开候选")
        container.setExpanded(true)
        XCTAssertTrue(container.isExpanded)
        XCTAssertEqual(bar.expand.accessibilityLabel, "收起候选")
        XCTAssertTrue(container.keyboardView.isHidden, "网格下的键收不到触摸")
        XCTAssertFalse(container.grid.isHidden)
        XCTAssertLessThanOrEqual(container.grid.frame.maxY, container.bounds.height)
        XCTAssertEqual(container.bounds.height, 324)
        XCTAssertGreaterThanOrEqual(bar.touchHeight, 40)
        XCTAssertLessThanOrEqual(container.grid.frame.minY, bar.touchHeight + 1)
        container.grid.layoutIfNeeded()
        XCTAssertFalse(container.grid.visibleCells.isEmpty)
        XCTAssertTrue(container.grid.visibleCells.allSatisfy { $0.frame.height >= 40 })
        container.setExpanded(false)
        XCTAssertFalse(container.keyboardView.isHidden)
        XCTAssertTrue(container.grid.isHidden)
    }

    func testLandscapeTouchHeights() {
        container.frame = CGRect(x: 0, y: 0, width: 844, height: 164)
        start()
        type("yi")
        container.setExpanded(true)
        XCTAssertGreaterThanOrEqual(bar.touchHeight, 32)
        XCTAssertTrue(bar.point(inside: CGPoint(x: 400, y: 31), with: nil))
        XCTAssertTrue(container.grid.visibleCells.allSatisfy { $0.frame.height >= 32 })
    }

    func testLoadingMoreAppendsWithoutMovingTheGrid() {
        start()
        type("yi")
        XCTAssertEqual(bar.pinyin.count, 50)
        container.setExpanded(true)
        container.layoutIfNeeded()
        settle()
        let grid = container.grid
        grid.layoutIfNeeded()
        let count = grid.words.count
        grid.contentOffset.y = grid.contentSize.height - grid.bounds.height
        let offset = grid.contentOffset
        grid.layoutIfNeeded()
        settle()
        XCTAssertGreaterThan(grid.words.count, count)
        XCTAssertEqual(grid.contentOffset, offset)
        XCTAssertEqual(grid.words, engine.state.candidates)
        XCTAssertEqual(bar.pinyin, engine.state.candidates)
        // 后来加载的候选照常点选。
        let index = grid.words.count - 1
        let word = grid.words[index]
        container.onPinyinCandidate?(index)
        XCTAssertEqual(proxy.text, word)
        XCTAssertFalse(container.isExpanded, "组合结束即收起")
    }

    /// 几千个候选，屏上仍只有看得见的那些单元格。
    func testThousandsOfCandidatesReuseCells() {
        start()
        type("yi")
        container.setExpanded(true)
        let grid = container.grid
        grid.show((0..<3000).map { "候选\($0)" }, restart: true)
        for step in 0...40 {
            grid.layoutIfNeeded()
            grid.contentOffset.y = (grid.contentSize.height - grid.bounds.height) * CGFloat(step) / 40
        }
        grid.layoutIfNeeded()
        XCTAssertFalse(grid.visibleCells.isEmpty)
        XCTAssertLessThan(grid.subviews.filter { $0 is CandidateCell }.count, 150)
    }

    func testBarLoadsMoreNearItsEnd() {
        start()
        type("yi")
        settle()
        let row = bar.pinyinRow
        row.layoutIfNeeded()
        row.contentOffset.x = row.contentSize.width - row.bounds.width
        let offset = row.contentOffset
        row.layoutIfNeeded()
        settle()
        XCTAssertGreaterThan(bar.pinyin.count, 50)
        XCTAssertEqual(row.contentOffset, offset)
    }

    func testPartialSelectionKeepsTheGridOpenAtTheTop() throws {
        start()
        type("nihao")
        container.setExpanded(true)
        container.grid.contentOffset.y = 20
        let single = try XCTUnwrap(bar.pinyin.firstIndex(of: "你"))
        container.onPinyinCandidate?(single)
        XCTAssertTrue(container.isExpanded)
        XCTAssertEqual(container.grid.contentOffset.y, 0)
        XCTAssertEqual(container.grid.words, engine.state.candidates)
        XCTAssertTrue(container.grid.words.contains("好"))
    }

    func testGridClosesWithLanguageSettingsAndDisappearance() {
        start()
        func open() {
            type("ni")
            container.setExpanded(true)
            XCTAssertTrue(container.isExpanded)
        }
        open()
        controller.handleKey(FunctionKeyID.language)
        XCTAssertFalse(container.isExpanded)
        controller.handleKey(FunctionKeyID.language)
        open()
        container.setSettingsPanel(visible: true)
        XCTAssertFalse(container.isExpanded)
        XCTAssertTrue(container.keyboardView.isHidden)
        container.setSettingsPanel(visible: false)
        XCTAssertFalse(container.keyboardView.isHidden)
        engine.reset()
        open()
        controller.keyboardWillDisappear()
        XCTAssertFalse(container.isExpanded)
        XCTAssertFalse(container.keyboardView.isHidden)
    }

    // MARK: - 不可用与重试

    func testUnavailablePinyinSaysSoTypesLettersAndRetries() {
        available = false
        start()
        XCTAssertFalse(bar.retry.isHidden)
        XCTAssertEqual(bar.retry.title(for: .normal), "中文暂不可用，点此重试")
        XCTAssertTrue(bar.words.allSatisfy(\.isHidden))
        type("ni")
        XCTAssertEqual(proxy.text, "ni")
        container.onRetryPinyin?()
        XCTAssertFalse(bar.retry.isHidden, "再次失败仍可重试")
        available = true
        container.onRetryPinyin?()
        XCTAssertTrue(bar.retry.isHidden)
        type("hao")
        XCTAssertEqual(bar.pinyin.first, "好")
        controller.handleKey(FunctionKeyID.space)
        XCTAssertEqual(proxy.text, "ni好")
    }

    func testEnglishNeverShowsTheChineseMessage() {
        available = false
        start()
        controller.handleKey(FunctionKeyID.language)
        XCTAssertTrue(bar.retry.isHidden)
    }

    /// 初始化失败后在同一进程里重试：librime 是进程级的。目录与共用引擎相同，免得改掉它的路径。
    func testEngineCanBeCreatedAfterAFailedInitialisation() throws {
        let empty = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data().write(to: empty)
        defer { try? FileManager.default.removeItem(at: empty) }
        XCTAssertNil(PinyinEngine(dataDirectory: PinyinEngineTests.data, userDirectory: empty))
        let retried = try XCTUnwrap(PinyinEngine(dataDirectory: PinyinEngineTests.data,
                                                 userDirectory: PinyinEngineTests.user))
        XCTAssertTrue(retried.type("n"))
        XCTAssertFalse(retried.state.candidates.isEmpty)
        retried.reset()
    }
}

/// R42：引擎还在后台加载时键盘照常可用，扣住的键加载完按原顺序补打。
final class PinyinLoadingTests: XCTestCase {
    private let suite = "typeball.tests.loading"
    private var engine: PinyinEngine!
    private let buffer = TextBuffer()
    private let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 324))
    private var controller: TypistKeyboardController!
    /// 测试说加载完才加载完。
    private var finish: ((PinyinEngine?) -> Void)?

    override func setUpWithError() throws {
        engine = try XCTUnwrap(PinyinEngineTests.engine)
        UserDefaults.standard.removePersistentDomain(forName: suite)
        TypistKeyboardController.clearProcessSavedCompositionForTesting()
        // 空输入框要有文档标识，留着的组词才认得回来（R14.3）。
        buffer.documentID = UUID()
    }

    override func tearDown() {
        engine.configure(learns: true, fuzzy: [])
        engine.reset()
        UserDefaults.standard.removePersistentDomain(forName: suite)
        TypistKeyboardController.clearProcessSavedCompositionForTesting()
        super.tearDown()
    }

    private var settings: KeyboardSettings {
        let defaults = UserDefaults(suiteName: suite)!
        return KeyboardSettings(local: defaults, shared: defaults)
    }
    private var bar: CandidateBarView { container.candidateBar }

    private func start(ready: Bool = false, host: TypistKeyboardController.Host = .inAppDemo) {
        var stored = settings
        stored.language = .chinese
        stored.setSoundEnabled(false)
        // 不记词：两遍打字的候选顺序才一样。
        stored.learnsWords = false
        engine.configure(learns: false, fuzzy: [])
        engine.reset()
        buffer.text = ""
        finish = nil
        controller = TypistKeyboardController(host: host, settings: stored) { [unowned self] _, _, done in
            if ready { done(engine) } else { finish = done }
        }
        controller.attach(container: container, proxy: buffer)
    }

    private func press(_ keys: String) {
        for key in keys.split(separator: " ").map(String.init) {
            switch key {
            case "repeat": controller.handleDeleteRepeat()
            case let key where key.hasPrefix("hold:"): container.keyboardView.onSymbolReplace?(String(key.dropFirst(5)))
            default: controller.handleKey(key)
            }
        }
    }

    // MARK: - R41

    func testDigitMarkFollowsTheNextKey() {
        for (script, expected) in [
            ("numbers 3 . 1 4", "3.14"),
            ("numbers 1 0 : 3 0", "10:30"),
            ("numbers 3 0 , letters r a n space", "30，然"),
            ("numbers 3 0 , return", "30，\n"),
            ("numbers 3 0 , ?", "30，？"),
            ("numbers 3 0 , space letters a", "30, "),
            ("numbers 1 . letters n i space", "1.你"),
            ("numbers 3 0 , letters numbers letters a", "30，"),
            ("numbers 3 0 , delete letters a", "30"),
            ("numbers 3 0 , language a language", "30,a"),
            ("numbers 3 0 , letters q hold:5", "30,5"),
            ("numbers 3 0 , letters q hold:!", "30，！"),
        ] {
            start(ready: true)
            press(script)
            XCTAssertEqual(buffer.text, expected, script)
            start()
            press(script)
            finish?(engine)
            XCTAssertEqual(buffer.text, expected, "加载中：" + script)
        }
    }

    func testDigitMarkIsLeftAloneAfterTheUserMovedOrTheHostEdited() {
        start(ready: true)
        press("numbers 3 0 , letters")
        buffer.text = "改过30,"
        controller.textDidChange()
        buffer.text = "30,"
        press("a")
        XCTAssertEqual(buffer.text, "30,")

        // 宿主没回调时，前文对不上也不动。
        start(ready: true)
        press("numbers 3 0 , letters")
        buffer.text = "别处"
        press("a")
        XCTAssertEqual(buffer.text, "别处")

        start(ready: true)
        press("numbers 3 0 , letters")
        buffer.documentID = UUID()
        press("a")
        XCTAssertEqual(buffer.text, "30,")

        start(ready: true)
        press("numbers 3 0 , letters")
        controller.pasteOffered("12", sensitive: false)
        XCTAssertEqual(buffer.text, "30,12")
        start(ready: true)
        press("numbers 3 0 , letters")
        controller.pasteOffered("元", sensitive: false)
        XCTAssertEqual(buffer.text, "30，元")
    }

    // MARK: - R43

    /// 经界面走一遍：点「恢复」撤回刚记住的词；普通退格从不撤回。
    func testOnlyRestoreTakesBackTheLearnedWord() {
        for restore in [true, false] {
            XCTAssertTrue(engine.clearLearnedWords())
            var stored = settings
            stored.language = .chinese
            stored.setSoundEnabled(false)
            stored.learnsWords = true
            buffer.text = ""
            controller = TypistKeyboardController(host: .inAppDemo, settings: stored) { [unowned self] _, _, done in
                engine.configure(learns: true, fuzzy: [])
                done(engine)
            }
            controller.attach(container: container, proxy: buffer)
            let word = "p a n g q i u z h e"
            press(word)
            let before = bar.pinyin
            // 逐字挑靠后的单字，直到上屏。
            while !bar.preedit.isEmpty {
                let singles = bar.pinyin.indices.filter { bar.pinyin[$0].count == 1 }
                container.onPinyinCandidate?(singles[min(6, singles.count - 1)])
            }
            if restore { controller.restoreCandidate() } else { press("delete delete delete") }
            engine.reset()
            // 别的词上屏后，librime 才把上一次的记忆写死。
            buffer.text = ""
            controller.attach(container: container, proxy: buffer)
            press("return n i h a o space")
            buffer.text = ""
            press(word)
            XCTAssertEqual(bar.pinyin == before, restore)
            engine.reset()
        }
        XCTAssertTrue(engine.clearLearnedWords())
    }

    func testRestoreBringsBackThePinyinAfterSpaceTapAndPunctuation() {
        for finishing in ["space", ",", "numbers 3", "tap"] {
            start(ready: true)
            press("n i h a o")
            let shown = bar.pinyin
            if finishing == "tap" { container.onPinyinCandidate?(0) } else { press(finishing) }
            XCTAssertFalse(buffer.text.isEmpty, finishing)
            XCTAssertEqual(bar.undoTitle, "恢复 nihao", finishing)
            controller.restoreCandidate()
            XCTAssertEqual(buffer.text, "", finishing)
            XCTAssertEqual(bar.preedit, "ni hao", finishing)
            XCTAssertEqual(bar.pinyin, shown, finishing)
            XCTAssertNil(bar.undoTitle)
            press("space")
            XCTAssertEqual(buffer.text, "你好", finishing)
        }
    }

    /// 只覆盖一部分拼音的候选不上屏；最后上屏后恢复的是整串拼音，之前的逐词选择不保留。
    func testRestoreAfterAPartialSelectionBringsBackAllLetters() {
        start(ready: true)
        press("n i h a o")
        let all = bar.pinyin
        container.onPinyinCandidate?(all.firstIndex(of: "你")!)
        XCTAssertEqual(buffer.text, "")
        XCTAssertNil(bar.undoTitle)
        press("space")
        XCTAssertEqual(bar.undoTitle, "恢复 nihao")
        controller.restoreCandidate()
        XCTAssertEqual(buffer.text, "")
        XCTAssertEqual(bar.preedit, "ni hao")
        XCTAssertEqual(bar.pinyin, all)
    }

    func testNothingToRestoreAfterRawCommitsOrPlainPunctuation() {
        for script in ["n i return", "n i language", ",", "numbers 3 ."] {
            start(ready: true)
            press(script)
            XCTAssertNil(bar.undoTitle, script)
        }
    }

    func testRestoreGoesAwayAndNeverTouchesOtherText() {
        start(ready: true)
        press("n i space delete")
        XCTAssertNil(bar.undoTitle)
        XCTAssertEqual(buffer.text, "")

        start(ready: true)
        press("n i space")
        press("w")
        XCTAssertNil(bar.undoTitle)

        start(ready: true)
        press("n i space")
        buffer.text = "别处"
        controller.restoreCandidate()
        XCTAssertEqual(buffer.text, "别处")
        XCTAssertNil(bar.undoTitle)

        start(ready: true)
        press("n i space")
        buffer.documentID = UUID()
        controller.textDidChange()
        XCTAssertNil(bar.undoTitle)

        start(ready: true)
        buffer.secure = true
        press("n i space")
        XCTAssertNil(bar.undoTitle)
        buffer.secure = false
    }

    // MARK: - R44

    private var next: [String] { controller.candidateItems.map(\.word) }
    private func table(_ context: String) -> [String] { engine.nextTable!.nextWords(after: context) }

    func testNextWordsFollowACommitAndChain() {
        start(ready: true)
        press("n i h a o space")
        XCTAssertFalse(next.isEmpty)
        XCTAssertEqual(next, table("你好"))
        // 恢复按钮占第一格，后续词排在后面。
        XCTAssertEqual(bar.undoTitle, "恢复 nihao")
        XCTAssertEqual(bar.words[1].currentTitle, next[0])
        XCTAssertEqual(bar.words[2].currentTitle, next[1])

        var text = "你好"
        for _ in 0..<2 {
            text += next[0]
            controller.selectCandidate(at: 0)
            XCTAssertEqual(buffer.text, text, "整个上屏，不加空格")
            XCTAssertEqual(next, table(text))
            XCTAssertNil(bar.undoTitle)
        }
        XCTAssertFalse(next.isEmpty)
        XCTAssertEqual(bar.words[0].currentTitle, next[0])
        press("space")
        XCTAssertEqual(buffer.text, text + " ", "空格还是空格")
        XCTAssertEqual(next, [])
    }

    func testNextWordsHideWhileComposingAndOnStopRows() {
        start(ready: true)
        buffer.text = "中国"
        controller.textDidChange()
        XCTAssertFalse(next.isEmpty)
        press("n")
        XCTAssertEqual(next, [])
        press("delete")
        XCTAssertEqual(next, table("中国"))
        press("numbers")
        XCTAssertNotEqual(next, table("中国"))
        press("letters")
        XCTAssertEqual(next, table("中国"))
        for text in ["中国人", "中国。", "abc"] {
            buffer.text = text
            controller.textDidChange()
            XCTAssertEqual(next, [], text)
        }
        XCTAssertEqual(bar.words[0].currentTitle ?? "", "")
    }

    func testNoNextWordsInSecureOrAddressFields() {
        for type: UIKeyboardType? in [nil, .URL, .emailAddress, .asciiCapable, .numberPad] {
            buffer.secure = type == nil
            buffer.keyboardType = type ?? .default
            start(ready: true)
            if type != nil { press("language") }
            press("letters")
            buffer.text = "中国"
            controller.textDidChange()
            XCTAssertEqual(next, [], "\(String(describing: type))")
        }
    }

    func testNoNextWordsWithoutTheTable() {
        let kept = engine.nextTable
        engine.nextTable = nil
        defer { engine.nextTable = kept }
        start(ready: true)
        press("n i h a o space")
        XCTAssertEqual(buffer.text, "你好")
        XCTAssertEqual(next, [])
        XCTAssertEqual(bar.undoTitle, "恢复 nihao")
    }

    func testHeldKeysEndUpAsIfTheEngineHadBeenReady() {
        for script in [
            "n i h a o space w o",
            "n i numbers , letters h a o numbers . letters m a delete space",
            "x i numbers ' letters a n return",
            "n i h a o delete delete delete space delete",
            "w o hold:, z hold:.",
            "n i space h a o space delete repeat repeat",
            "numbers . letters n i space space numbers 1 2 space",
            "n i shift h a o space",
        ] {
            start(ready: true)
            press(script)
            let expected = (buffer.text, bar.preedit, bar.pinyin)
            start()
            press(script)
            finish?(engine)
            XCTAssertEqual(buffer.text, expected.0, script)
            XCTAssertEqual(bar.preedit, expected.1, script)
            XCTAssertEqual(bar.pinyin, expected.2, script)
        }
    }

    func testHeldLettersAreShownWhileLoading() {
        start()
        XCTAssertFalse(bar.isUnavailable, "加载中不是不可用")
        press("n i h a o")
        XCTAssertEqual(bar.preedit, "nihao")
        XCTAssertTrue(bar.pinyin.isEmpty)
        XCTAssertEqual(buffer.text, "")
        press("delete")
        XCTAssertEqual(bar.preedit, "niha")
    }

    func testFailureTypesEveryHeldKey() {
        start()
        press("n i h a o space space n i")
        finish?(nil)
        XCTAssertEqual(buffer.text, "nihao  ni")
        XCTAssertTrue(bar.preedit.isEmpty)
        XCTAssertTrue(bar.isUnavailable)
        // 重试同样先扣住。
        container.onRetryPinyin?()
        XCTAssertFalse(bar.isUnavailable)
        press("space w o")
        finish?(engine)
        XCTAssertEqual(bar.preedit, "wo")
    }

    func testLanguageKeyCommitsHeldLettersAsTyped() {
        start()
        press("n i language")
        XCTAssertEqual(buffer.text, "ni")
        XCTAssertTrue(bar.preedit.isEmpty)
        finish?(engine)
        XCTAssertEqual(buffer.text, "ni")
    }

    func testMovedCursorAndAnotherFieldDropHeldKeys() {
        start()
        press("n i")
        buffer.text = "别处"
        controller.textDidChange()
        XCTAssertTrue(bar.preedit.isEmpty)
        finish?(engine)
        XCTAssertEqual(buffer.text, "别处")

        // 宿主没来得及回调，加载完时再比一次。
        start()
        press("n i")
        buffer.documentID = UUID()
        finish?(engine)
        XCTAssertEqual(buffer.text, "")
        XCTAssertTrue(bar.preedit.isEmpty)
    }

    func testDismissedWhileLoadingKeepsHeldLettersLikeAComposition() {
        for ready in [false, true] {
            start(host: .keyboardExtension)
            press("n i")
            controller.keyboardWillDisappear()
            XCTAssertTrue(bar.preedit.isEmpty)
            if ready { finish?(engine) }
            XCTAssertEqual(buffer.text, "")
            controller.keyboardWillAppear()
            XCTAssertEqual(bar.preedit, "ni", "ready=\(ready)")
            if !ready { finish?(engine) }
            XCTAssertEqual(bar.pinyin.first, "你")
            press("space")
            XCTAssertEqual(buffer.text, "你")
            TypistKeyboardController.clearProcessSavedCompositionForTesting()
        }
    }

    func testNewControllerKeepsACompositionUntilItsEngineArrives() {
        start(ready: true, host: .keyboardExtension)
        press("n i")
        controller.keyboardWillDisappear()
        start(host: .keyboardExtension)
        controller.keyboardWillAppear()
        finish?(engine)
        XCTAssertEqual(bar.preedit, "ni")
    }

    func testHeldLettersAreNotKeptForASecureField() {
        start(host: .keyboardExtension)
        press("n i")
        buffer.secure = true
        controller.keyboardWillDisappear()
        buffer.secure = false
        controller.keyboardWillAppear()
        finish?(engine)
        XCTAssertTrue(bar.preedit.isEmpty)
    }

    func testClearingWhileLoadingWaitsAndNeverSucceedsWithoutAnEngine() {
        var waiting: [(PinyinEngine?) -> Void] = []
        controller = TypistKeyboardController(host: .inAppDemo, settings: settings) { _, _, done in waiting.append(done) }
        controller.attach(container: container, proxy: buffer)
        var result: Bool?
        container.actions.onClearWords? { result = $0 }
        XCTAssertNil(result)
        waiting.forEach { $0(nil) }
        XCTAssertEqual(result, false)
    }

    func testOverlappingLoadsJoinAndFailuresAreNotCached() {
        let lock = NSLock()
        var made = 0
        var next: PinyinEngine?
        let loader = PinyinLoader { _, _ in
            lock.lock(); defer { lock.unlock() }
            made += 1
            return next
        }
        func twice() -> [PinyinEngine?] {
            var results: [PinyinEngine?] = []
            let done = expectation(description: "loaded")
            done.expectedFulfillmentCount = 2
            for _ in 0..<2 {
                loader.load(learns: false, fuzzy: []) { results.append($0); done.fulfill() }
            }
            wait(for: [done], timeout: 10)
            return results
        }
        XCTAssertEqual(twice().compactMap { $0 }.count, 0)
        XCTAssertEqual(made, 1)
        next = engine
        XCTAssertEqual(twice().compactMap { $0 }.count, 2)
        XCTAssertEqual(made, 2)
        var immediate = false
        loader.load(learns: false, fuzzy: []) { immediate = $0 === self.engine }
        XCTAssertTrue(immediate)
    }

    func testRealEngineIsMadeOffTheMainThreadAndUsedOnIt() {
        let loader = PinyinLoader { learns, fuzzy in
            XCTAssertFalse(Thread.isMainThread)
            return PinyinEngine(dataDirectory: PinyinEngineTests.data, userDirectory: PinyinEngineTests.user,
                                learns: learns, fuzzy: fuzzy)
        }
        let done = expectation(description: "loaded")
        var loaded: PinyinEngine?
        loader.load(learns: false, fuzzy: [.nl]) {
            XCTAssertTrue(Thread.isMainThread)
            loaded = $0
            done.fulfill()
        }
        wait(for: [done], timeout: 30)
        XCTAssertEqual(loaded?.learns, false)
        "nihao".forEach { _ = loaded?.type($0) }
        XCTAssertEqual(loaded?.commitFirst(), "你好")
    }
}
