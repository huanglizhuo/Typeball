import UIKit
import XCTest

final class UXFlowPolishTests: XCTestCase {
    private func makeSettings() -> (KeyboardSettings, UserDefaults, UserDefaults, () -> Void) {
        let names = (0..<2).map { _ in "typeball.tests.ux.\(UUID().uuidString)" }
        let local = UserDefaults(suiteName: names[0])!
        let shared = UserDefaults(suiteName: names[1])!
        let settings = KeyboardSettings(local: local, shared: shared)
        let cleanup = {
            names.forEach { UserDefaults().removePersistentDomain(forName: $0) }
        }
        return (settings, local, shared, cleanup)
    }

    private func collect<T: UIView>(_ type: T.Type, in node: UIView) -> [T] {
        var found = (node as? T).map { [$0] } ?? []
        for sub in node.subviews { found += collect(type, in: sub) }
        return found
    }

    // MARK: - A2

    func testRecordKeyboardUsedIsThrottled() {
        let (settings, _, _, cleanup) = makeSettings()
        defer { cleanup() }
        XCTAssertNil(settings.lastKeyboardUsedAt)
        settings.recordKeyboardUsed(now: 100)
        XCTAssertEqual(settings.lastKeyboardUsedAt, 100)
        settings.recordKeyboardUsed(now: 103)
        XCTAssertEqual(settings.lastKeyboardUsedAt, 100, "5 秒内节流不重写")
        settings.recordKeyboardUsed(now: 106)
        XCTAssertEqual(settings.lastKeyboardUsedAt, 106)
    }

    // MARK: - A3

    func testSwitchHintMentionsLanguageKey() {
        let bar = CandidateBarView(frame: CGRect(x: 0, y: 0, width: 390, height: 38))
        XCTAssertTrue(bar.showSwitchHint())
        let texts = collect(UILabel.self, in: bar).compactMap(\.text)
        XCTAssertTrue(texts.contains("长按中/英键换输入法"), "提示文案应引导长按中/英键：\(texts)")
    }

    // MARK: - A4 & A7

    func testKeyboardPanelQuickControlsSyncBidirectionallyAndShowRestrictedSound() throws {
        let (settings, _, _, cleanup) = makeSettings()
        defer { cleanup() }
        let view = MachineSettingsView(inApp: false)
        view.showsClipboard = true
        let table = try XCTUnwrap(view.subviews.compactMap { $0 as? UITableView }.first)
        XCTAssertNil(view.tableView(table, titleForHeaderInSection: 0))
        view.display(settings)

        var soundChanges: [Bool] = []
        var hapticChanges: [Bool] = []
        var nineKeyChanges: [Bool] = []
        var themes: [KeyboardTheme] = []
        var clipboardOpened = 0
        view.actions.onSound = { soundChanges.append($0) }
        view.actions.onHaptics = { hapticChanges.append($0) }
        view.actions.onNineKey = { nineKeyChanges.append($0) }
        view.actions.onTheme = { themes.append($0) }
        view.actions.onOpenClipboard = { clipboardOpened += 1 }

        view.quickSound.sendActions(for: .touchUpInside)
        view.quickHaptics.sendActions(for: .touchUpInside)
        view.quickLayout.sendActions(for: .touchUpInside)
        view.quickTheme.sendActions(for: .touchUpInside)
        view.quickClipboard.sendActions(for: .touchUpInside)

        XCTAssertEqual(soundChanges, [false])
        XCTAssertEqual(hapticChanges, [false])
        XCTAssertEqual(nineKeyChanges, [true])
        XCTAssertEqual(themes, [.light])
        XCTAssertEqual(clipboardOpened, 1)

        // 原生开关反向同步到快捷磁贴
        let toggles = (0..<view.numberOfSections(in: table)).flatMap { s in
            (0..<view.tableView(table, numberOfRowsInSection: s)).flatMap { r in
                collect(UISwitch.self, in: view.tableView(table, cellForRowAt: IndexPath(row: r, section: s)))
            }
        }
        let soundSwitch = try XCTUnwrap(toggles.first { $0.accessibilityLabel == "按键音" })
        soundSwitch.setOn(true, animated: false)
        soundSwitch.sendActions(for: .valueChanged)
        XCTAssertTrue(view.quickSound.accessibilityTraits.contains(.selected))

        // A7: 无完全访问且开启声音时显示受限态而不是高亮开启态
        view.setSoundRestricted(true)
        XCTAssertEqual(view.quickSound.accessibilityLabel, "需完全访问")
        XCTAssertFalse(view.quickSound.accessibilityTraits.contains(.selected))
        view.setSoundRestricted(false)
        XCTAssertEqual(view.quickSound.accessibilityLabel, "按键音")
        XCTAssertTrue(view.quickSound.accessibilityTraits.contains(.selected))
    }

    func testClipboardEmptyStateOffersOneTapEnableHistory() {
        let view = ClipboardListView(frame: CGRect(x: 0, y: 0, width: 390, height: 220))
        var enabledCount = 0
        view.onEnableHistory = { enabledCount += 1 }
        view.show([], history: false)
        view.layoutIfNeeded()
        XCTAssertFalse(view.enableHistory.isHidden)
        XCTAssertEqual(view.enableHistory.accessibilityIdentifier, "clipboard.enableHistory")
        view.enableHistory.sendActions(for: .touchUpInside)
        XCTAssertEqual(enabledCount, 1)
        view.show([], history: true)
        XCTAssertTrue(view.enableHistory.isHidden)
    }

    func testInAppSettingsIncludesGesturesLink() throws {
        let view = MachineSettingsView(inApp: true)
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 2400)
        view.layoutIfNeeded()
        let table = try XCTUnwrap(view.subviews.compactMap { $0 as? UITableView }.first)
        table.layoutIfNeeded()
        let lastSection = view.numberOfSections(in: table) - 1
        let cells = (0..<view.tableView(table, numberOfRowsInSection: lastSection)).map {
            view.tableView(table, cellForRowAt: IndexPath(row: $0, section: lastSection))
        }
        guard let index = cells.firstIndex(where: { $0.accessibilityIdentifier == "settings.gestures" }) else {
            return XCTFail("设置页缺少手势与技巧入口")
        }
        let targetPath = IndexPath(row: index, section: lastSection)
        table.scrollToRow(at: targetPath, at: .bottom, animated: false)
        table.layoutIfNeeded()
        var opened = false
        view.actions.onOpenGestures = { opened = true }
        view.tableView(table, didSelectRowAt: targetPath)
        XCTAssertTrue(opened)
    }

    // MARK: - A5

    func testWordDeleteHintShowsOnceAfterFiveConsecutiveDeletesWithinFourSeconds() {
        let (settings, _, _, cleanup) = makeSettings()
        defer { cleanup() }
        var settingsCopy = settings
        settingsCopy.language = .chinese
        settingsCopy.setSoundEnabled(false)
        XCTAssertFalse(settingsCopy.wordDeleteHintSeen)

        let buffer = TextBuffer()
        buffer.text = "一二三四五六七"
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 258))
        // 保持加载中状态（不返回 nil），避免候选栏被“中文暂不可用”重试按钮占用。
        let controller = TypistKeyboardController(host: .keyboardExtension, settings: settingsCopy, pinyin: { _, _, _, _ in })
        var now: TimeInterval = 100
        controller.nowProvider = { now }
        controller.fullAccessProvider = { true }
        controller.hapticFeedback = {}
        controller.attach(container: container, proxy: buffer)
        controller.keyboardWillAppear()

        for step in 0..<4 {
            now = 100 + TimeInterval(step) * 0.5
            controller.handleKey(FunctionKeyID.delete)
            XCTAssertFalse(settings.wordDeleteHintSeen)
        }
        now = 102.0
        controller.handleKey(FunctionKeyID.delete)
        XCTAssertTrue(settings.wordDeleteHintSeen)
        let labels = collect(UILabel.self, in: container.candidateBar).compactMap(\.text)
        XCTAssertTrue(labels.contains("在 ⌫ 上左滑可按词删除"), "应展示退格按词删除轻提示：\(labels)")
        controller.keyboardWillDisappear()
    }

    func testWordDeleteHintDoesNotTriggerWhenSpreadPastFourSeconds() {
        let (settings, _, _, cleanup) = makeSettings()
        defer { cleanup() }
        var settingsCopy = settings
        settingsCopy.language = .chinese
        settingsCopy.setSoundEnabled(false)

        let buffer = TextBuffer()
        buffer.text = "一二三四五六七"
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 258))
        let controller = TypistKeyboardController(host: .keyboardExtension, settings: settingsCopy, pinyin: { $3(nil) })
        var now: TimeInterval = 100
        controller.nowProvider = { now }
        controller.fullAccessProvider = { true }
        controller.hapticFeedback = {}
        controller.attach(container: container, proxy: buffer)
        controller.keyboardWillAppear()

        for step in 0..<5 {
            now = 100 + TimeInterval(step) * 1.2
            controller.handleKey(FunctionKeyID.delete)
        }
        XCTAssertFalse(settings.wordDeleteHintSeen)
        controller.keyboardWillDisappear()
    }

    // MARK: - A6

    func testTrialPaperFillSampleVisibilityAndAction() throws {
        let editor = UITextView()
        let paper = TrialPaperView(editor: editor)
        paper.frame = CGRect(x: 0, y: 0, width: 390, height: 300)
        paper.layoutIfNeeded()
        let button = try XCTUnwrap(collect(UIButton.self, in: paper).first { $0.accessibilityIdentifier == "trial.fillSample" })
        XCTAssertFalse(button.isHidden)
        var tapped = 0
        paper.onFillSample = { tapped += 1 }
        button.sendActions(for: .touchUpInside)
        XCTAssertEqual(tapped, 1)

        paper.setComposing(true)
        XCTAssertTrue(button.isHidden)
        paper.setComposing(false)
        XCTAssertFalse(button.isHidden)

        paper.loadDraft("你好", selection: NSRange(location: 2, length: 0))
        XCTAssertTrue(button.isHidden)
    }

    // MARK: - A7

    func testFullAccessHintAppearsAtMostTwice() {
        let (settings, _, _, cleanup) = makeSettings()
        defer { cleanup() }
        var settingsCopy = settings
        settingsCopy.language = .chinese
        settingsCopy.setSoundEnabled(true)
        XCTAssertEqual(settingsCopy.fullAccessHintCount, 0)

        let buffer = TextBuffer()
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 258))
        let controller = TypistKeyboardController(host: .keyboardExtension, settings: settingsCopy,
                                                  deferPinyinLoad: true, pinyin: { _, _, _, _ in })
        controller.fullAccessProvider = { false }
        controller.hapticFeedback = {}
        controller.attach(container: container, proxy: buffer)

        controller.keyboardWillAppear()
        XCTAssertEqual(controller.settings.fullAccessHintCount, 1)
        let labels = collect(UILabel.self, in: container.candidateBar).compactMap(\.text)
        XCTAssertTrue(labels.contains("开启完全访问以启用击键声"))
        controller.keyboardWillDisappear()

        controller.keyboardWillAppear()
        XCTAssertEqual(controller.settings.fullAccessHintCount, 2)
        controller.keyboardWillDisappear()

        controller.keyboardWillAppear()
        XCTAssertEqual(controller.settings.fullAccessHintCount, 2, "最多提示 2 次")
        controller.keyboardWillDisappear()
    }
}
