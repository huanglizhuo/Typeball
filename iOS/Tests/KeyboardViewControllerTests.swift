import XCTest

/// R65：收起即拆掉整套界面，同一个控制器再次出现时重建。
final class KeyboardViewControllerTests: XCTestCase {
    private var keyboard: KeyboardViewController!
    private var window: UIWindow!

    override func setUp() {
        super.setUp()
        KeyboardSettings().language = .chinese
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        // viewDidLoad 里自动释放的引用要在这里清掉，否则测试结束前首套界面看起来没释放。
        autoreleasepool {
            keyboard = KeyboardViewController()
            keyboard.loadViewIfNeeded()
        }
        keyboard.view.frame = CGRect(x: 0, y: 520, width: 390, height: 324)
        window.addSubview(keyboard.view)
        window.isHidden = false
    }

    override func tearDown() {
        keyboard.view.removeFromSuperview()
        window.isHidden = true
        keyboard = nil
        window = nil
        for key in ["clothtype.language", "clothtype.language.changedAt",
                    "clothtype.lastKnownSystemStyle", "clothtype.lastKnownSystemStyle.changedAt"] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        super.tearDown()
    }

    private var containers: [TypistKeyboardContainerView] {
        keyboard.view.subviews.compactMap { $0 as? TypistKeyboardContainerView }
    }

    private func appear() {
        keyboard.beginAppearanceTransition(true, animated: false)
        keyboard.endAppearanceTransition()
        keyboard.view.layoutIfNeeded()
    }

    private func disappear() {
        keyboard.beginAppearanceTransition(false, animated: false)
        keyboard.endAppearanceTransition()
    }

    private func spin(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
    }

    func testDisappearFreesInterfaceAndLaterCallbacksDoNotRebuild() {
        weak var controller: TypistKeyboardController?
        weak var container: TypistKeyboardContainerView?
        weak var keys: MechanicalKeyboardView?
        autoreleasepool {
            appear()
            controller = keyboard.controller
            container = keyboard.container
            keys = container?.keyboardView
            // 带着会留下闭包和定时器的状态收起：组着拼音、开过剪贴板和设置面板。
            controller?.handleKey("n")
            container?.setClipboard(visible: true)
            container?.setSettingsPanel(visible: true)
            spin(0.3)
            disappear()
        }
        spin(1.5)
        XCTAssertNil(keyboard.controller)
        XCTAssertNil(keyboard.container)
        XCTAssertNil(controller)
        XCTAssertNil(container)
        XCTAssertNil(keys)
        XCTAssertTrue(containers.isEmpty)

        keyboard.view.setNeedsLayout()
        keyboard.view.layoutIfNeeded()
        keyboard.viewWillLayoutSubviews()
        keyboard.textDidChange(nil)
        keyboard.selectionDidChange(nil)
        XCTAssertNil(keyboard.controller)
        XCTAssertTrue(containers.isEmpty)
    }

    func testAppearingAgainRebuildsAWorkingInterface() {
        appear()
        let height = keyboard.view.constraints.first { $0.firstAttribute == .height }?.constant
        XCTAssertNotNil(height)
        disappear()
        appear()
        XCTAssertEqual(containers.count, 1)
        XCTAssertTrue(containers.first === keyboard.container)
        XCTAssertEqual(keyboard.container?.frame, keyboard.view.bounds)
        XCTAssertFalse(keyboard.container?.keyboardView.rows.isEmpty ?? true)
        XCTAssertNotNil(keyboard.container?.keyboardView.onKey)
        XCTAssertEqual(keyboard.view.constraints.first { $0.firstAttribute == .height }?.constant, height)
    }

    func testRepeatedCyclesLeaveExactlyOneContainer() {
        for _ in 0..<5 {
            appear()
            XCTAssertEqual(containers.count, 1)
            disappear()
            XCTAssertEqual(containers.count, 0)
        }
        appear()
        XCTAssertEqual(containers.count, 1)
    }

    /// 下滑收起到一半又取消：没有 viewDidDisappear，界面原样保留。
    func testCancelledDisappearKeepsTheSameInterface() {
        appear()
        let controller = keyboard.controller, container = keyboard.container
        keyboard.beginAppearanceTransition(false, animated: true)
        keyboard.beginAppearanceTransition(true, animated: true)
        keyboard.endAppearanceTransition()
        XCTAssertTrue(keyboard.controller === controller)
        XCTAssertTrue(keyboard.container === container)
        XCTAssertEqual(containers.count, 1)
    }

    /// 系统底座（键盘扩展）：只画候选条、球窗和铭牌，其余露出系统底色。
    func testDockedContainerPaintsOnlyTheOpenings() throws {
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 375, height: 251))
        window.addSubview(container)
        container.systemDock = true
        container.layoutIfNeeded()
        let chassis = try XCTUnwrap(container.subviews.compactMap { $0 as? SelectricChassisView }.first)
        let keys = container.keyboardView
        let bed = SelectricLayout.Keybed.forDisplay(size: keys.bounds.size)
        let path = try XCTUnwrap((chassis.layer.mask as? CAShapeLayer)?.path)
        func shows(_ point: CGPoint) -> Bool { path.contains(chassis.convert(point, from: container)) }
        func inBed(_ x: CGFloat, _ y: CGFloat) -> CGPoint { keys.convert(CGPoint(x: x, y: y), to: container) }

        XCTAssertEqual(container.layer.cornerRadius, 0)
        let alpha = try XCTUnwrap(container.backgroundColor).cgColor.alpha
        XCTAssertGreaterThan(alpha, 0)
        XCTAssertLessThan(alpha, 0.02)
        XCTAssertTrue(shows(CGPoint(x: container.candidateBar.frame.midX, y: container.candidateBar.frame.midY)))
        XCTAssertTrue(shows(inBed(bed.bay.midX, bed.bay.midY)))
        XCTAssertFalse(path.contains(CGPoint(x: 2, y: 2)))
        XCTAssertFalse(shows(inBed(bed.bay.midX, (bed.keys[0].maxY + bed.keys[10].minY) / 2)))

        container.setSettingsPanel(visible: true)
        XCTAssertTrue(chassis.isHidden)
        container.setSettingsPanel(visible: false)
        XCTAssertFalse(chassis.isHidden)

        container.systemDock = false
        container.layoutIfNeeded()
        XCTAssertNil(chassis.layer.mask)
        XCTAssertGreaterThan(container.layer.cornerRadius, 0)
        XCTAssertEqual(container.backgroundColor?.cgColor.alpha, 1)
    }

    /// R70：主题设成与宿主相反的浅 / 深色时自己画机身，否则露出系统底色；面板跟主题设置。
    func testExplicitThemeUnlikeTheHostPaintsTheBody() throws {
        let host = UIView(frame: window.bounds)
        window.addSubview(host)
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 375, height: 251))
        host.addSubview(container)
        container.systemDock = true
        let chassis = try XCTUnwrap(container.subviews.compactMap { $0 as? SelectricChassisView }.first)
        let suite = "typeball.tests.dock.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        var settings = KeyboardSettings(suiteName: suite)

        func hostBecomes(_ style: UIUserInterfaceStyle) {
            host.overrideUserInterfaceStyle = style
            container.setNeedsLayout() // 扩展里由控制器做
            window.layoutIfNeeded()
            container.layoutIfNeeded()
        }
        func check(_ theme: KeyboardTheme, _ style: UIUserInterfaceStyle, _ state: String) throws {
            let paints = theme != .system && theme.style != style
            let message = "\(theme) × host \(style == .dark ? "dark" : "light"), \(state)"
            func assertBody(_ color: UIColor?) throws {
                let alpha = try XCTUnwrap(color, message).cgColor.alpha
                if paints { XCTAssertEqual(alpha, 1, message) }
                else { XCTAssertTrue(alpha > 0 && alpha < 0.02, "\(alpha) \(message)") }
            }
            XCTAssertEqual(chassis.openingsOnly, !paints, message)
            XCTAssertEqual(container.layer.cornerRadius > 0, paints, message)
            try assertBody(container.backgroundColor)
            guard container.isSettingsPanelVisible else { return }
            let panel = try XCTUnwrap(container.panel, message)
            XCTAssertEqual(panel.traitCollection.userInterfaceStyle, theme == .system ? style : theme.style, message)
            try assertBody(panel.backgroundColor)
        }

        for theme in KeyboardTheme.allCases {
            for (first, second) in [(UIUserInterfaceStyle.light, UIUserInterfaceStyle.dark), (.dark, .light)] {
                settings.theme = theme
                container.setSettingsPanel(visible: false)
                hostBecomes(first)
                container.applyAppearance(settings)
                container.layoutIfNeeded()
                try check(theme, first, "panel closed")
                container.setSettingsPanel(visible: true)
                container.layoutIfNeeded()
                try check(theme, first, "panel open")
                hostBecomes(second)
                try check(theme, second, "host switched with panel open")
            }
        }
    }

    /// 固定主题时容器自己的外观不随宿主变，靠控制器重新排版。
    func testHostSwitchUnderAFixedThemeReachesTheContainer() throws {
        window.overrideUserInterfaceStyle = .dark
        appear()
        let container = try XCTUnwrap(keyboard.container)
        let chassis = try XCTUnwrap(container.subviews.compactMap { $0 as? SelectricChassisView }.first)
        let suite = "typeball.tests.dock.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        var settings = KeyboardSettings(suiteName: suite)
        settings.theme = .dark
        container.applyAppearance(settings)
        spin(0.1)
        XCTAssertTrue(chassis.openingsOnly)
        window.overrideUserInterfaceStyle = .light
        spin(0.1)
        XCTAssertFalse(chassis.openingsOnly)
    }

    /// Spotlight 强制 dark 外观时，依据已知系统外观决定是否覆盖为浅色并自绘机身。
    func testSpotlightFollowsKnownSystemAppearanceWithoutBreakingDarkMode() throws {
        let suite = "typeball.tests.spotlight.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let local = try XCTUnwrap(UserDefaults(suiteName: suite))
        let settings = KeyboardSettings(local: local, shared: nil)
        settings.theme = .system

        let host = UIView(frame: window.bounds)
        host.overrideUserInterfaceStyle = .dark
        window.addSubview(host)
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 375, height: 251))
        host.addSubview(container)
        container.systemDock = true
        container.applyAppearance(settings)
        let chassis = try XCTUnwrap(container.subviews.compactMap { $0 as? SelectricChassisView }.first)

        let vc = KeyboardViewController()
        vc.systemStyleSettingsOverride = settings
        vc.processStartTimeOverride = Date().timeIntervalSince1970 + 1000

        // 1. 浅色系统下的 Spotlight（appearance=.dark, host=.dark, known=.light）-> 覆盖为浅色并自绘机身。
        vc.seededSystemStyleOverride = .light
        let lightSpotlight = vc.resolveSystemStyle(appearance: .dark, host: .dark)
        XCTAssertEqual(lightSpotlight, .light)
        container.systemStyle = lightSpotlight
        container.layoutIfNeeded()
        XCTAssertEqual(container.overrideUserInterfaceStyle, .light)
        XCTAssertFalse(chassis.openingsOnly)
        XCTAssertEqual(container.backgroundColor?.cgColor.alpha, 1)

        // 2. 深色系统下的 Spotlight（appearance=.dark, host=.dark, known=.dark）-> 保持 .unspecified（透明深色底座）。
        vc.seededSystemStyleOverride = .dark
        let darkSpotlight = vc.resolveSystemStyle(appearance: .dark, host: .dark)
        XCTAssertEqual(darkSpotlight, .unspecified)
        container.systemStyle = darkSpotlight
        container.layoutIfNeeded()
        XCTAssertEqual(container.overrideUserInterfaceStyle, .unspecified)
        XCTAssertTrue(chassis.openingsOnly)
        XCTAssertLessThan(try XCTUnwrap(container.backgroundColor).cgColor.alpha, 0.02)

        // 3. 深色模式设置页（appearance=.light, host=.dark）-> 更新 known=.dark，不回退到浅色。
        vc.seededSystemStyleOverride = .light
        vc.processStartTimeOverride = Date().timeIntervalSince1970 - 10
        let settingsResult = vc.resolveSystemStyle(appearance: .light, host: .dark)
        XCTAssertEqual(settingsResult, .unspecified)
        XCTAssertEqual(settings.lastKnownSystemStyle, .dark)
        XCTAssertEqual(vc.currentKnownSystemStyle, .dark)

        // 4. 在普通 App 从浅色切到深色后再打开 Spotlight -> Spotlight 为深色（.unspecified）。
        let afterSwitch = vc.resolveSystemStyle(appearance: .dark, host: .dark)
        XCTAssertEqual(afterSwitch, .unspecified)
        container.systemStyle = afterSwitch
        container.layoutIfNeeded()
        XCTAssertTrue(chassis.openingsOnly)
    }
}
