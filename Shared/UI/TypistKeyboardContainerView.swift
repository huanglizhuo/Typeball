import UIKit

final class CandidateBarView: UIView {
    let settings = UIButton(type: .system)
    let words = (0..<3).map { _ in UIButton(type: .custom) }
    var onWord: ((Int) -> Void)?
    private let undo = UIButton(type: .system)
    private let cursorLabel = UILabel()
    var onUndo: (() -> Void)?
    var undoTitle: String? { didSet {
        undo.setTitle(undoTitle, for: .normal)
        undo.accessibilityLabel = undoTitle
        undo.isHidden = undoTitle == nil || !cursorLabel.isHidden
    } }
    func showCursorMode(_ active: Bool) {
        cursorLabel.isHidden = !active
        for word in words { word.isHidden = active }
        undo.isHidden = active || undoTitle == nil
        updateWordStyles()
    }
    private let badge = UIImageView()
    private let railInsetFraction: CGFloat

    override init(frame: CGRect) {
        let skin = TypewriterSkin.selectric
        railInsetFraction = (skin.railInset ?? 0) / skin.referenceWidth
        super.init(frame: frame)
        backgroundColor = .clear

        badge.image = skin.artwork("badge", extension: "jpg").flatMap { UIImage(contentsOfFile: $0.path) }
        badge.contentMode = .scaleAspectFit
        badge.isAccessibilityElement = false
        badge.accessibilityElementsHidden = true
        addSubview(badge)

        let ink = skin.barInk.flatMap(UIColor.init(skinHex:)) ?? .label
        var icon = UIButton.Configuration.plain()
        icon.image = UIImage(systemName: "square.grid.2x2")
        icon.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        icon.background = .clear()
        settings.configuration = icon
        settings.tintColor = ink.withAlphaComponent(0.84)
        settings.layer.shadowColor = UIColor.white.cgColor
        settings.layer.shadowOpacity = 0.45
        settings.layer.shadowRadius = 0.5
        settings.layer.shadowOffset = CGSize(width: 0, height: 0.7)
        settings.accessibilityLabel = "键盘设置"
        addSubview(settings)

        undo.setTitleColor(ink, for: .normal)
        undo.titleLabel?.adjustsFontSizeToFitWidth = true
        undo.isHidden = true
        undo.addAction(UIAction { [weak self] _ in self?.onUndo?() }, for: .touchUpInside)

        cursorLabel.text = "左右滑动移动光标"
        cursorLabel.textAlignment = .center
        cursorLabel.textColor = ink
        cursorLabel.font = .preferredFont(forTextStyle: .footnote)
        cursorLabel.isHidden = true

        for button in words {
            button.setTitleColor(UIColor(skinHex: "211e1a"), for: .normal)
            button.setTitleColor(ink.withAlphaComponent(0.65), for: .disabled)
            button.layer.cornerRadius = 7
            button.layer.cornerCurve = .continuous
            button.layer.borderWidth = 1.05
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.75
            button.titleLabel?.lineBreakMode = .byTruncatingTail
            button.addTarget(self, action: #selector(choose(_:)), for: .touchUpInside)
            addSubview(button)
        }
        addSubview(undo)
        addSubview(cursorLabel)
        updateWordStyles()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let header = bounds.height * 0.325
        badge.frame = CGRect(x: 0, y: 0, width: bounds.width, height: header).insetBy(dx: 0, dy: header * 0.09)
        let row = CGRect(x: 0, y: header, width: bounds.width, height: bounds.height - header)
        // The measured inset ends inside the recess, past its bevel. The
        // button and all three suggestions share these rails at every width.
        let inset = min(24, bounds.width * railInsetFraction)
        let innerWidth = bounds.width - 2 * inset
        let buttonWidth = min(44, innerWidth / 4)
        settings.frame = CGRect(x: inset, y: 0, width: buttonWidth, height: bounds.height)
        let padding = NSDirectionalEdgeInsets(top: header, leading: 0, bottom: 0, trailing: 0)
        if settings.configuration?.contentInsets != padding {
            settings.configuration?.contentInsets = padding
        }
        let pointSize = min(18, row.height * 0.5)
        let symbol = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
        if settings.configuration?.preferredSymbolConfigurationForImage != symbol {
            settings.configuration?.preferredSymbolConfigurationForImage = symbol
        }
        let leading = settings.frame.maxX
        let trailing = bounds.width - inset - buttonWidth
        let width = (trailing - leading) / 3
        undo.frame = CGRect(x: leading, y: header, width: width, height: row.height)
        cursorLabel.frame = CGRect(x: leading, y: header, width: 3 * width, height: row.height)
        var x = leading
        let font = UIFont.systemFont(ofSize: min(16, max(11, row.height * 0.41)))
        let desired = words.enumerated().map { index, button -> CGFloat in
            let title = (index == 0 ? undoTitle : nil) ?? button.currentTitle ?? ""
            return min(width * 1.8, max(min(width, 48), (title as NSString).size(withAttributes: [.font: font]).width + 22))
        }
        let total = desired.reduce(0, +)
        let factor = min(1, 3 * width / max(1, total))
        if bounds.width > 540 {
            x += max(0, (3 * width - total) / 2)
        }
        for (i, button) in words.enumerated() {
            let insetX: CGFloat = 3
            let insetY = row.height * 0.16
            let w = desired[i] * factor
            if i == 0 { undo.frame = CGRect(x: x, y: header, width: w, height: row.height) }
            button.titleLabel?.font = font
            button.frame = CGRect(x: x + insetX, y: header + insetY,
                                  width: max(0, w - 2 * insetX), height: max(0, row.height - 2 * insetY))
            x += w
        }
    }
    private var items: [CandidateItem] = []
    private var currentWord: String?
    func setItems(_ items: [CandidateItem], currentWord: String?) {
        self.items = items
        self.currentWord = currentWord
        displayWords()
    }
    private func displayWords() {
        setNeedsLayout()
        let reserved = undoTitle == nil ? 0 : 1
        for (i, button) in words.enumerated() {
            let index = i - reserved - (currentWord == nil ? 0 : 1)
            let item = items.indices.contains(index) ? items[index] : nil
            button.setTitle(index < 0 ? currentWord : item?.word, for: .normal)
            button.tag = index
            button.isEnabled = index < 0 || item != nil
        }
        updateWordStyles()
    }
    private func updateWordStyles() {
        for button in words {
            let hasWord = !(button.currentTitle ?? "").isEmpty && cursorLabel.isHidden && button.alpha > 0.5
            button.backgroundColor = hasWord ? UIColor(red: 0.96, green: 0.94, blue: 0.90, alpha: 0.19) : .clear
            button.layer.borderColor = hasWord ? UIColor(red: 0.46, green: 0.43, blue: 0.37, alpha: 0.48).cgColor : UIColor.clear.cgColor
        }
    }
    func updateUndo(_ title: String?) {
        undoTitle = title
        words[0].alpha = title == nil ? 1 : 0
        displayWords()
    }
    @objc private func choose(_ button: UIButton) { onWord?(button.tag) }
}

public final class TypistKeyboardContainerView: UIView {
    public var onKey: ((String) -> Void)? { didSet { keyboardView.onKey = onKey } }
    public var onStrike: ((String) -> Void)? { didSet { keyboardView.onStrike = onStrike } }
    public var onDeleteRepeat: (() -> Void)? { didSet { keyboardView.onDeleteRepeat = onDeleteRepeat } }
    public var onCandidateSelected: ((Int) -> Void)?
    public var onSettingsTap: (() -> Void)?
    public private(set) var isSettingsPanelVisible = false
    public let keyboardView = MechanicalKeyboardView()
    var onTheme: ((KeyboardTheme) -> Void)?
    var onAutoSpace: ((Bool) -> Void)?
    var onMode: ((Bool) -> Void)?
    var onSound: ((Bool) -> Void)?
    var onCalibrate: (() -> Void)?
    var canCalibrate: (() -> Bool)?
    var bottomClearance: CGFloat = 0 { didSet { setNeedsLayout() } }
    private let candidateBar = CandidateBarView()
    private let chassis = SelectricChassisView()
    private(set) var panel: MachineSettingsView?
    private var preferences: KeyboardSettings?

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        // The hosting keyboard already draws its rounded background. Let it show
        // through the prediction row, including its inset when switching IMEs.
        backgroundColor = .clear
        clipsToBounds = true
        chassis.isOpaque = false
        chassis.isUserInteractionEnabled = false
        addSubview(chassis)
        addSubview(keyboardView)
        addSubview(candidateBar)
        candidateBar.settings.addTarget(self, action: #selector(toggleSettings), for: .touchUpInside)
        candidateBar.onWord = { [weak self] in self?.onCandidateSelected?($0) }
    }
    required init?(coder: NSCoder) { fatalError() }
    public override func layoutSubviews() {
        super.layoutSubviews()
        let metrics = SelectricLayout(size: bounds.size, clearance: bottomClearance)
        chassis.frame = bounds
        chassis.layout = metrics
        candidateBar.frame = metrics.bar
        keyboardView.frame = metrics.bed
        keyboardView.layoutIfNeeded()
        panel?.frame = bounds
        panel?.bottomClearance = bottomClearance
    }
    func applyAppearance(_ settings: KeyboardSettings) {
        overrideUserInterfaceStyle = settings.theme.style
        keyboardView.overrideUserInterfaceStyle = settings.theme.style
        panel?.overrideUserInterfaceStyle = settings.theme.style
        preferences = settings
        if isSettingsPanelVisible { panel?.display(settings) }
        setNeedsLayout()
    }
    var replaying = false {
        didSet {
            candidateBar.isHidden = replaying || isSettingsPanelVisible
            keyboardView.isUserInteractionEnabled = !replaying
            accessibilityElementsHidden = replaying
        }
    }
    func showCandidateUndo(_ title: String?, perform: @escaping () -> Void) {
        candidateBar.updateUndo(title)
        candidateBar.onUndo = perform
    }
    func showCursorMode(_ active: Bool) { candidateBar.showCursorMode(active) }
    func setRows(_ rows: [KeyRow]) { keyboardView.rows = rows }
    func setShiftState(_ state: ShiftState) { candidateBar.settings.accessibilityValue = state == .locked ? "Caps Lock" : nil }
    func setCandidateItems(_ items: [CandidateItem], currentWord: String?) { candidateBar.setItems(items, currentWord: currentWord) }
    func setSettingsPanel(visible: Bool, isShared: Bool = false, fullAccess: Bool? = nil) {
        if visible {
            let controls: MachineSettingsView
            if let panel { controls = panel }
            else {
                controls = MachineSettingsView(inApp: false)
                controls.back.addTarget(self, action: #selector(toggleSettings), for: .touchUpInside)
                controls.calibration.addAction(UIAction { [weak self] _ in self?.onCalibrate?() }, for: .touchUpInside)
                controls.onTheme = { [weak self] in self?.onTheme?($0) }
                controls.onAutoSpace = { [weak self] in self?.onAutoSpace?($0) }
                controls.onMode = { [weak self] in self?.onMode?($0) }
                controls.onSound = { [weak self] in self?.onSound?($0) }
                addSubview(controls)
                panel = controls
            }
            controls.overrideUserInterfaceStyle = preferences?.theme.style ?? .unspecified
            controls.frame = bounds
            controls.bottomClearance = bottomClearance
            controls.showsCalibration = canCalibrate?() == true
            controls.setHint(fullAccess == false ? "播放击键音效需要在系统键盘设置中开启完全访问。" : nil)
            if let preferences { controls.display(preferences) }
            if !isSettingsPanelVisible { controls.resetScroll() }
            keyboardView.cancelPlayback()
        }
        let changed = isSettingsPanelVisible != visible
        isSettingsPanelVisible = visible
        keyboardView.isHidden = visible
        candidateBar.isHidden = visible || replaying
        panel?.isHidden = !visible
        if changed { UIAccessibility.post(notification: .screenChanged, argument: visible ? panel?.back : candidateBar.settings) }
    }
    @objc func dismissSettingsPanel() { setSettingsPanel(visible: false) }
    @objc private func toggleSettings() { onSettingsTap?() }
}
