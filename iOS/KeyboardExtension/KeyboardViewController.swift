import UIKit

/// Typeball 键盘扩展入口。薄壳：生命周期与系统边界，逻辑都在
/// TypistKeyboardController / MechanicalKeyboardView 中。
final class KeyboardViewController: UIInputViewController {

    private(set) var controller: TypistKeyboardController?
    private(set) var container: TypistKeyboardContainerView?
    private var proxy: DocumentProxy?

    // 界面在 viewDidDisappear 里已经拆掉；这里兜住没出现过就被释放的控制器：
    // UIKit 仍强引用根视图（_UIInputViewContent），不摘下来整套界面会一直留着。
    deinit { container?.removeFromSuperview() }

    override func viewDidLoad() {
        super.viewDidLoad()
        buildInterface()
    }

    private func buildInterface() {
        let controller = TypistKeyboardController(host: .keyboardExtension, deferPinyinLoad: true)
        controller.fullAccessProvider = { false }
        controller.switchKeyboard = { [weak self] in self?.advanceToNextInputMode() }
        let container = TypistKeyboardContainerView()
        container.systemDock = true
        view.backgroundColor = .clear
        view.isOpaque = false
        inputView?.backgroundColor = .clear
        inputView?.isOpaque = false
        container.keyboardView.inputModeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        container.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(container)
        NSLayoutConstraint.activate([
            container.topAnchor.constraint(equalTo: view.topAnchor),
            container.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            container.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        container.canCalibrate = { [weak self] in
            self?.heightProfile != nil && KeyboardHeightReference(self?.textDocumentProxy.documentContextBeforeInput) != nil
        }
        container.onCalibrate = { [weak self] in self?.applyCalibration() }
        controller.onNineKeyChanged = { [weak self] in self?.view.setNeedsLayout() }
        let proxy = DocumentProxy(controller: self)
        controller.onLanguageChanged = { [weak self] in
            let tag = $0 == .chinese ? "zh-Hans" : "en-US"
            if self?.primaryLanguage != tag { self?.primaryLanguage = tag }
        }
        self.controller = controller
        self.container = container
        self.proxy = proxy
        controller.attach(container: container, proxy: proxy)
    }

    // 固定主题时容器的外观不随宿主变，要在这里让它重新决定画不画机身。
    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        refreshSystemStyle()
        container?.setNeedsLayout()
    }

    // 扩展进程冷启动时 UIScreen.main.traitCollection.userInterfaceStyle 能准确反映真实系统外观，
    // 但若进程存活期间系统切换外观则不会实时更新；普通 App（keyboardAppearance != .dark）的
    // view.traitCollection.userInterfaceStyle 以及主 App 写入 App Group 的时间戳记录则总是实时值。
    private static let processStartTime = Date().timeIntervalSince1970
    private static var seededScreenStyle: UIUserInterfaceStyle = {
        let style = UIScreen.main.traitCollection.userInterfaceStyle
        return (style == .light || style == .dark) ? style : .unspecified
    }()
    private var lastPersistedSystemStyle: UIUserInterfaceStyle = .unspecified
    private var lastRecordedUsedAt: TimeInterval = 0
    private var hasAppeared = false
    /// 测试注入：替代 processStartTime / seededScreenStyle 与 KeyboardSettings。
    var systemStyleSettingsOverride: KeyboardSettings?
    var seededSystemStyleOverride: UIUserInterfaceStyle?
    var processStartTimeOverride: TimeInterval?

    private var systemStyleSettings: KeyboardSettings {
        systemStyleSettingsOverride ?? controller?.settings ?? KeyboardSettings()
    }

    var currentKnownSystemStyle: UIUserInterfaceStyle {
        let settings = systemStyleSettings
        let start = processStartTimeOverride ?? Self.processStartTime
        let seeded = seededSystemStyleOverride ?? Self.seededScreenStyle
        if let record = settings.lastKnownSystemStyleRecord, record.changedAt >= start {
            return record.style
        }
        if seeded == .light || seeded == .dark { return seeded }
        return settings.lastKnownSystemStyleRecord?.style ?? .unspecified
    }

    func resolveSystemStyle(appearance: UIKeyboardAppearance, host: UIUserInterfaceStyle,
                            recordHostStyle: Bool = true) -> UIUserInterfaceStyle {
        if appearance != .dark, host == .light || host == .dark {
            if recordHostStyle, lastPersistedSystemStyle != host {
                lastPersistedSystemStyle = host
                systemStyleSettings.lastKnownSystemStyle = host
            }
            return .unspecified
        }
        if appearance == .dark, host == .dark, currentKnownSystemStyle == .light {
            return .light
        }
        return .unspecified
    }

    private func refreshSystemStyle() {
        guard let container, let view = viewIfLoaded else { return }
        let appearance = textDocumentProxy.keyboardAppearance ?? .default
        let host = view.traitCollection.userInterfaceStyle
        container.systemStyle = resolveSystemStyle(
            appearance: appearance, host: host,
            recordHostStyle: hasAppeared && view.window != nil
        )
    }

    private var calibrationFit: (document: UUID, profile: String, height: CGFloat)?
    private var bodyHeight: NSLayoutConstraint?
    private var heightProfile: KeyboardHeightProfile? {
        guard let window = view.window, traitCollection.userInterfaceIdiom == .phone else { return nil }
        return KeyboardHeightProfile(screen: window.screen.bounds.size, width: view.bounds.width,
            compactHeight: traitCollection.verticalSizeClass == .compact,
            system: ProcessInfo.processInfo.operatingSystemVersion,
            nineKey: controller?.settings.nineKey ?? false)
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        refreshSystemStyle()
        // UIKit may change its switch key when the keyboard is re-docked.
        container?.showsGlobe = needsInputModeSwitchKey
        controller?.synchronizeReturnFace()
        let profile = heightProfile
        let fit = calibrationFit.flatMap { fit -> CGFloat? in
            guard fit.document == textDocumentProxy.currentDocumentID, fit.profile == profile?.key,
                  KeyboardHeightReference(textDocumentProxy.documentContextBeforeInput) != nil else { return nil }
            return fit.height
        }
        guard let height = fit ?? profile?.mechanicalHeight(
            width: view.bounds.width, screenHeight: view.window?.screen.bounds.height ?? 0,
            compact: traitCollection.verticalSizeClass == .compact
        ) else {
            bodyHeight?.isActive = false
            return
        }
        if bodyHeight == nil {
            bodyHeight = view.heightAnchor.constraint(equalToConstant: height)
            bodyHeight?.priority = UILayoutPriority(999)
        }
        if bodyHeight?.constant != height { bodyHeight?.constant = height }
        if bodyHeight?.isActive != true { bodyHeight?.isActive = true }
    }

    private var calibrationTimer: Timer?
    private func applyCalibration() {
        guard let initial = KeyboardHeightReference(textDocumentProxy.documentContextBeforeInput),
              let document = textDocumentProxy.currentDocumentID,
              let profile = heightProfile else { return }
        calibrationTimer?.invalidate()
        var lastRequest: (body: CGFloat, time: TimeInterval)?
        var checks = 0
        // The host may resize its own accessory area after our first height
        // change. Re-read the paired measurement until the complete frames agree.
        func refine() -> Bool {
            guard self.textDocumentProxy.currentDocumentID == document, self.heightProfile?.key == profile.key,
                  let sample = KeyboardHeightReference(self.textDocumentProxy.documentContextBeforeInput),
                  sample.native == initial.native, let window = self.view.window,
                  let body = sample.adjustedBody(self.view.bounds, hostWidth: window.screen.bounds.width) else { return true }
            if sample.current == sample.native {
                profile.saveCalibration(body: self.view.bounds.height, occupied: CGFloat(sample.native))
                return true
            }
            checks += 1
            guard checks <= 16 else { return true }
            let now = ProcessInfo.processInfo.systemUptime
            if let lastRequest {
                // Wait for the requested body and its host animation to settle.
                // UIKit can grow an accessory by exactly the amount we shrank
                // the body, leaving the first reported total unchanged.
                guard abs(self.view.bounds.height-lastRequest.body) <= 1,
                      now-lastRequest.time >= 0.45 else { return false }
            }
            self.calibrationFit = (document, profile.key, body)
            self.view.setNeedsLayout()
            lastRequest = (body, now)
            return false
        }
        container?.dismissSettingsPanel()
        guard !refine() else { return }
        let timer = Timer(timeInterval: 0.20, repeats: true) { timer in
            if refine() { timer.invalidate() }
        }
        calibrationTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if container == nil { buildInterface() }
        refreshSystemStyle()
        KeyboardPerfTrace.shared.measure(.keyboardAppear) {
            container?.showsGlobe = needsInputModeSwitchKey
            let audioAllowed = hasFullAccess
            if audioAllowed {
                let settings = KeyboardSettings()
                settings.recordFullAccess()
                recordKeyboardUsedThrottled(settings)
            }
            controller?.fullAccessProvider = { audioAllowed }
            controller?.synchronizeField(force: true)
            controller?.textDidChange()
            controller?.reloadSettings()
            controller?.keyboardWillAppear()
        }
    }

    func recordKeyboardUsedThrottled(_ settings: KeyboardSettings? = nil, now: TimeInterval = Date().timeIntervalSince1970) {
        guard hasFullAccess, now - lastRecordedUsedAt >= 5 else { return }
        lastRecordedUsedAt = now
        (settings ?? systemStyleSettings).recordKeyboardUsed(now: now)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasAppeared = true
        refreshSystemStyle()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        controller?.handleMemoryWarning()
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        controller?.textDidChange()
        if controller?.isCursorDragging != true {
            view.setNeedsLayout()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        hasAppeared = false
        calibrationTimer?.invalidate()
        calibrationTimer = nil
        calibrationFit = nil
        controller?.keyboardWillDisappear()
    }

    // R65：不等 UIKit 释放本控制器（收起后约 1 s），否则快速再开时两套界面并存，超过内存上限。
    // 组词已在 viewWillDisappear 里存好。
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        container?.removeFromSuperview()
        container = nil
        controller = nil
        proxy = nil
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        refreshSystemStyle()
        // 光标移动/选区变化后旧候选失效，按新上下文重算。
        controller?.textDidChange()
    }
}

private extension UITextDocumentProxy {
    /// UIKit 把 documentIdentifier 声明为非空，但切换输入框的瞬间会返回 nil，
    /// 直接读取会在桥接成 UUID 时崩溃。
    var currentDocumentID: UUID? {
        perform(#selector(getter: UITextDocumentProxy.documentIdentifier))?.takeUnretainedValue() as? UUID
    }
}

/// textDocumentProxy → TypistTextProxy 适配。
final class DocumentProxy: TypistTextProxy {

    private weak var controller: KeyboardViewController?

    init(controller: KeyboardViewController) {
        self.controller = controller
    }

    var contextBefore: String? {
        guard let document = controller?.textDocumentProxy, document.selectedText?.isEmpty != false else { return nil }
        // UIKit can return nil at the start of an empty document. Keep withheld
        // context distinct from a confirmed empty field.
        return document.documentContextBeforeInput ?? (document.hasText ? nil : "")
    }

    var contextAfter: String? { controller?.textDocumentProxy.documentContextAfterInput }
    var hasSelection: Bool { controller?.textDocumentProxy.selectedText?.isEmpty == false }
    var documentID: UUID? { controller?.textDocumentProxy.currentDocumentID }
    var keyboardType: UIKeyboardType { controller?.textDocumentProxy.keyboardType ?? .default }
    var returnKeyType: UIReturnKeyType { controller?.textDocumentProxy.returnKeyType ?? .default }
    var isSecureTextEntry: Bool { controller?.textDocumentProxy.isSecureTextEntry == true }
    var autocorrectionType: UITextAutocorrectionType { controller?.textDocumentProxy.autocorrectionType ?? .default }

    func moveCursor(by steps: Int) {
        controller?.textDocumentProxy.adjustTextPosition(byCharacterOffset: steps)
    }

    func insertText(_ text: String) {
        controller?.textDocumentProxy.insertText(text)
        controller?.recordKeyboardUsedThrottled()
    }

    func deleteBackward() {
        controller?.textDocumentProxy.deleteBackward()
    }

    var autocapitalizationType: UITextAutocapitalizationType {
        controller?.textDocumentProxy.autocapitalizationType ?? .sentences
    }
}
