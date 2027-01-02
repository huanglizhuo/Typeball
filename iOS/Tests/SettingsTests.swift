import XCTest
import UIKit

/// 键盘偏好：本地副本与 App Group 共享副本。
final class SettingsTests: XCTestCase {

    private let testSuite = "group.typeball.tests"

    override func tearDown() {
        super.tearDown()
        UserDefaults(suiteName: testSuite)?.removePersistentDomain(forName: testSuite)
        for key in [KeyboardSettings.soundEnabledKey, KeyboardSettings.soundEnabledKey + ".changedAt",
                    KeyboardSettings.hapticsEnabledKey, KeyboardSettings.hapticsEnabledKey + ".changedAt",
                    KeyboardSettings.keyPreviewEnabledKey, KeyboardSettings.keyPreviewEnabledKey + ".changedAt"] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        UserDefaults.standard.removePersistentDomain(forName: localSuite)
    }

    func testAutomaticWordSpaceDefaultsOnAndPersistsWhenDisabled() {
        let settings = KeyboardSettings(suiteName: testSuite)
        XCTAssertTrue(settings.automaticWordSpace)
        settings.automaticWordSpace = false
        XCTAssertFalse(KeyboardSettings(suiteName: testSuite).automaticWordSpace)
    }

    func testDefaultSoundEnabled() {
        UserDefaults(suiteName: testSuite)?.removePersistentDomain(forName: testSuite)
        let settings = KeyboardSettings(suiteName: testSuite)
        XCTAssertTrue(settings.soundEnabled, "默认音效开启（是否实际发声另需完全访问权限）")
        XCTAssertTrue(settings.isShared, "注入 suite 时为共享模式")
    }

    func testPersistAndReloadInSharedMode() {
        var settings = KeyboardSettings(suiteName: testSuite)
        XCTAssertTrue(settings.setSoundEnabled(false), "写入共享 suite 成功")
        XCTAssertFalse(settings.soundEnabled)

        // 模拟扩展进程重新读取（另一个实例、同一 suite）。
        let reloaded = KeyboardSettings(suiteName: testSuite)
        XCTAssertFalse(reloaded.soundEnabled, "共享模式下另一个进程读到相同值")

        settings.setSoundEnabled(true)
        XCTAssertTrue(KeyboardSettings(suiteName: testSuite).soundEnabled)
    }

    func testLocalModeFallsBackToStandardDefaults() {
        // 显式本地模式：设置持久化到各自 standard，不会拿不到容器而丢失。
        var local = KeyboardSettings(suiteName: nil)
        XCTAssertFalse(local.isShared, "本地模式：isShared 为 false")
        XCTAssertTrue(local.soundEnabled)
        XCTAssertTrue(local.setSoundEnabled(false), "本地模式写入必然成功（不产生虚假 canPersist=false）")
        XCTAssertFalse(local.soundEnabled)

        let reloaded = KeyboardSettings(suiteName: nil)
        XCTAssertFalse(reloaded.soundEnabled, "本地模式：同进程重读一致")

        UserDefaults.standard.removeObject(forKey: KeyboardSettings.soundEnabledKey)
    }

    func testReloadPicksUpExternalChange() {
        var settings = KeyboardSettings(suiteName: testSuite)
        UserDefaults(suiteName: testSuite)?.set(false, forKey: KeyboardSettings.soundEnabledKey)
        settings.reload()
        XCTAssertFalse(settings.soundEnabled, "另一侧改动后 reload 可见")
    }

    // MARK: - 本地 + 共享两份存储

    private let localSuite = "typeball.tests.local"

    private func stores() -> (local: UserDefaults, shared: UserDefaults) {
        for suite in [localSuite, testSuite] {
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        return (UserDefaults(suiteName: localSuite)!, UserDefaults(suiteName: testSuite)!)
    }

    func testNewerSharedValueWins() {
        let (local, shared) = stores()
        var keyboard = KeyboardSettings(local: local, shared: nil)
        keyboard.setSoundEnabled(false)
        keyboard.theme = .dark
        Thread.sleep(forTimeInterval: 0.01)
        var app = KeyboardSettings(local: shared, shared: shared)
        app.setSoundEnabled(true)
        app.theme = .light

        keyboard = KeyboardSettings(local: local, shared: shared)
        XCTAssertTrue(keyboard.soundEnabled)
        XCTAssertEqual(keyboard.theme, .light)
    }

    func testNewerLocalValueWinsWhenSharedIsNotWritten() {
        let (local, shared) = stores()
        KeyboardSettings(local: shared, shared: shared).language = .english
        Thread.sleep(forTimeInterval: 0.01)
        // 没有完全访问的键盘：写不进共享容器，只留下本地副本。
        KeyboardSettings(local: local, shared: nil).language = .chinese

        XCTAssertEqual(KeyboardSettings(local: local, shared: shared).language, .chinese)
    }

    func testMissingSharedStoreKeepsPreferencesLocally() {
        let (local, _) = stores()
        var settings = KeyboardSettings(local: local, shared: nil)
        XCTAssertFalse(settings.isShared)
        settings.setSoundEnabled(false)
        settings.automaticWordSpace = false
        settings.reload()

        XCTAssertFalse(settings.soundEnabled)
        XCTAssertFalse(KeyboardSettings(local: local, shared: nil).automaticWordSpace)
    }

    func testLegacyUntimedValuesAreHonoured() {
        let (local, shared) = stores()
        local.set(false, forKey: KeyboardSettings.soundEnabledKey)
        shared.set("dark", forKey: "clothtype.theme")
        local.set(false, forKey: "clothtype.animateCompletions")
        shared.set(true, forKey: "clothtype.animateCompletions")
        let settings = KeyboardSettings(local: local, shared: shared)
        XCTAssertFalse(settings.soundEnabled, "只在本地")
        XCTAssertEqual(settings.theme, .dark, "只在共享")
        XCTAssertFalse(settings.animatesCompletions, "两份都无时间：取本地")

        KeyboardSettings(local: shared, shared: shared).animatesCompletions = true
        XCTAssertTrue(settings.animatesCompletions, "有时间的值胜过旧值")
    }

    func testReloadObservesOtherProcessWrite() {
        let (local, shared) = stores()
        var keyboard = KeyboardSettings(local: local, shared: shared)
        keyboard.setSoundEnabled(true)
        Thread.sleep(forTimeInterval: 0.01)
        var app = KeyboardSettings(local: shared, shared: shared)
        app.setSoundEnabled(false)
        keyboard.reload()
        XCTAssertFalse(keyboard.soundEnabled)
    }

    func testStringFlagsFromLaunchArgumentsAreParsed() {
        let (local, shared) = stores()
        local.set("NO", forKey: "clothtype.automaticWordSpace")
        XCTAssertFalse(KeyboardSettings(local: local, shared: shared).automaticWordSpace)
    }

    /// 生产组合：local 为 standard，shared 为 suite，两个域不能互相串读。
    func testStandardAndSuiteStayDistinct() {
        let (_, shared) = stores()
        let key = KeyboardSettings.soundEnabledKey
        UserDefaults.standard.set(false, forKey: key)
        XCTAssertNil(shared.object(forKey: key))
        shared.set(true, forKey: key)
        shared.set(Date().timeIntervalSince1970, forKey: key + ".changedAt")
        XCTAssertTrue(KeyboardSettings(local: .standard, shared: shared).soundEnabled)
    }

    func testHapticsDefaultOnPersistsAndKeepsSoundChoice() {
        let (local, shared) = stores()
        var settings = KeyboardSettings(local: local, shared: shared)
        XCTAssertTrue(settings.hapticsEnabled, "默认震动开启")
        XCTAssertTrue(settings.soundEnabled)

        settings.setSoundEnabled(false)
        settings.hapticsEnabled = false
        XCTAssertFalse(KeyboardSettings(local: local, shared: shared).hapticsEnabled, "写入后另一实例可读")
        XCTAssertFalse(settings.soundEnabled)

        settings.reload()
        XCTAssertFalse(settings.hapticsEnabled)
        settings.hapticsEnabled = true
        XCTAssertFalse(settings.soundEnabled, "开关震动不影响原有按键音选择")
        settings.setSoundEnabled(true)
        XCTAssertTrue(settings.hapticsEnabled)

        shared.set(false, forKey: KeyboardSettings.hapticsEnabledKey)
        shared.set(Date().timeIntervalSince1970 + 10, forKey: KeyboardSettings.hapticsEnabledKey + ".changedAt")
        settings.reload()
        XCTAssertFalse(settings.hapticsEnabled, "reload 读到另一侧的新改动")
        UserDefaults.standard.removeObject(forKey: KeyboardSettings.hapticsEnabledKey)
    }

    func testKeyPreviewDefaultsOnAndIsReadByTheOtherSide() {
        let (local, shared) = stores()
        let settings = KeyboardSettings(local: local, shared: shared)
        XCTAssertTrue(settings.keyPreviewEnabled, "缺省值为开")
        settings.keyPreviewEnabled = false
        XCTAssertEqual(shared.object(forKey: "clothtype.keyPreviewEnabled") as? Bool, false)
        let suite = "typeball.tests.other.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        XCTAssertFalse(KeyboardSettings(local: UserDefaults(suiteName: suite)!, shared: shared).keyPreviewEnabled,
                       "键盘一侧读到 App 的改动")
    }

    func testSettingsRowsPutKeyPreviewBelowHaptics() {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        for inApp in [false, true] {
            let view = MachineSettingsView(inApp: inApp)
            guard let table = view.subviews.compactMap({ $0 as? UITableView }).first else { return XCTFail("设置列表缺失") }
            func findSwitch(_ node: UIView) -> UISwitch? {
                node as? UISwitch ?? node.subviews.lazy.compactMap { findSwitch($0) }.first
            }
            let toggles = (0..<view.numberOfSections(in: table)).flatMap { section in
                (0..<view.tableView(table, numberOfRowsInSection: section)).compactMap {
                    findSwitch(view.tableView(table, cellForRowAt: IndexPath(row: $0, section: section)))
                }
            }
            let titles = toggles.map { $0.accessibilityLabel ?? "" }
            guard let index = titles.firstIndex(of: "按键预览") else { return XCTFail("缺少按键预览行") }
            XCTAssertEqual(titles[index - 1], isPad ? "按键音" : "按键震动")
            var received: [Bool] = []
            view.actions.onKeyPreview = { received.append($0) }
            let suite = "typeball.tests.preview.\(UUID().uuidString)"
            defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
            view.display(KeyboardSettings(suiteName: suite))
            XCTAssertTrue(toggles[index].isOn)
            toggles[index].isOn = false
            toggles[index].sendActions(for: .valueChanged)
            XCTAssertEqual(received, [false])
        }
    }

    func testSettingsRowsShowSoundThenHapticsWithOldNameGone() {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        func findSwitch(_ node: UIView) -> UISwitch? {
            if let toggle = node as? UISwitch { return toggle }
            for sub in node.subviews { if let found = findSwitch(sub) { return found } }
            return nil
        }
        for inApp in [false, true] {
            let view = MachineSettingsView(inApp: inApp)
            guard let table = view.subviews.compactMap({ $0 as? UITableView }).first else {
                return XCTFail("设置列表缺失")
            }
            var toggles: [UISwitch] = []
            for section in 0..<view.numberOfSections(in: table) {
                for row in 0..<view.tableView(table, numberOfRowsInSection: section) {
                    let cell = view.tableView(table, cellForRowAt: IndexPath(row: row, section: section))
                    if let toggle = findSwitch(cell) { toggles.append(toggle) }
                }
            }
            let titles = toggles.map { $0.accessibilityLabel ?? "" }
            XCTAssertFalse(titles.contains("击键音效"))
            guard let soundIndex = titles.firstIndex(of: "按键音") else { return XCTFail("缺少按键音行") }
            if isPad {
                XCTAssertFalse(titles.contains("按键震动"), "iPad 不显示震动开关")
            } else {
                XCTAssertEqual(titles[soundIndex + 1], "按键震动", "按键震动紧跟按键音")

                var received: [Bool] = []
                view.actions.onHaptics = { received.append($0) }
                let suite = "typeball.tests.rows.\(UUID().uuidString)"
                let settings = KeyboardSettings(suiteName: suite)
                defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
                view.display(settings)
                XCTAssertTrue(toggles[soundIndex + 1].isOn)
                let hapticToggle = toggles[soundIndex + 1]
                hapticToggle.isOn = false
                hapticToggle.sendActions(for: .valueChanged)
                XCTAssertEqual(received, [false])
            }
        }
    }

    func testSwitchTracksGroupsAndCandidateAnimationSwitch() throws {
        func collect<T: UIView>(_ type: T.Type, in node: UIView) -> [T] {
            var found = (node as? T).map { [$0] } ?? []
            for sub in node.subviews { found += collect(type, in: sub) }
            return found
        }
        func contains(_ needle: UIView, in node: UIView) -> Bool {
            needle === node || node.subviews.contains { contains(needle, in: $0) }
        }
        for inApp in [false, true] {
            let view = MachineSettingsView(inApp: inApp)
            view.showsClipboard = true
            view.showsCalibration = true
            let table = try XCTUnwrap(view.subviews.compactMap { $0 as? UITableView }.first)
            var toggles: [UISwitch] = [], selectors: [UISegmentedControl] = []
            for s in 0..<view.numberOfSections(in: table) {
                for r in 0..<view.tableView(table, numberOfRowsInSection: s) {
                    let cell = view.tableView(table, cellForRowAt: IndexPath(row: r, section: s))
                    for toggle in collect(UISwitch.self, in: cell) where !toggles.contains(where: { $0 === toggle }) {
                        toggles.append(toggle)
                    }
                    for selector in collect(UISegmentedControl.self, in: cell) where !selectors.contains(where: { $0 === selector }) {
                        selectors.append(selector)
                    }
                }
            }
            let labels = toggles.map { $0.accessibilityLabel ?? "" }
            XCTAssertTrue(labels.contains("自动纠错"))
            XCTAssertFalse(labels.contains("候选动画"))
            // 设置页用系统色：开关与分段控件都不带自定义颜色。
            for toggle in toggles { XCTAssertNil(toggle.onTintColor, toggle.accessibilityLabel ?? "") }
            XCTAssertEqual(selectors.count, 3, "语言、外观、中文键盘三组分段控件")
            for selector in selectors { XCTAssertNil(selector.selectedSegmentTintColor) }
            let titles = (0..<view.numberOfSections(in: table)).map { view.tableView(table, titleForHeaderInSection: $0) }
            XCTAssertNil(titles[0], "外观组无组名")
            let inputIndex = try XCTUnwrap(titles.firstIndex(of: "输入"))
            for name in ["反馈", "剪贴板", "中文输入", "模糊音"] {
                let index = try XCTUnwrap(titles.firstIndex(of: name), name)
                XCTAssertGreaterThan(index, inputIndex)
            }
            if inApp {
                let chinese = try XCTUnwrap(titles.firstIndex(of: "中文输入"))
                let last = view.tableView(table, numberOfRowsInSection: chinese) - 1
                XCTAssertTrue(contains(view.clearWords, in: view.tableView(table, cellForRowAt: IndexPath(row: last, section: chinese))))
                XCTAssertNil(titles[titles.count - 1])
            } else {
                XCTAssertTrue(contains(view.calibration, in: view.tableView(table, cellForRowAt: IndexPath(row: 0, section: 0))), "校准时该行在最前")
            }
        }
    }

    func testSegmentedFontScalesWithCapAndStacksVertically() throws {
        func allSubviews(_ node: UIView) -> [UIView] { node.subviews + node.subviews.flatMap { allSubviews($0) } }
        func measure(_ category: UIContentSizeCategory) throws -> (CGFloat, NSLayoutConstraint.Axis) {
            let parent = UIViewController()
            let child = UIViewController()
            let view = MachineSettingsView(inApp: true)
            child.view = view
            parent.addChild(child)
            parent.view.addSubview(child.view)
            child.didMove(toParent: parent)
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
            window.rootViewController = parent
            window.makeKeyAndVisible()
            parent.setOverrideTraitCollection(UITraitCollection(preferredContentSizeCategory: category), forChild: child)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            view.layoutIfNeeded()
            _ = window
            view.applyTypography()
            let table = try XCTUnwrap(view.subviews.compactMap { $0 as? UITableView }.first)
            let cell = view.tableView(table, cellForRowAt: IndexPath(row: 0, section: 0))
            let segmented = try XCTUnwrap(allSubviews(cell).compactMap { $0 as? UISegmentedControl }.first)
            let font = try XCTUnwrap(segmented.titleTextAttributes(for: .normal)?[.font] as? UIFont)
            // 选中项同字号、半粗，与系统分段控件一致。
            let selected = try XCTUnwrap(segmented.titleTextAttributes(for: .selected)?[.font] as? UIFont)
            XCTAssertEqual(selected.pointSize, font.pointSize)
            XCTAssertTrue(selected.fontDescriptor.symbolicTraits.contains(.traitBold))
            let stack = try XCTUnwrap(segmented.superview as? UIStackView)
            return (font.pointSize, stack.axis)
        }
        let normal = try measure(.large)
        let ax = try measure(.accessibilityExtraExtraExtraLarge)
        XCTAssertGreaterThan(ax.0, normal.0)
        XCTAssertLessThanOrEqual(ax.0, 20.01)
        XCTAssertEqual(normal.1, .horizontal)
        XCTAssertEqual(ax.1, .vertical)
    }

    func testFooterMarginsAreIdempotent() throws {
        let view = MachineSettingsView(inApp: true)
        view.setHint("scope")
        let table = try XCTUnwrap(view.subviews.compactMap { $0 as? UITableView }.first)
        let footer = UITableViewHeaderFooterView(reuseIdentifier: "footer")
        let expectedBottom = footer.defaultContentConfiguration().directionalLayoutMargins.bottom + 19
        view.tableView(table, willDisplayFooterView: footer, forSection: 1)
        let first = try XCTUnwrap((footer.contentConfiguration as? UIListContentConfiguration)?.directionalLayoutMargins.bottom)
        view.tableView(table, willDisplayFooterView: footer, forSection: 1)
        let second = try XCTUnwrap((footer.contentConfiguration as? UIListContentConfiguration)?.directionalLayoutMargins.bottom)
        XCTAssertEqual(first, expectedBottom, accuracy: 0.001)
        XCTAssertEqual(second, expectedBottom, accuracy: 0.001)
    }

    func testLanguageDefaultFollowsSystemLanguage() {
        for tag in ["zh-Hans-CN", "zh-CN", "zh", "zh-Hans-HK", "zh-Hans", "zh_CN"] {
            XCTAssertEqual(InputLanguage.preferred(for: [tag]), .chinese, tag)
        }
        for tag in ["zh-Hant-TW", "zh-Hant", "zh-TW", "zh-HK", "zh-MO", "en-US", "ja", ""] {
            XCTAssertEqual(InputLanguage.preferred(for: [tag]), .english, tag)
        }
        XCTAssertEqual(InputLanguage.preferred(for: []), .english)
        XCTAssertEqual(InputLanguage.preferred(for: ["en-US", "zh-Hans-CN"]), .english, "只看首选")
    }

    func testDerivedLanguageIsNotStoredAndChoicesRoundTrip() {
        let (local, shared) = stores()
        let settings = KeyboardSettings(local: local, shared: shared)
        XCTAssertEqual(settings.language, .preferred(for: Locale.preferredLanguages))
        XCTAssertNil(local.object(forKey: "clothtype.language"))
        XCTAssertNil(shared.object(forKey: "clothtype.language"))
        for language in [InputLanguage.chinese, .english] {
            settings.language = language
            XCTAssertEqual(KeyboardSettings(local: local, shared: shared).language, language)
            XCTAssertEqual(shared.string(forKey: "clothtype.language"), language.rawValue)
        }
    }
}

/// 首页「开启击键声」提示（R9）。
final class FullAccessPromptTests: XCTestCase {
    func testPromptHidesOnceTheKeyboardHadFullAccessOrSoundIsOff() {
        let names = (0..<2).map { _ in "typeball.tests.\(UUID().uuidString)" }
        let local = UserDefaults(suiteName: names[0])!
        let shared = UserDefaults(suiteName: names[1])!
        defer { names.forEach { UserDefaults().removePersistentDomain(forName: $0) } }
        var settings = KeyboardSettings(local: local, shared: shared)
        XCTAssertTrue(settings.suggestsFullAccess)
        settings.setSoundEnabled(false)
        XCTAssertFalse(settings.suggestsFullAccess)
        settings.setSoundEnabled(true)
        settings.recordFullAccess()
        XCTAssertFalse(settings.suggestsFullAccess)
        XCTAssertFalse(KeyboardSettings(local: local, shared: shared).suggestsFullAccess)
        XCTAssertFalse(KeyboardSettings(local: local, shared: nil).suggestsFullAccess, "没有共享存储时不提示")
    }

    func testLoupeNumberHintsAndBallHintDefaultsAndPersistence() {
        let names = (0..<2).map { _ in "typeball.tests.\(UUID().uuidString)" }
        let local = UserDefaults(suiteName: names[0])!
        let shared = UserDefaults(suiteName: names[1])!
        defer { names.forEach { UserDefaults().removePersistentDomain(forName: $0) } }
        let settings = KeyboardSettings(local: local, shared: shared)
        XCTAssertTrue(settings.loupeEnabled)
        XCTAssertFalse(settings.numberHintsOnly)
        XCTAssertFalse(settings.ballHintSeen)
        settings.loupeEnabled = false
        settings.numberHintsOnly = true
        settings.ballHintSeen = true
        let reloaded = KeyboardSettings(local: local, shared: shared)
        XCTAssertFalse(reloaded.loupeEnabled)
        XCTAssertTrue(reloaded.numberHintsOnly)
        XCTAssertTrue(reloaded.ballHintSeen)
    }

    func testChineseSchemeEmojiAndFiveFuzzyControlsInSettingsView() throws {
        func collect<T: UIView>(_ type: T.Type, in node: UIView) -> [T] {
            var found = (node as? T).map { [$0] } ?? []
            for sub in node.subviews { found += collect(type, in: sub) }
            return found
        }
        let suite = "typeball.tests.chinese.\(UUID().uuidString)"
        let settings = KeyboardSettings(suiteName: suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }

        let view = MachineSettingsView(inApp: true)
        let table = try XCTUnwrap(view.subviews.compactMap { $0 as? UITableView }.first)
        let titles = (0..<view.numberOfSections(in: table)).map { view.tableView(table, titleForHeaderInSection: $0) }
        let chineseSection = try XCTUnwrap(titles.firstIndex(of: "中文输入"))
        let fuzzySection = try XCTUnwrap(titles.firstIndex(of: "模糊音"))

        let fuzzyCells = (0..<view.tableView(table, numberOfRowsInSection: fuzzySection)).map {
            view.tableView(table, cellForRowAt: IndexPath(row: $0, section: fuzzySection))
        }
        let fuzzyLabels = fuzzyCells.compactMap { collect(UISwitch.self, in: $0).first?.accessibilityLabel }
        XCTAssertEqual(fuzzyLabels, [
            "平翘舌 z/zh c/ch s/sh",
            "前后鼻音 an/ang en/eng in/ing",
            "n / l 不分",
            "f / h 不分",
            "r / l 不分",
        ])

        let chineseCells = (0..<view.tableView(table, numberOfRowsInSection: chineseSection)).map {
            view.tableView(table, cellForRowAt: IndexPath(row: $0, section: chineseSection))
        }
        let emojiSwitch = try XCTUnwrap(chineseCells.compactMap { collect(UISwitch.self, in: $0).first }
            .first { $0.accessibilityLabel == "Emoji 候选" })
        let schemeIds = PinyinScheme.allCases.map { "settings.scheme.\($0.rawValue)" }
        let schemeIndices = schemeIds.compactMap { id in chineseCells.firstIndex { $0.accessibilityIdentifier == id } }
        XCTAssertEqual(schemeIndices.count, 5)
        XCTAssertFalse(chineseCells.contains { collect(UISwitch.self, in: $0).first?.accessibilityLabel == "输出繁体" })

        var pickedScheme: PinyinScheme?
        var emojiChanged: Bool?
        view.actions.onPinyinScheme = { pickedScheme = $0 }
        view.actions.onEmojiSuggestions = { emojiChanged = $0 }

        settings.nineKey = false
        settings.pinyinScheme = .full
        settings.emojiSuggestions = true
        view.display(settings)
        XCTAssertTrue(emojiSwitch.isOn)
        XCTAssertEqual(chineseCells[schemeIndices[0]].accessoryType, .checkmark)
        XCTAssertTrue(chineseCells[schemeIndices[1]].isUserInteractionEnabled)

        // Tap Xiaohe scheme cell directly via tableView delegate (when table is backed by cells).
        let xiaoheCell = chineseCells[schemeIndices[1]]
        XCTAssertEqual(xiaoheCell.accessibilityIdentifier, "settings.scheme.xiaohe")
        emojiSwitch.isOn = false
        emojiSwitch.sendActions(for: .valueChanged)
        XCTAssertEqual(emojiChanged, false)

        // When nine-key is enabled, scheme rows are disabled and dimmed.
        settings.nineKey = true
        view.display(settings)
        XCTAssertFalse(chineseCells[schemeIndices[1]].isUserInteractionEnabled)
        XCTAssertEqual(chineseCells[schemeIndices[1]].contentView.alpha, 0.5, accuracy: 0.001)
        XCTAssertNil(pickedScheme)
    }
}
