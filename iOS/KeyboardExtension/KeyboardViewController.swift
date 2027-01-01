import UIKit

/// Typeball 键盘扩展入口。薄壳：生命周期与系统边界，逻辑都在
/// TypistKeyboardController / MechanicalKeyboardView 中。
final class KeyboardViewController: UIInputViewController {

    private var controller: TypistKeyboardController!
    private var container: TypistKeyboardContainerView!
    private var proxy: DocumentProxy!

    // 键盘收起后 UIKit 仍强引用根视图（_UIInputViewContent），只释放控制器。
    // 不摘下来，每唤起一次就多留一整套界面（约 22 MB），累积后扩展可能因内存超限被系统结束。
    deinit { container?.removeFromSuperview() }

    override func viewDidLoad() {
        super.viewDidLoad()

        controller = TypistKeyboardController(host: .keyboardExtension)
        controller.fullAccessProvider = { false }
        controller.switchKeyboard = { [weak self] in self?.advanceToNextInputMode() }
        container = TypistKeyboardContainerView()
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
        proxy = DocumentProxy(controller: self)
        controller.onLanguageChanged = { [weak self] in
            let tag = $0 == .chinese ? "zh-Hans" : "en-US"
            if self?.primaryLanguage != tag { self?.primaryLanguage = tag }
        }
        controller.attach(container: container, proxy: proxy)
    }

    private var calibrationFit: (document: UUID, profile: String, height: CGFloat)?
    private var bodyHeight: NSLayoutConstraint?
    private var heightProfile: KeyboardHeightProfile? {
        guard let window = view.window, traitCollection.userInterfaceIdiom == .phone else { return nil }
        return KeyboardHeightProfile(screen: window.screen.bounds.size, width: view.bounds.width,
            compactHeight: traitCollection.verticalSizeClass == .compact,
            system: ProcessInfo.processInfo.operatingSystemVersion)
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        // UIKit may change its switch key when the keyboard is re-docked.
        container.showsGlobe = needsInputModeSwitchKey
        controller.synchronizeReturnFace()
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
        container.dismissSettingsPanel()
        guard !refine() else { return }
        let timer = Timer(timeInterval: 0.20, repeats: true) { timer in
            if refine() { timer.invalidate() }
        }
        calibrationTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        KeyboardPerfTrace.shared.measure(.keyboardAppear) {
            container.showsGlobe = needsInputModeSwitchKey
            let audioAllowed = hasFullAccess
            if audioAllowed { KeyboardSettings().recordFullAccess() }
            controller.fullAccessProvider = { audioAllowed }
            controller.synchronizeField(force: true)
            controller.textDidChange()
            controller.reloadSettings()
            controller.keyboardWillAppear()
        }
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        controller?.textDidChange()
        view.setNeedsLayout()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        calibrationTimer?.invalidate()
        calibrationTimer = nil
        calibrationFit = nil
        controller.keyboardWillDisappear()
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        // 光标移动/选区变化后旧候选失效，按新上下文重算。
        controller.textDidChange()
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
    }

    func deleteBackward() {
        controller?.textDocumentProxy.deleteBackward()
    }

    var autocapitalizationType: UITextAutocapitalizationType {
        controller?.textDocumentProxy.autocapitalizationType ?? .sentences
    }
}
