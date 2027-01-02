import UIKit

private final class TrialTextView: UITextView {
    var measuringJapanese = true
    override var textInputMode: UITextInputMode? {
        if measuringJapanese, let mode = UITextInputMode.activeInputModes.first(where: { $0.primaryLanguage?.hasPrefix("ja") == true }) {
            return mode
        }
        return super.textInputMode
    }
}

private final class MeasuredInputView: UIInputView {
    init(frame: CGRect) {
        super.init(frame: frame, inputViewStyle: .default)
        isOpaque = false
        backgroundColor = .clear
        autoresizingMask = [.flexibleWidth]
    }
    required init?(coder: NSCoder) { fatalError() }

    var keyboardHeight: CGFloat? {
        didSet {
            allowsSelfSizing = keyboardHeight != nil
            invalidateIntrinsicContentSize()
            if let keyboardHeight { frame.size.height = keyboardHeight }
        }
    }
    override var intrinsicContentSize: CGSize {
        guard let keyboardHeight else { return super.intrinsicContentSize }
        return CGSize(width: UIView.noIntrinsicMetric, height: keyboardHeight)
    }
    override func systemLayoutSizeFitting(_ targetSize: CGSize,
            withHorizontalFittingPriority horizontal: UILayoutPriority,
            verticalFittingPriority vertical: UILayoutPriority) -> CGSize {
        var result = super.systemLayoutSizeFitting(targetSize, withHorizontalFittingPriority: horizontal,
                                                   verticalFittingPriority: vertical)
        if let keyboardHeight { result.height = keyboardHeight }
        return result
    }
    override func systemLayoutSizeFitting(_ targetSize: CGSize) -> CGSize {
        var result = super.systemLayoutSizeFitting(targetSize)
        if let keyboardHeight { result.height = keyboardHeight }
        return result
    }
}

/// 试打页：工作台纸面 + 与扩展同一套键盘（候选栏 + 机械键阵 + 音效）。
/// 机械键盘容器直接作为 UITextView 的 inputView：
/// 使用同一试打框中的原生键盘测量停靠高度，并提供切回系统输入的入口。
final class TrialViewController: UIViewController, UITextViewDelegate {

    private var textView: TrialTextView!
    private var container: TypistKeyboardContainerView!
    private var paper: TrialPaperView!
    private let dock = UIView()
    private let paperUnderDock = UIView()
    private let model = WorkbenchStyle.text("", style: .caption2, size: 11, weight: .medium,
                                            color: WorkbenchStyle.Trial.model)
    private var draftStore: TrialDraftStore?
    private var performingKey = false
    private var playback: Task<Void, Never>?
    private var replayPage = KeyboardPage.letters
    private var replayLanguage: InputLanguage = .english
    private var replayShift = ShiftState.off
    private var draftSelection: NSRange?
    private var clearedDraft: (String, NSRange)?
    private var undoTimeout: Task<Void, Never>?
    private let playButton = UIButton(configuration: .plain())
    private let shareButton = UIBarButtonItem(image: UIImage(systemName: "square.and.arrow.up"), style: .plain, target: nil, action: nil)
    private let moreButton = UIBarButtonItem(image: UIImage(systemName: "ellipsis"), menu: nil)
    private lazy var undoClearButton: UIButton = {
        var configuration = UIButton.Configuration.filled()
        configuration.title = String(localized: "已清空 · 撤销")
        configuration.baseBackgroundColor = WorkbenchStyle.Trial.undoBackground
        configuration.baseForegroundColor = .white
        configuration.cornerStyle = .capsule
        let button = UIButton(configuration: configuration)
        button.accessibilityLabel = String(localized: "撤销清空")
        button.accessibilityIdentifier = "trial.undoClear"
        button.addTarget(self, action: #selector(undoClear), for: .touchUpInside)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.isHidden = true
        return button
    }()

    private func configureToolbar() {
        let heading = WorkbenchStyle.text(String(localized: "试打"), style: .headline, size: 18, weight: .semibold,
                                           color: WorkbenchStyle.Trial.title)
        heading.accessibilityTraits.insert(.header)
        model.text = "Typeball"
        model.numberOfLines = 1
        model.adjustsFontSizeToFitWidth = true
        model.minimumScaleFactor = 0.8
        let titleView = WorkbenchStyle.column([heading, model], spacing: 1)
        titleView.alignment = .center
        // 导航栏和系统一样不随最大几档字号放大。
        titleView.maximumContentSizeCategory = .extraExtraExtraLarge
        playButton.maximumContentSizeCategory = .extraExtraExtraLarge
        navigationItem.titleView = titleView

        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        navigationItem.standardAppearance = appearance
        navigationItem.scrollEdgeAppearance = appearance
        navigationItem.compactAppearance = appearance
        navigationItem.compactScrollEdgeAppearance = appearance

        playButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        playButton.addTarget(self, action: #selector(togglePlayback), for: .touchUpInside)
        setReplayButton(playing: false)
        let playItem = UIBarButtonItem(customView: playButton)
        shareButton.target = self
        shareButton.action = #selector(shareManuscript)
        shareButton.accessibilityLabel = String(localized: "分享")
        shareButton.accessibilityIdentifier = "trial.share"
        shareButton.tintColor = WorkbenchStyle.Trial.title
        moreButton.accessibilityLabel = String(localized: "更多")
        moreButton.accessibilityIdentifier = "trial.more"
        moreButton.tintColor = WorkbenchStyle.Trial.title
        if #available(iOS 26, *) {
            playItem.hidesSharedBackground = true
            shareButton.hidesSharedBackground = true
            moreButton.hidesSharedBackground = true
        }
        navigationItem.rightBarButtonItems = [moreButton, shareButton, playItem]
    }

    private func setReplayButton(playing: Bool) {
        var configuration = UIButton.Configuration.plain()
        configuration.title = playing ? String(localized: "停止") : String(localized: "重播")
        configuration.image = UIImage(systemName: playing ? "stop.fill" : "play.fill")
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        configuration.imagePadding = 4
        configuration.baseForegroundColor = WorkbenchStyle.Trial.title
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 6, bottom: 12, trailing: 6)
        // 全局字号不受按钮的上限约束，这里自己限一次。
        let largest = UITraitCollection(preferredContentSizeCategory: .extraExtraExtraLarge)
        let category = traitCollection.preferredContentSizeCategory
        let limit = category > .extraExtraExtraLarge ? largest : traitCollection
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var result = attributes
            result.font = .preferredFont(forTextStyle: .subheadline, compatibleWith: limit)
            return result
        }
        playButton.configuration = configuration
        playButton.accessibilityLabel = playing ? String(localized: "停止重播") : String(localized: "重播打字")
    }

    private func updateOptions() {
        let keyboardVisible = textView.isFirstResponder
        let visibility = UIAction(title: keyboardVisible ? String(localized: "收起键盘") : String(localized: "显示键盘"),
                                  image: UIImage(systemName: keyboardVisible ? "keyboard.chevron.compact.down" : "keyboard"),
                                  attributes: playback == nil ? [] : [.disabled]) { [weak self] _ in
            guard let self else { return }
            if self.textView.isFirstResponder { self.textView.resignFirstResponder() }
            else { self.textView.becomeFirstResponder() }
        }
        let input = UIAction(title: wantsMechanical ? String(localized: "切换系统键盘") : String(localized: "返回打字机键盘"),
                             image: UIImage(systemName: "globe"), attributes: playback == nil ? [] : [.disabled]) { [weak self] _ in
            guard let self else { return }
            if self.wantsMechanical { self.useSystemKeyboard() }
            else { self.returnToMechanicalKeyboard() }
        }
        let clear = UIAction(title: String(localized: "清空文稿"), image: UIImage(systemName: "trash"),
                            identifier: UIAction.Identifier("trial.clear"),
                            attributes: textView.hasText ? [.destructive] : [.destructive, .disabled]) { [weak self] _ in
            self?.clearManuscript()
        }
        let share = UIAction(title: String(localized: "分享稿纸"), image: UIImage(systemName: "square.and.arrow.up"),
                             attributes: textView.hasText && playback == nil ? [] : [.disabled]) { [weak self] _ in
            self?.shareManuscript()
        }
        let gestures = UIAction(title: String(localized: "手势与技巧"), image: UIImage(systemName: "hand.tap")) { [weak self] _ in
            self?.openGestureGuide()
        }
        let options: [UIMenuElement] = [visibility, input, share, gestures, UIMenu(options: .displayInline, children: [clear])]
        moreButton.menu = UIMenu(children: options)
        shareButton.isEnabled = textView.hasText && playback == nil
    }

    private var controller: TypistKeyboardController!

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "试打")
        view.backgroundColor = WorkbenchStyle.page
        configureToolbar()

        textView = TrialTextView()
        textView.autocapitalizationType = .sentences
        paper = TrialPaperView(editor: textView)
        paper.translatesAutoresizingMaskIntoConstraints = false
        // The system draws its translucent keyboard controls over the host.
        // A warm backing under the dock keeps the paper stage out of the glass.
        textView.keyboardAppearance = .light
        dock.translatesAutoresizingMaskIntoConstraints = false
        dock.isHidden = true
        // 垫在系统键盘下面（它固定浅色），不随深色键盘变。
        dock.backgroundColor = KeyboardColor.edge.resolvedColor(with: .init(userInterfaceStyle: .light))
        if #available(iOS 26, *) {
            dock.layer.maskedCorners = SelectricChassisView.topCorners
            dock.layer.cornerRadius = SelectricChassisView.dockRadius
            dock.clipsToBounds = true
        }
        let tint = UIView(frame: dock.bounds)
        tint.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        tint.backgroundColor = UIColor(rgb: 0x945800)
        tint.layer.cornerRadius = 56
        tint.layer.cornerCurve = .continuous
        dock.addSubview(tint)
        dock.isUserInteractionEnabled = false
        // The system arc is wider than the paper margin. Let the stock
        // continue behind it without shifting the editor or its printing line.
        paperUnderDock.backgroundColor = WorkbenchStyle.Trial.paper
        paperUnderDock.isUserInteractionEnabled = false
        view.addSubview(paperUnderDock)
        view.addSubview(dock)
        NSLayoutConstraint.activate([
            dock.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            dock.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            dock.topAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            dock.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        view.addSubview(paper)
        view.addSubview(undoClearButton)

        controller = TypistKeyboardController(host: .inAppDemo)
        controller.onNineKeyChanged = { [weak self] in self?.refreshHeight() }
        container = TypistKeyboardContainerView()
        // 系统键盘从右上角菜单切换，这个键位留给中/英键。
        container.showsGlobe = false
        paper.onCaretPosition = { [weak self] fraction, animated in
            self?.container.keyboardView.followCaret(fraction, animated: animated)
        }
        paper.onFillSample = { [weak self] in
            self?.fillSampleManuscript()
        }
        container.frame = inputSurface.bounds
        container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        inputSurface.addSubview(container)
        do {
            let store = try TrialDraftStore.open()
            let saved = try store?.load()
            let text = saved?.0 ?? ""
            let selection = saved?.1 ?? NSRange(location: text.utf16.count,length: 0)
            paper.loadDraft(text, selection: selection)
            draftStore = store
            if saved == nil { saveDraft() }
        } catch { navigationItem.prompt = String(localized: "未能读取草稿") }
        textView.accessibilityIdentifier = "trial.manuscript"
        textView.delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardChanged(_:)),
            name: UIResponder.keyboardDidChangeFrameNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(nativeWillShow(_:)),
            name: UIResponder.keyboardWillShowNotification, object: nil)
        updateOptions()
        updateDocumentActions()
        controller.willPerformKey = { [weak self] _ in self?.performingKey = true }
        controller.didPerformKey = { [weak self] in
            self?.performingKey = false
            self?.documentChanged()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(stopPlayback),
            name: UIApplication.willResignActiveNotification, object: nil)
        let textProxy = TextViewProxy(textView: textView)
        textProxy.onFloatingCursorChanged = { [weak self] active in
            guard let self else { return }
            self.paper.setFloatingCursor(active: active)
            if !active { self.saveDraft() }
        }
        textProxy.onFloatingCursorPoint = { [weak self] point in
            self?.paper.followFloatingCursor(at: point)
        }
        controller.attach(container: container, proxy: textProxy)
        container.onPinyinChange = { [weak self] composing in
            self?.paper.setComposing(composing)
            self?.updateDocumentActions()
        }

        NSLayoutConstraint.activate([
            paper.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 9),
            paper.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            paper.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            paper.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            undoClearButton.topAnchor.constraint(equalTo: paper.topAnchor, constant: 10),
            undoClearButton.trailingAnchor.constraint(equalTo: paper.trailingAnchor, constant: -24),
            undoClearButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
    }

    private var inputSurface = MeasuredInputView(frame: .zero)
    private var wantsMechanical = true
    private static var lastDocked: (size: CGSize, language: String?, height: CGFloat)?
    static func invalidateDockedHeight() { lastDocked = nil }
    private var measuredHeight: CGFloat?
    private var didFocus = false

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let docked = view.keyboardLayoutGuide.layoutFrame.height > view.safeAreaInsets.bottom + 90
        dock.isHidden = wantsMechanical || !docked || UIAccessibility.isReduceTransparencyEnabled
            || traitCollection.userInterfaceIdiom != .phone || traitCollection.verticalSizeClass == .compact
        paperUnderDock.isHidden = dock.isHidden || dock.layer.cornerRadius == 0
        paperUnderDock.frame = CGRect(x: paper.frame.minX + TrialPaperView.sideInset, y: paper.frame.maxY,
            width: max(0, paper.bounds.width - 2 * TrialPaperView.sideInset), height: dock.layer.cornerRadius)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if isViewLoaded, traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            followAppearance()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        controller.reloadSettings()
        controller.keyboardWillAppear()
        // R69.11 设置页可能换了九宫格，横屏高度跟着变。
        if didFocus { refreshHeight() }
        if !didFocus {
            didFocus = true
            if let known = preferredDockHeight {
                measuredHeight = known
                showMechanical()
            } else if let last = Self.lastDocked, last.size == view.window?.bounds.size,
               last.language == textView.textInputMode?.primaryLanguage {
                measuredHeight = last.height
                showMechanical()
            }
            textView.becomeFirstResponder()
            // Hardware keyboards may never report a docked software frame.
            DispatchQueue.main.asyncAfter(deadline: .now()+0.65) { [weak self] in
                guard let self, self.view.window != nil, self.wantsMechanical, self.textView.inputView == nil else { return }
                self.showMechanical()
            }
        }
    }
    /// 通知里停靠在底部的键盘高度；浮动或收起时 nil。
    private func dockedHeight(_ note: Notification, in window: UIWindow) -> CGFloat? {
        guard let rect = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return nil }
        let frame = window.convert(rect, from: window.screen.coordinateSpace)
        let height = window.bounds.intersection(frame).height
        guard frame.width >= window.bounds.width-2, frame.maxY >= window.bounds.maxY-1, height > 90 else { return nil }
        return height
    }
    // The final docked frame is available before the native presentation
    // animation ends. Install our surface on the next main-loop turn.
    @objc private func nativeWillShow(_ note: Notification) {
        guard wantsMechanical, textView.inputView == nil, textView.isFirstResponder, let window = view.window,
              let height = dockedHeight(note, in: window) else { return }
        measuredHeight = height
        Self.lastDocked = (window.bounds.size, textView.textInputMode?.primaryLanguage, height)
        DispatchQueue.main.async { [weak self] in
            guard let self, self.wantsMechanical, self.textView.isFirstResponder, self.textView.inputView == nil else { return }
            self.showMechanical()
        }
    }
    @objc private func keyboardChanged(_ note: Notification) {
        guard textView.isFirstResponder, let window = view.window,
              let height = dockedHeight(note, in: window) else { return }
        if textView.inputView == nil {
            measuredHeight = height
            Self.lastDocked = (window.bounds.size, textView.textInputMode?.primaryLanguage, height)
            if wantsMechanical { showMechanical() }
        } else if let target = measuredHeight, abs(target-height)>1 {
            let corrected = inputSurface.bounds.height+target-height
            if corrected > 90, abs(inputSurface.frame.height-corrected)>1 {
                inputSurface.keyboardHeight = corrected
                textView.reloadInputViews()
            }
        }
    }
    private var preferredDockHeight: CGFloat? {
        guard let window = view.window, traitCollection.userInterfaceIdiom == .phone else { return nil }
        return KeyboardHeightProfile(screen: window.screen.bounds.size, width: window.bounds.width,
            compactHeight: traitCollection.verticalSizeClass == .compact,
            system: ProcessInfo.processInfo.operatingSystemVersion,
            nineKey: controller.settings.nineKey)
            .trialHeight(size: window.bounds.size, safe: window.safeAreaInsets.bottom,
                         compact: traitCollection.verticalSizeClass == .compact)
    }
    private func showMechanical() {
        wantsMechanical = true
        inputSurface.frame.size.width = view.bounds.width
        measuredHeight = preferredDockHeight ?? measuredHeight
        textView.measuringJapanese = false
        inputSurface.keyboardHeight = measuredHeight
        container.bottomClearance = view.window?.safeAreaInsets.bottom ?? 0
        followAppearance()
        textView.inputView = inputSurface
        textView.reloadInputViews()
        updateOptions()
    }
    private func refreshHeight() {
        if wantsMechanical, textView.inputView != nil { showMechanical() }
    }
    /// 稿纸和系统键盘固定浅色，会传给 inputView；打字机键盘改按本页的外观（系统或「外观」设置，R25）。
    private func followAppearance() {
        inputSurface.overrideUserInterfaceStyle = traitCollection.userInterfaceStyle
    }
    private func useSystemKeyboard() {
        wantsMechanical = false
        textView.measuringJapanese = false
        controller.keyboardWillDisappear()
        textView.inputView = nil
        textView.reloadInputViews()
        textView.becomeFirstResponder()
        updateOptions()
    }
    private func returnToMechanicalKeyboard() {
        controller.reloadSettings()
        showMechanical()
        textView.becomeFirstResponder()
    }
    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        stopPlayback()
        guard wantsMechanical, textView?.isFirstResponder == true else { return }
        // Keep the keyboard attached during rotation. UIKit can cache the old
        // dock height for an input view, so give the resized tray a new host.
        measuredHeight = nil
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            guard let self, self.wantsMechanical, self.textView.isFirstResponder,
                  let window = self.view.window else { return }
            let compact = self.traitCollection.verticalSizeClass == .compact
            let fallback = min(compact ? 214 : 334, window.bounds.height * 0.53)
            let previous = Self.lastDocked
            let matches = previous?.size == window.bounds.size && previous?.language == self.textView.textInputMode?.primaryLanguage
            let height = self.preferredDockHeight ?? (matches ? previous?.height : nil) ?? fallback
            let frame = CGRect(x: 0, y: 0, width: window.bounds.width, height: height)
            self.inputSurface = MeasuredInputView(frame: frame)
            self.container.frame = self.inputSurface.bounds
            self.inputSurface.addSubview(self.container)
            self.measuredHeight = height
            self.showMechanical()
        }
    }
    func textViewDidBeginEditing(_ textView: UITextView) { updateOptions() }
    func textViewDidEndEditing(_ textView: UITextView) { updateOptions() }
    func textViewDidChangeSelection(_ textView: UITextView) {
        guard playback == nil else { return }
        controller?.textDidChange()
        if !performingKey && !paper.isFloatingCursorActive {
            paper.position(animated: true)
            saveDraft()
        }
    }
    func textViewDidChange(_ textView: UITextView) {
        guard playback == nil else { return }
        if !performingKey { documentChanged() }
        controller?.textDidChange()
    }
    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        return playback == nil
    }
    private func updateDocumentActions() {
        let hasText = textView.hasText
        textView.accessibilityHint = hasText || paper.isComposing ? nil : String(localized: "敲一个键，开始试打")
        let canShare = hasText && playback == nil
        shareButton.isEnabled = canShare
        guard playButton.isEnabled != hasText else { return }
        playButton.isEnabled = hasText
        updateOptions()
    }

    private func fillSampleManuscript() {
        guard playback == nil, !textView.hasText else { return }
        let sample = controller.inputLanguage == .chinese
            ? String(localized: "你好，世界。\n打字机装在口袋里。")
            : "Hello, world.\nA typewriter in my pocket."
        paper.loadDraft(sample, selection: NSRange(location: sample.utf16.count, length: 0))
        controller.textDidChange()
        documentChanged()
    }

    private func openGestureGuide() {
        navigationController?.pushViewController(GestureGuideViewController(), animated: true)
    }
    private func documentChanged() {
        if textView.hasText, clearedDraft != nil { dismissClearUndo() }
        paper.position(animated: true, edited: true)
        updateDocumentActions()
        saveDraft()
    }
    @objc private func clearManuscript() {
        stopPlayback()
        guard let manuscript = textView.text, !manuscript.isEmpty else { return }
        let previous = (manuscript, textView.selectedRange)
        controller.keyboardWillDisappear()
        paper.loadDraft("", selection: NSRange(location: 0,length: 0))
        textView.undoManager?.removeAllActions()
        controller.textDidChange()
        documentChanged()
        textView.becomeFirstResponder()
        dismissClearUndo()
        clearedDraft = previous
        undoClearButton.isHidden = false
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: String(localized: "文稿已清空，可以撤销"))
        } else {
            undoTimeout = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .seconds(6)) } catch { return }
                self?.dismissClearUndo()
            }
        }
    }

    @objc private func undoClear() {
        guard let (manuscript, selection) = clearedDraft, !textView.hasText else { return }
        dismissClearUndo()
        paper.loadDraft(manuscript, selection: selection)
        controller.textDidChange()
        documentChanged()
    }

    private func dismissClearUndo() {
        undoTimeout?.cancel()
        undoTimeout = nil
        clearedDraft = nil
        undoClearButton.isHidden = true
    }

    private var sharing = false

    @objc private func shareManuscript() {
        guard playback == nil, !sharing, let manuscript = textView.text, !manuscript.isEmpty else { return }
        sharing = true
        let width = paper.sheetWidth
        let screenScale = traitCollection.displayScale
        Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Result { try Self.writeShareImage(manuscript, width: width, screenScale: screenScale) }
            }.value
            guard let self else { return }
            self.sharing = false
            guard self.view.window != nil, self.presentedViewController == nil, self.playback == nil else { return }
            switch result {
            case .success(let url?): self.presentShare(url)
            case .success(nil): self.showShareFailure(String(localized: "文稿太长，无法放进一张图片。请删减后再分享。"))
            case .failure: self.showShareFailure(String(localized: "未能生成图片，请稍后再试。"))
            }
        }
    }

    /// The only share image kept is the newest one, in the cache directory.
    private nonisolated static func writeShareImage(_ text: String, width: CGFloat, screenScale: CGFloat) throws -> URL? {
        let files = FileManager.default
        let folder = files.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("share")
        try? files.removeItem(at: folder)
        guard let data = TrialPaperView.shareImage(text, width: width, screenScale: screenScale)?.pngData() else { return nil }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(String(localized: "稿纸.png"))
        try data.write(to: url, options: .atomic)
        return url
    }

    private func presentShare(_ url: URL) {
        let typing = textView.isFirstResponder
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.popoverPresentationController?.barButtonItem = shareButton
        sheet.completionWithItemsHandler = { [weak self] _, _, _, _ in
            guard let self, typing, self.view.window != nil else { return }
            self.textView.becomeFirstResponder()
        }
        present(sheet, animated: true)
    }

    private func showShareFailure(_ message: String) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "好"), style: .default))
        present(alert, animated: true)
    }

    private func saveDraft() {
        guard let draftStore else { return }
        do {
            try draftStore.save(textView.text ?? "", selection: textView.selectedRange)
            if navigationItem.prompt == String(localized: "草稿尚未保存") { navigationItem.prompt = nil }
        } catch { navigationItem.prompt = String(localized: "草稿尚未保存") }
    }

    @objc private func togglePlayback() {
        if playback != nil { stopPlayback(); return }
        controller.stopCompletion()
        let manuscript = textView.text ?? ""
        guard !manuscript.isEmpty else { return }
        if !wantsMechanical { showMechanical() }
        textView.becomeFirstResponder()
        draftSelection = textView.selectedRange
        container.dismissSettingsPanel()
        container.replaying = true
        replayPage = .letters
        replayLanguage = controller.inputLanguage
        replayShift = .off
        container.keyboardView.rows = KeyboardLayout.rows(page: replayPage, shift: .off, language: replayLanguage)
        container.keyboardView.setShiftState(.off)
        playButton.accessibilityValue = nil
        setReplayButton(playing: true)
        let rewind = UIAccessibility.isReduceMotionEnabled ? 0.0 : 0.52
        paper.rewind(duration: rewind)
        playback = Task { @MainActor [weak self] in
            guard let self else { return }
            let clock = ContinuousClock()
            var next = clock.now.advanced(by: .milliseconds(Int(rewind*1000)))
            for character in manuscript {
                do { try await clock.sleep(until: next) } catch { return }
                guard !Task.isCancelled else { return }
                let started = clock.now
                var landed = false
                let printCharacter = { [weak self] in
                    guard let self, self.playback != nil, !landed else { return }
                    self.paper.type(String(character))
                    landed = true
                }
                let step = self.prepareReplayStep(for: character)
                self.container.keyboardView.animateKey(step.key, ballKey: String(character), impact: printCharacter)
                // Changing pages can retire the previous key's animation.
                // Wait for its ink before advancing, even if rendering runs late.
                while !landed {
                    do { try await Task.sleep(for: .milliseconds(12)) } catch { return }
                    if !landed, !self.container.keyboardView.hasPendingReplayImpact {
                        // A layout or appearance change may discard an in-flight stroke.
                        self.container.keyboardView.onProgrammaticStrike?(step.key)
                        self.container.keyboardView.onStrike?(step.key)
                        printCharacter()
                    }
                }
                // Keep a fixed beat across rendering work and page changes.
                // After a long interruption restart from now instead of bursting.
                if started - next > .milliseconds(120) { next = started }
                next = next.advanced(by: .milliseconds(120))
            }
            do { try await clock.sleep(until: next.advanced(by: .milliseconds(150))) } catch { return }
            #if DEBUG
            if UserDefaults.standard.string(forKey: "ct-draft-qa") != nil {
                self.playButton.accessibilityValue = self.paper.replayText.utf8.elementsEqual(manuscript.utf8) ? "replay-matched" : "replay-mismatch"
            }
            #endif
            self.stopPlayback()
        }
        updateOptions()
    }
    private func prepareReplayStep(for character: Character) -> TrialReplayStep {
        let step = trialReplayStep(for: character, language: replayLanguage, page: replayPage, shift: replayShift)
        if step.language != replayLanguage || step.page != replayPage || step.shift != replayShift {
            replayLanguage = step.language
            replayPage = step.page
            replayShift = step.shift
            container.keyboardView.rows = KeyboardLayout.rows(page: step.page, shift: step.shift,
                                                               language: step.language, composing: false)
            container.keyboardView.setShiftState(step.shift)
        }
        return step
    }
    @objc private func stopPlayback() {
        guard let playback else { return }
        playback.cancel()
        self.playback = nil
        container.keyboardView.cancelPlayback()
        container.replaying = false
        controller.refreshLayoutRows()
        if let draftSelection { textView.selectedRange = draftSelection }
        draftSelection = nil
        paper.restore()
        setReplayButton(playing: false)
        updateOptions()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopPlayback()
        dismissClearUndo()
        saveDraft()
        controller.keyboardWillDisappear()
    }

}
