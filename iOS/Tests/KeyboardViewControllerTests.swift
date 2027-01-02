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

    /// 系统底座（键盘扩展）自己画底色，可能是深色：搪瓷要铺满整个视图，不圆角、不遮罩。
    func testDockedContainerFillsItsViewWithoutRoundedCornersOrMask() {
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 375, height: 251))
        window.addSubview(container)
        container.systemDock = true
        container.layoutIfNeeded()
        XCTAssertEqual(container.layer.cornerRadius, 0)
        XCTAssertNil(container.layer.mask)
        container.systemDock = false
        container.layoutIfNeeded()
        XCTAssertGreaterThan(container.layer.cornerRadius, 0)
    }
}
