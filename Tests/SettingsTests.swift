import XCTest

/// 音效设置：共享模式（App Group）与本地模式（standard）两种语义。
final class SettingsTests: XCTestCase {

    private let testSuite = "group.clothtype.tests"

    override func tearDown() {
        super.tearDown()
        UserDefaults(suiteName: testSuite)?.removePersistentDomain(forName: testSuite)
        UserDefaults.standard.removeObject(forKey: KeyboardSettings.soundEnabledKey)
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
}
