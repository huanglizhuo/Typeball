import XCTest
import UIKit

/// 键盘偏好：本地副本与 App Group 共享副本。
final class SettingsTests: XCTestCase {

    private let testSuite = "group.clothtype.tests"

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

    func testSkinCatalogAndPersistence() {
        let settings = KeyboardSettings(suiteName: testSuite)
        XCTAssertEqual(settings.skin.id, "selectric")
        XCTAssertEqual(TypewriterSkin.available.map(\.id), ["selectric"])
        XCTAssertEqual(TypewriterSkin.resolve("selectric").id, "selectric")
        XCTAssertEqual(TypewriterSkin.resolve("retired").id, "selectric")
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

    private let localSuite = "clothtype.tests.local"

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
        let suite = "clothtype.tests.other.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        XCTAssertFalse(KeyboardSettings(local: UserDefaults(suiteName: suite)!, shared: shared).keyPreviewEnabled,
                       "键盘一侧读到 App 的改动")
    }

    func testSettingsRowsPutKeyPreviewBelowHaptics() {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        for inApp in [false, true] {
            let view = MachineSettingsView(inApp: inApp, appearance: inApp ? .init(
                page: .white, paper: .white, ink: .black, muted: .gray, rule: .lightGray,
                action: .blue, accent: .red, keyFace: .white, keyInk: .black) : nil)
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
            view.onKeyPreview = { received.append($0) }
            let suite = "clothtype.tests.preview.\(UUID().uuidString)"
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
            let view = MachineSettingsView(inApp: inApp, appearance: inApp ? .init(
                page: .white, paper: .white, ink: .black, muted: .gray, rule: .lightGray,
                action: .blue, accent: .red, keyFace: .white, keyInk: .black) : nil)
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
                view.onHaptics = { received.append($0) }
                let suite = "clothtype.tests.rows.\(UUID().uuidString)"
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
        let names = (0..<2).map { _ in "clothtype.tests.\(UUID().uuidString)" }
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
}
