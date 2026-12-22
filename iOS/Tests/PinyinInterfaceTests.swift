import UIKit
import XCTest

private final class FakeProxy: TypistTextProxy {
    var text = ""
    var contextBefore: String? { text }
    var autocapitalizationType: UITextAutocapitalizationType { .none }
    func moveCursor(by steps: Int) {}
    func insertText(_ new: String) { text += new }
    func deleteBackward() { _ = text.popLast() }
}

/// 设置项、清除交接、候选栏与展开网格、不可用与重试。引擎与 PinyinEngineTests 共用。
final class PinyinInterfaceTests: XCTestCase {
    private let sharedSuite = "clothtype.tests.ui.shared"
    private let localSuite = "clothtype.tests.ui.local"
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
        controller = TypistKeyboardController(host: host, settings: settings) { [unowned self] in
            available ? engine : nil
        }
        controller.attach(container: container, proxy: proxy)
        container.layoutIfNeeded()
    }

    private func type(_ text: String) { for c in text { controller.handleKey(String(c)) } }
    private var bar: CandidateBarView { container.candidateBar }
    /// 让 willDisplay 排到下一轮的“快到末尾”执行。
    private func settle(_ seconds: TimeInterval = 0.05) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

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
        view.onClearWords = { calls += 1; return succeeds }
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
        XCTAssertEqual(container.onClearWords?(), true)
        XCTAssertEqual(proxy.text, "ni")
        XCTAssertGreaterThan(mark, 0)
        type("nihao")
        XCTAssertEqual(bar.pinyin.first, "你好")
    }

    // MARK: - 设置立即生效

    func testChangingFuzzyOrLearningAppliesAtOnce() {
        start()
        type("ni")
        container.onFuzzy?([.zcs])
        XCTAssertEqual(engine.fuzzy, [.zcs])
        XCTAssertEqual(proxy.text, "ni", "组合按字母上屏")
        XCTAssertEqual(bar.pinyin, [])
        XCTAssertTrue(bar.pinyinRow.isHidden)
        type("cifan")
        XCTAssertEqual(bar.pinyin.first, "吃饭")
        container.onLearnsWords?(false)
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
