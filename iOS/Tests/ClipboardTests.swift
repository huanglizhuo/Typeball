import UIKit
import XCTest

/// R32 剪贴板：什么时候提供、一步撤销、历史的上限与文件。
final class ClipboardTests: XCTestCase {
    private let suite = "typeball.tests.clipboard"
    private let buffer = TextBuffer()
    private let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 258))
    private var controller: TypistKeyboardController!
    private var history: ClipboardHistory!
    private var clock: TimeInterval = 1000
    private var pasteboard = (changeCount: 1, hasText: true)
    private var reads = 0
    private var fullAccess = true
    private var store: UserDefaults { UserDefaults(suiteName: suite)! }
    private var settings: KeyboardSettings { KeyboardSettings(suiteName: suite) }

    override func setUp() {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        history = ClipboardHistory(file: FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("clipboard.json"))
    }
    override func tearDown() {
        controller?.keyboardWillDisappear()
        history.clear()
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    private func start(_ host: TypistKeyboardController.Host = .keyboardExtension, history on: Bool = false) {
        var settings = settings
        settings.language = .english
        settings.clipboardHistory = on
        settings.setSoundEnabled(false)
        controller = TypistKeyboardController(host: host, settings: settings, pinyin: { $3(nil) })
        controller.pasteboardState = { [unowned self] in reads += 1; return pasteboard }
        controller.clipboardOffer = ClipboardOffer(store: store)
        controller.clipboardHistory = history
        controller.clipboardNow = { [unowned self] in clock }
        controller.fullAccessProvider = { [unowned self] in fullAccess }
        controller.attach(container: container, proxy: buffer)
        controller.hapticFeedback = {}
        controller.keyboardWillAppear()
        container.layoutIfNeeded()
    }
    /// 装好后见到的第一条不提供；之后换一条新的。
    private func copySomething() {
        pasteboard.changeCount += 1
        controller.updatePasteOffer()
    }
    private var button: UIPasteControl? {
        container.candidateBar.pasteControl.flatMap { $0.isHidden ? nil : $0 }
    }

    func testOfferedOnlyWhenNewAndRecent() {
        start()
        XCTAssertNil(button, "装好时已经在剪贴板里的不提供")
        copySomething()
        XCTAssertNotNil(button)
        clock += 179
        controller.updatePasteOffer()
        XCTAssertNotNil(button)
        clock += 2
        controller.updatePasteOffer()
        XCTAssertNil(button, "过了时间")
        copySomething()
        controller.handleKey("shift")
        XCTAssertNotNil(button, "Shift 不算打字")
        controller.handleKey("a")
        XCTAssertNil(button)
        controller.updatePasteOffer()
        XCTAssertNil(button, "打过字，这一条不再提供")
        pasteboard = (pasteboard.changeCount + 1, false)
        controller.updatePasteOffer()
        XCTAssertNil(button, "不是文字")
    }

    func testPasteControlKeepsItsUntransformedIntrinsicBoundsOnTheStrip() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 667, height: 375))
        window.addSubview(container)
        window.isHidden = false
        defer { window.isHidden = true }
        container.systemDock = true
        start()
        copySomething()
        let button = try XCTUnwrap(button)
        let bar = container.candidateBar
        let deadline = Date(timeIntervalSinceNow: 2)
        while button.intrinsicContentSize == .zero, Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
        let size = button.intrinsicContentSize
        XCTAssertGreaterThan(size.width, 0)
        XCTAssertGreaterThan(size.height, 0)

        let chassis = try XCTUnwrap(container.subviews.compactMap { $0 as? SelectricChassisView }.first)
        for frame in [CGRect(x: 0, y: 0, width: 375, height: 280),
                      CGRect(x: 0, y: 0, width: 667, height: 160)] {
            container.frame = frame
            container.setNeedsLayout()
            container.layoutIfNeeded()
            bar.layoutIfNeeded()
            XCTAssertEqual(button.transform, .identity, "UIPasteControl must stay untransformed for pasteboardd authentication")
            XCTAssertEqual(button.bounds.size, size)
            XCTAssertEqual(button.center.y, bar.strip.midY, accuracy: 0.01)
            if !bar.landscapeCompact {
                let expectedRight = SelectricLayout.artworkCandidatePaper.maxX * frame.width / 390
                XCTAssertEqual(button.frame.maxX, expectedRight, accuracy: 0.05)
                XCTAssertLessThanOrEqual(bar.strip.maxX, button.frame.minX - 5.9,
                                         "paper strip must terminate 6 pt left of the paste socket")
                XCTAssertEqual(chassis.candidatePaper, bar.artworkPaper)
            } else {
                XCTAssertEqual(button.frame.maxX, bar.bounds.maxX - 2, accuracy: 0.05)
                XCTAssertGreaterThanOrEqual(button.frame.minX, bar.bounds.minX - 0.01)
                XCTAssertLessThanOrEqual(button.frame.maxX, bar.bounds.maxX + 0.01)
            }
        }
    }

    func testOfferSurvivesARestartOfTheProcess() {
        start()
        copySomething()
        controller.keyboardWillDisappear()
        clock += 100
        start()
        XCTAssertNotNil(button)
        controller.pasteOffered("x", sensitive: false)
        controller.keyboardWillDisappear()
        start()
        XCTAssertNil(button, "用过的不再提供")
        // 年龄从第一次见到时算，重启进程不重新计。
        copySomething()
        clock += 181
        start()
        XCTAssertNil(button)
    }

    func testNotOfferedWithoutFullAccessInPasswordFieldsOrInTheTrialPage() {
        fullAccess = false
        start()
        copySomething()
        XCTAssertNil(button)
        XCTAssertEqual(reads, 0, "没有完全访问时连问都不问")
        fullAccess = true
        buffer.secure = true
        start()
        copySomething()
        XCTAssertNil(button)
        buffer.secure = false
        reads = 0
        start(.inAppDemo)
        copySomething()
        XCTAssertNil(button)
        XCTAssertEqual(reads, 0)
        XCTAssertNil(container.actions.onOpenClipboard)
    }

    func testPasteIsOneInsertionWithOneUndo() {
        buffer.text = "a "
        start()
        copySomething()
        controller.pasteOffered("one\ntwo three", sensitive: false)
        XCTAssertEqual(buffer.text, "a one\ntwo three")
        XCTAssertNil(button)
        XCTAssertNotNil(container.candidateBar.undoTitle)
        controller.restoreCandidate()
        XCTAssertEqual(buffer.text, "a ")
        XCTAssertNil(container.candidateBar.undoTitle)
    }

    func testWhatIsKept() {
        start(history: false)
        controller.pasteOffered("off", sensitive: false)
        XCTAssertFalse(FileManager.default.fileExists(atPath: history.file.path), "关着时什么也不写")
        start(history: true)
        controller.pasteOffered("secret", sensitive: true)
        buffer.autocorrectionType = .no
        controller.pasteOffered("no learning", sensitive: false)
        buffer.autocorrectionType = .default
        buffer.secure = true
        controller.pasteOffered("password field", sensitive: false)
        buffer.secure = false
        controller.pasteOffered(String(repeating: "长", count: 10_001), sensitive: false)
        XCTAssertTrue(buffer.text.hasSuffix(String(repeating: "长", count: 10_001)), "超长的照样上屏")
        XCTAssertEqual(history.items(now: clock), [])
        controller.pasteOffered("kept", sensitive: false)
        XCTAssertEqual(history.items(now: clock).map(\.text), ["kept"])
    }

    func testLimitsOfNumberAndTimeAndPinned() throws {
        for n in 0..<25 { history.add("t\(n)", now: 100 + Double(n)) }
        XCTAssertEqual(history.items(now: 130).map(\.text), (5..<25).reversed().map { "t\($0)" })
        history.add("t10", now: 131)
        XCTAssertEqual(history.items(now: 131).map(\.text).first, "t10")
        XCTAssertEqual(history.items(now: 131).count, 20, "同样的文字只留一份")
        history.setPinned(true, "t7", now: 132)
        for n in 0..<25 { history.add("u\(n)", now: 200 + Double(n)) }
        XCTAssertEqual(history.items(now: 230).count, 21, "置顶的不占 20 条")
        XCTAssertEqual(history.items(now: 230).first?.text, "t7")
        XCTAssertEqual(history.items(now: 224 + 3600).map(\.text), ["t7"])
        // 过期的从文件里删掉，不只是不显示。
        XCTAssertFalse(try String(contentsOf: history.file, encoding: .utf8).contains("u24"))
        history.setPinned(false, "t7", now: 5000)
        XCTAssertEqual(history.items(now: 8599).map(\.text), ["t7"])
        XCTAssertEqual(history.items(now: 8600), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: history.file.path))
    }

    func testFileIsOutOfBackupsAndACorruptOneIsDropped() throws {
        history.add("a", now: 1)
        XCTAssertEqual(try history.file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
        try Data("{not json".utf8).write(to: history.file)
        XCTAssertEqual(history.items(now: 2), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: history.file.path))
        history.add("b", now: 3)
        XCTAssertEqual(history.items(now: 3).map(\.text), ["b"])
        history.delete("b", now: 4)
        XCTAssertEqual(history.items(now: 4), [])
    }

    func testTurningOffTakesTwoTapsAndDeletesWhatIsNotPinned() {
        start(history: true)
        controller.pasteOffered("loose", sensitive: false)
        controller.pasteOffered("pinned", sensitive: false)
        history.setPinned(true, "pinned", now: clock)
        clock = Date().timeIntervalSince1970
        history.add("fresh", now: clock - 1)
        container.setSettingsPanel(visible: true)
        let panel = container.panel!
        panel.display(settings)
        panel.clipboardHistory.isOn = false
        panel.clipboardHistory.sendActions(for: .valueChanged)
        XCTAssertTrue(panel.clipboardHistory.isOn, "第一下只是请求确认")
        XCTAssertTrue(settings.clipboardHistory)
        panel.clipboardHistory.isOn = false
        panel.clipboardHistory.sendActions(for: .valueChanged)
        XCTAssertFalse(settings.clipboardHistory)
        XCTAssertEqual(history.items(now: clock).map(\.text), ["pinned"])
    }

    func testListPastesPinsDeletesAndClears() {
        start(history: true)
        history.add("first", now: clock)
        history.add("second", now: clock + 1)
        container.actions.onOpenClipboard?()
        let list = container.clipboard
        XCTAssertFalse(list.isHidden)
        XCTAssertTrue(container.keyboardView.isHidden)
        XCTAssertEqual(list.items.map(\.text), ["second", "first"])
        list.onPin?(true, "first")
        XCTAssertEqual(list.items.map(\.text), ["first", "second"])
        list.onDelete?("second")
        XCTAssertEqual(list.items.map(\.text), ["first"])
        list.onPaste?("first")
        XCTAssertEqual(buffer.text, "first")
        XCTAssertTrue(list.isHidden)
        XCTAssertFalse(container.keyboardView.isHidden)
        container.actions.onOpenClipboard?()
        list.clearAll.sendActions(for: .touchUpInside)
        XCTAssertEqual(list.items.count, 1)
        list.clearAll.sendActions(for: .touchUpInside)
        XCTAssertEqual(list.items, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: history.file.path))
    }
}
