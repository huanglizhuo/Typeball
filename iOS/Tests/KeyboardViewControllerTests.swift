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
        for key in ["clothtype.language", "clothtype.language.changedAt"] {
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
}
