import UIKit

final class CandidateBarView: UIView {
    let settings = UIButton(type: .system)
    let words = (0..<3).map { _ in UIButton(type: .custom) }
    var onWord: ((Int) -> Void)?
    private let undo = UIButton(type: .system)
    private let cursorLabel = UILabel()
    private let pinyinRow = PinyinScrollView()
    private let preeditLabel = UILabel()
    private let highlight = UIView()
    private var pinyinButtons: [PinyinButton] = []
    private var preedit = ""
    private var pinyin: [String] = []
    var onPinyinCandidate: ((Int) -> Void)?
    /// Candidates scroll across the casting's slot dividers; the housing hides them.
    var onComposing: ((Bool) -> Void)?
    var onUndo: (() -> Void)?
    var undoTitle: String? { didSet {
        undo.setTitle(undoTitle, for: .normal)
        undo.accessibilityLabel = undoTitle
        updateVisibility()
    } }
    func showCursorMode(_ active: Bool) {
        cursorLabel.isHidden = !active
        updateVisibility()
    }
    private func updateVisibility() {
        let cursor = !cursorLabel.isHidden, composing = !preedit.isEmpty
        for word in words { word.isHidden = cursor || composing }
        undo.isHidden = cursor || composing || undoTitle == nil
        pinyinRow.isHidden = cursor || !composing
        preeditLabel.isHidden = pinyinRow.isHidden
        onComposing?(!pinyinRow.isHidden)
    }
    func setPinyin(preedit: String, candidates: [String]) {
        guard preedit != self.preedit || candidates != pinyin else { return }
        self.preedit = preedit
        pinyin = preedit.isEmpty ? [] : candidates
        preeditLabel.text = preedit
        while pinyinButtons.count < pinyin.count {
            let button = PinyinButton(type: .custom)
            button.tag = pinyinButtons.count
            button.accessibilityIdentifier = "pinyin.candidate.\(button.tag)"
            button.setTitleColor(words[0].titleColor(for: .normal), for: .normal)
            button.addTarget(self, action: #selector(choosePinyin(_:)), for: .touchUpInside)
            pinyinRow.addSubview(button)
            pinyinButtons.append(button)
        }
        for (i, button) in pinyinButtons.enumerated() {
            button.isHidden = i >= pinyin.count
            button.setTitle(button.isHidden ? nil : pinyin[i], for: .normal)
        }
        updateVisibility()
        layoutPinyin()
        pinyinRow.contentOffset = .zero
    }
    private func layoutPinyin() {
        let unit = bounds.width / 390, line = bounds.height / 38
        // A phone's landscape bar is too short for two lines; the preedit leads the row.
        let stacked = bounds.height >= 30
        preeditLabel.font = .systemFont(ofSize: stacked ? min(13, 10 * line) : 10)
        var rowStart = 54 * unit
        if stacked {
            preeditLabel.frame = CGRect(x: 62 * unit, y: 5 * line, width: 308 * unit, height: 11 * line)
        } else {
            let width = min(120 * unit, ceil(preeditLabel.intrinsicContentSize.width))
            preeditLabel.frame = CGRect(x: 58 * unit, y: 0, width: width, height: bounds.height)
            rowStart = preeditLabel.frame.maxX + 8
        }
        pinyinRow.frame = CGRect(x: rowStart, y: 0, width: max(0, 374 * unit - rowStart), height: bounds.height)
        let size = stacked ? min(21, 16.5 * line) : 12
        var x: CGFloat = 0
        for (i, (button, word)) in zip(pinyinButtons, pinyin).enumerated() {
            let font = UIFont.systemFont(ofSize: size, weight: i == 0 ? .semibold : .regular)
            button.titleLabel?.font = font
            button.textArea = stacked ? (14.5 * line, 18 * line) : (0, bounds.height)
            let width = max(40, ceil((word as NSString).size(withAttributes: [.font: font]).width) + 16)
            button.frame = CGRect(x: x, y: 0, width: width, height: bounds.height)
            x += width
        }
        pinyinRow.contentSize = CGSize(width: x, height: bounds.height)
        highlight.isHidden = pinyin.isEmpty
        highlight.layer.cornerRadius = 4 * line
        if !pinyin.isEmpty {
            highlight.frame = CGRect(x: 2, y: (stacked ? 15.5 : 6) * line, width: pinyinButtons[0].frame.width - 4,
                                     height: (stacked ? 16.5 : 26) * line)
        }
    }
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear

        let ink = UIColor(skinHex: "192932") ?? .label
        // The four recessed menu studs are part of the casting.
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
            button.setTitleColor(ink, for: .normal)
            button.setTitleColor(ink.withAlphaComponent(0.65), for: .disabled)
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.75
            button.titleLabel?.lineBreakMode = .byTruncatingTail
            button.addTarget(self, action: #selector(choose(_:)), for: .touchUpInside)
            addSubview(button)
        }
        addSubview(undo)
        addSubview(cursorLabel)

        pinyinRow.showsHorizontalScrollIndicator = false
        pinyinRow.showsVerticalScrollIndicator = false
        highlight.backgroundColor = ink.withAlphaComponent(0.11)
        highlight.isUserInteractionEnabled = false
        pinyinRow.addSubview(highlight)
        preeditLabel.textColor = ink.withAlphaComponent(0.75)
        preeditLabel.lineBreakMode = .byTruncatingHead
        preeditLabel.accessibilityIdentifier = "pinyin.preedit"
        addSubview(pinyinRow)
        addSubview(preeditLabel)
        updateVisibility()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let unit = bounds.width / 390
        settings.frame = CGRect(x: 0, y: 0, width: 51 * unit, height: bounds.height)
        let font = UIFont.systemFont(ofSize: min(19, max(11, bounds.height * 0.392)), weight: .regular)
        for (i, button) in words.enumerated() {
            let x = 51 + 103 * CGFloat(i)
            button.frame = CGRect(x: x * unit, y: 0, width: 103 * unit, height: bounds.height)
            button.titleLabel?.font = font
        }
        undo.frame = words[0].frame
        undo.titleLabel?.font = font
        cursorLabel.frame = words[0].frame.union(words[2].frame)
        layoutPinyin()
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
    }
    func updateUndo(_ title: String?) {
        undoTitle = title
        words[0].alpha = title == nil ? 1 : 0
        displayWords()
    }
    @objc private func choose(_ button: UIButton) { onWord?(button.tag) }
    @objc private func choosePinyin(_ button: UIButton) { onPinyinCandidate?(button.tag) }
}

/// A drag that starts on a candidate still scrolls the row.
private final class PinyinScrollView: UIScrollView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        // 键盘扩展里系统会给滚动内容加边缘模糊，整行候选都会糊掉。
        if #available(iOS 26.0, *) {
            for edge in [topEdgeEffect, bottomEdgeEffect, leftEdgeEffect, rightEdgeEffect] { edge.isHidden = true }
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func touchesShouldCancel(in view: UIView) -> Bool { true }
}

/// Takes touches over the full bar height but prints below the preedit.
private final class PinyinButton: UIButton {
    var textArea: (y: CGFloat, height: CGFloat) = (0, 0) { didSet { setNeedsLayout() } }
    override func titleRect(forContentRect content: CGRect) -> CGRect {
        CGRect(x: content.minX, y: textArea.y, width: content.width, height: textArea.height)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        titleLabel?.textAlignment = .center
    }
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
    private let dockMask = CAGradientLayer()
    var showsGlobe = true { didSet { updateSideKey() } }
    var showsLanguageKey = true { didSet { updateSideKey() } }
    var onPinyinCandidate: ((Int) -> Void)?
    var onLanguage: ((InputLanguage) -> Void)?
    private var sideKey = SelectricSideKey.globe
    private func updateSideKey() {
        let next = SelectricSideKey(showsGlobe: showsGlobe, showsLanguageKey: showsLanguageKey)
        guard sideKey != next else { return }
        sideKey = next
        chassis.setHousing(showsSideKey: next != .hidden)
        keyboardView.setSideKey(next)
        setNeedsLayout()
    }
    func setLanguage(_ language: InputLanguage) { keyboardView.setLanguage(language) }
    func setPinyin(preedit: String, candidates: [String]) { candidateBar.setPinyin(preedit: preedit, candidates: candidates) }
    var systemDock = false { didSet { setNeedsLayout() } }
    private(set) var panel: MachineSettingsView?
    private var preferences: KeyboardSettings?

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = SelectricChassisView.enamel
        layer.maskedCorners = SelectricChassisView.topCorners
        clipsToBounds = true
        chassis.isUserInteractionEnabled = false
        addSubview(chassis)
        addSubview(keyboardView)
        addSubview(candidateBar)
        candidateBar.settings.addTarget(self, action: #selector(toggleSettings), for: .touchUpInside)
        candidateBar.onWord = { [weak self] in self?.onCandidateSelected?($0) }
        candidateBar.onComposing = { [weak self] in self?.chassis.coversDividers = $0 }
        candidateBar.onPinyinCandidate = { [weak self] in self?.onPinyinCandidate?($0) }
    }
    required init?(coder: NSCoder) { fatalError() }
    public override func layoutSubviews() {
        super.layoutSubviews()
        let metrics = SelectricLayout(size: bounds.size, clearance: bottomClearance)
        chassis.frame = metrics.casting
        let radius = min(13, metrics.bar.height * 0.4)
        layer.cornerRadius = radius
        if systemDock {
            // Blend just the unoccupied lip into the host's actual material.
            // Mask the enamel backing too so neither light nor dark hosts
            // show square corners behind the casting.
            layer.cornerCurve = .continuous
            layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner,
                                   .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            dockMask.frame = bounds
            let solid = UIColor.black.cgColor
            dockMask.colors = [UIColor.black.withAlphaComponent(0.48).cgColor, solid, solid,
                               UIColor.black.withAlphaComponent(0.22).cgColor]
            dockMask.locations = [0, 0.008, 0.984, 1]
            layer.mask = dockMask
            CATransaction.commit()
        } else {
            layer.mask = nil
            layer.maskedCorners = SelectricChassisView.topCorners
            layer.cornerCurve = .circular
        }
        chassis.finishEdges(at: metrics.bed.maxY, extendsBelowKeys: bottomClearance > 0)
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
    func setShiftState(_ state: ShiftState) {
        keyboardView.setShiftState(state)
    }
    func setCandidateItems(_ items: [CandidateItem], currentWord: String?) { candidateBar.setItems(items, currentWord: currentWord) }
    func setSettingsPanel(visible: Bool, isShared: Bool = false, fullAccess: Bool? = nil) {
        if visible {
            let controls: MachineSettingsView
            if let panel { controls = panel }
            else {
                controls = MachineSettingsView(inApp: false)
                controls.back.addTarget(self, action: #selector(toggleSettings), for: .touchUpInside)
                controls.calibration.addAction(UIAction { [weak self] _ in self?.onCalibrate?() }, for: .touchUpInside)
                controls.onLanguage = { [weak self] in self?.onLanguage?($0) }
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
