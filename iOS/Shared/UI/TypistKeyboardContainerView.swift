import UIKit

final class CandidateBarView: UIView {
    let settings = UIButton(type: .system)
    let words = (0..<3).map { _ in UIButton(type: .custom) }
    var onWord: ((Int) -> Void)?
    private let undo = UIButton(type: .system)
    private let cursorLabel = UILabel()
    private let deletionLabel = UILabel()
    let pinyinRow = CandidateList(grid: false)
    let expand = PinyinButton(type: .system)
    let retry = PinyinButton(type: .system)
    private let preeditLabel = UILabel()
    private(set) var preedit = ""
    private(set) var pinyin: [String] = []
    var onPinyinCandidate: ((Int) -> Void)?
    var onExpand: (() -> Void)?
    var onRetry: (() -> Void)?
    var isExpanded = false { didSet { updateExpand() } }
    private func updateExpand() {
        expand.setImage(UIImage(systemName: isExpanded ? "chevron.up" : "chevron.down"), for: .normal)
        expand.accessibilityLabel = isExpanded ? String(localized: "收起候选") : String(localized: "展开候选")
    }
    var isUnavailable = false { didSet {
        if oldValue != isUnavailable { updateVisibility() }
    } }
    /// 打中文时候选的点击高度：至少 40 pt，横屏的矮栏至少 32 pt，超出部分伸进键区上方的字球槽。
    var touchHeight: CGFloat { max(bounds.height, bounds.height >= 30 ? 40 : 32) }
    /// Candidates scroll across the casting's slot dividers; the housing hides them.
    var onComposing: ((Bool) -> Void)?
    var onUndo: (() -> Void)?
    var undoTitle: String? { didSet {
        undo.setTitle(undoTitle, for: .normal)
        undo.accessibilityLabel = undoTitle
        updateVisibility()
    } }
    /// R32.1 系统的粘贴按钮：点它不弹系统询问，键盘在点之前读不到内容。
    private(set) var pasteControl: UIPasteControl?
    var onPasteProviders: (([NSItemProvider]) -> Void)?
    func showPaste(_ visible: Bool) {
        if visible, pasteControl == nil {
            let configuration = UIPasteControl.Configuration()
            configuration.displayMode = .iconAndLabel
            configuration.cornerStyle = .capsule
            configuration.baseBackgroundColor = KeyboardColor.paper
            configuration.baseForegroundColor = KeyboardColor.ink
            let control = UIPasteControl(configuration: configuration)
            pasteConfiguration = UIPasteConfiguration(forAccepting: NSString.self)
            control.target = self
            control.accessibilityIdentifier = "clipboard.paste"
            addSubview(control)
            pasteControl = control
            setNeedsLayout()
        }
        guard pasteOffered != visible else { return }
        pasteOffered = visible
        updateVisibility()
    }
    private var pasteOffered = false
    override func canPaste(_ itemProviders: [NSItemProvider]) -> Bool {
        itemProviders.contains { $0.canLoadObject(ofClass: NSString.self) }
    }
    override func paste(itemProviders: [NSItemProvider]) { onPasteProviders?(itemProviders) }

    func showCursorMode(_ active: Bool) {
        cursorLabel.isHidden = !active
        updateVisibility()
    }
    /// R29 将要删掉的文字：划掉显示，末尾总看得见。
    func showDeletion(_ text: String?) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingHead
        style.alignment = .center
        deletionLabel.attributedText = text.map {
            NSAttributedString(string: $0.replacingOccurrences(of: "\n", with: "⏎"), attributes: [
                .strikethroughStyle: NSUnderlineStyle.single.rawValue, .paragraphStyle: style,
                .foregroundColor: KeyboardColor.ink, .font: UIFont.preferredFont(forTextStyle: .body)])
        }
        deletionLabel.isHidden = text == nil
        updateVisibility()
    }
    private func updateVisibility() {
        let deleting = !deletionLabel.isHidden
        let cursor = !cursorLabel.isHidden || deleting, composing = !preedit.isEmpty
        let taken = cursor || composing || isUnavailable
        let pasting = pasteOffered && !taken && undoTitle == nil
        for word in words { word.isHidden = taken || pasting }
        pasteControl?.isHidden = !pasting
        undo.isHidden = taken || undoTitle == nil
        pinyinRow.isHidden = cursor || !composing
        preeditLabel.isHidden = pinyinRow.isHidden
        expand.isHidden = pinyinRow.isHidden || pinyin.isEmpty
        retry.isHidden = cursor || composing || !isUnavailable
        onComposing?(!pinyinRow.isHidden || !retry.isHidden || deleting)
    }
    func setPinyin(preedit: String, candidates: [String]) {
        guard preedit != self.preedit || candidates != pinyin else { return }
        // 加载更多只在末尾追加：保持滚动位置。
        let restart = preedit != self.preedit || !candidates.starts(with: pinyin)
        self.preedit = preedit
        pinyin = preedit.isEmpty ? [] : candidates
        preeditLabel.text = preedit
        updateVisibility()
        layoutPinyin()
        pinyinRow.show(pinyin, restart: restart)
    }
    private func layoutPaste() {
        guard let pasteControl else { return }
        let size = pasteControl.intrinsicContentSize
        let height = min(max(bounds.height - 4, 28), size.height)
        pasteControl.frame = CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - height) / 2,
                                    width: size.width, height: height)
    }
    private func layoutPinyin() {
        let unit = bounds.width / 390, line = bounds.height / 38
        // A phone's landscape bar is too short for two lines; the preedit leads the row.
        let stacked = bounds.height >= 30
        preeditLabel.font = .systemFont(ofSize: stacked ? min(13, 10 * line) : 10)
        var rowStart = 54 * unit
        if stacked {
            preeditLabel.frame = CGRect(x: 62 * unit, y: 5 * line, width: 274 * unit, height: 11 * line)
        } else {
            let width = min(120 * unit, ceil(preeditLabel.intrinsicContentSize.width))
            preeditLabel.frame = CGRect(x: 58 * unit, y: 0, width: width, height: bounds.height)
            rowStart = preeditLabel.frame.maxX + 8
        }
        pinyinRow.frame = CGRect(x: rowStart, y: 0, width: max(0, 338 * unit - rowStart), height: touchHeight)
        expand.frame = CGRect(x: 338 * unit, y: 0, width: 38 * unit, height: touchHeight)
        retry.frame = CGRect(x: 54 * unit, y: 0, width: 320 * unit, height: touchHeight)
        retry.titleLabel?.font = .systemFont(ofSize: min(17, max(12, bounds.height * 0.42)))
        // 点击区比纸条高，图标和文字仍印在纸条中间。
        expand.textArea = (0, bounds.height)
        retry.textArea = (0, bounds.height)
        pinyinRow.style = CandidateList.Style(
            size: stacked ? min(21, 16.5 * line) : 12,
            textY: stacked ? 14.5 * line : 0, textHeight: stacked ? 18 * line : bounds.height,
            highlightY: (stacked ? 15.5 : 6) * line, highlightHeight: (stacked ? 16.5 : 26) * line,
            corner: 4 * line, minWidth: 40, padding: 16)
    }
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let height = pinyinRow.isHidden && retry.isHidden ? bounds.height : touchHeight
        return CGRect(x: 0, y: 0, width: bounds.width, height: height).contains(point)
    }
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear

        let ink = KeyboardColor.ink
        // The four recessed menu studs are part of the casting.
        settings.accessibilityLabel = String(localized: "键盘设置")
        addSubview(settings)

        undo.setTitleColor(ink, for: .normal)
        undo.titleLabel?.adjustsFontSizeToFitWidth = true
        undo.isHidden = true
        undo.addAction(UIAction { [weak self] _ in self?.onUndo?() }, for: .touchUpInside)

        cursorLabel.text = String(localized: "左右滑动移动光标")
        cursorLabel.textAlignment = .center
        cursorLabel.textColor = ink
        cursorLabel.font = .preferredFont(forTextStyle: .footnote)
        cursorLabel.isHidden = true

        for button in words {
            button.setTitleColor(ink, for: .normal)
            button.setTitleColor(KeyboardColor.disabledInk, for: .disabled)
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.75
            button.titleLabel?.lineBreakMode = .byTruncatingTail
            button.addTarget(self, action: #selector(choose(_:)), for: .touchUpInside)
            addSubview(button)
        }
        addSubview(undo)
        addSubview(cursorLabel)
        deletionLabel.isHidden = true
        deletionLabel.accessibilityIdentifier = "delete.selection"
        addSubview(deletionLabel)

        pinyinRow.onSelect = { [weak self] in self?.onPinyinCandidate?($0) }
        expand.tintColor = ink
        expand.accessibilityIdentifier = "pinyin.expand"
        expand.addAction(UIAction { [weak self] _ in self?.onExpand?() }, for: .touchUpInside)
        updateExpand()
        retry.setTitle(String(localized: "中文暂不可用，点此重试"), for: .normal)
        retry.setTitleColor(ink, for: .normal)
        retry.titleLabel?.adjustsFontSizeToFitWidth = true
        retry.accessibilityIdentifier = "pinyin.retry"
        retry.addAction(UIAction { [weak self] _ in self?.onRetry?() }, for: .touchUpInside)
        addSubview(retry)
        preeditLabel.textColor = KeyboardColor.preeditInk
        preeditLabel.lineBreakMode = .byTruncatingHead
        preeditLabel.accessibilityIdentifier = "pinyin.preedit"
        addSubview(pinyinRow)
        addSubview(preeditLabel)
        addSubview(expand)
        updateVisibility()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let unit = bounds.width / 390
        settings.frame = CGRect(x: 0, y: 0, width: 51 * unit, height: bounds.height)
        let font = wordFont(strong: false)
        for (i, button) in words.enumerated() {
            let x = 51 + 103 * CGFloat(i)
            button.frame = CGRect(x: x * unit, y: 0, width: 103 * unit, height: bounds.height)
            button.titleLabel?.font = wordFont(strong: button.tag == strong)
        }
        undo.frame = words[0].frame
        undo.titleLabel?.font = font
        cursorLabel.frame = words[0].frame.union(words[2].frame)
        deletionLabel.frame = cursorLabel.frame.insetBy(dx: 4, dy: 0)
        layoutPaste()
        layoutPinyin()
    }
    private func wordFont(strong: Bool) -> UIFont {
        .systemFont(ofSize: min(19, max(11, bounds.height * 0.392)), weight: strong ? .semibold : .regular)
    }
    private var items: [CandidateItem] = []
    private var currentWord: String?
    /// R30.5 按空格会用的候选，半粗体。
    private var strong: Int?
    func setItems(_ items: [CandidateItem], currentWord: String?, strong: Int? = nil) {
        self.strong = strong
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
            button.titleLabel?.font = wordFont(strong: index == strong)
            button.isEnabled = index < 0 || item != nil
        }
    }
    func updateUndo(_ title: String?) {
        undoTitle = title
        words[0].alpha = title == nil ? 1 : 0
        displayWords()
    }
    @objc private func choose(_ button: UIButton) { onWord?(button.tag) }
}

/// 拼音候选：栏里横排，展开后竖排。单元格复用，上千个候选也只有看得见的那些视图。
final class CandidateList: UICollectionView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    struct Style: Equatable {
        var size: CGFloat = 16
        var textY: CGFloat = 0, textHeight: CGFloat = 0
        var highlightY: CGFloat = 0, highlightHeight: CGFloat = 0
        var corner: CGFloat = 4
        var minWidth: CGFloat = 40
        var padding: CGFloat = 16
    }

    var onSelect: ((Int) -> Void)?
    /// 快滚到末尾了。
    var onNearEnd: (() -> Void)?
    var style = Style() { didSet {
        guard style != oldValue else { return }
        widths.removeAll()
        reloadData()
    } }
    private(set) var words: [String] = []
    private var widths: [Int: CGFloat] = [:]
    private var asking = false
    private let grid: Bool

    init(grid: Bool) {
        self.grid = grid
        let flow = UICollectionViewFlowLayout()
        flow.scrollDirection = grid ? .vertical : .horizontal
        flow.minimumLineSpacing = 0
        flow.minimumInteritemSpacing = 0
        super.init(frame: .zero, collectionViewLayout: flow)
        backgroundColor = .clear
        dataSource = self
        delegate = self
        register(CandidateCell.self, forCellWithReuseIdentifier: "candidate")
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = grid
        contentInsetAdjustmentBehavior = .never
        // 键盘扩展里系统会给滚动内容加边缘模糊，整行候选都会糊掉。
        if #available(iOS 26.0, *) {
            for edge in [topEdgeEffect, bottomEdgeEffect, leftEdgeEffect, rightEdgeEffect] { edge.isHidden = true }
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func touchesShouldCancel(in view: UIView) -> Bool { true }

    /// `restart`：换了一组候选，回到开头；否则是在末尾追加。
    func show(_ new: [String], restart: Bool) {
        words = new
        if restart { widths.removeAll() }
        reloadData()
        if restart { contentOffset = .zero }
    }

    func collectionView(_ view: UICollectionView, numberOfItemsInSection section: Int) -> Int { words.count }

    func collectionView(_ view: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = view.dequeueReusableCell(withReuseIdentifier: "candidate", for: indexPath) as! CandidateCell
        let index = indexPath.item
        cell.button.tag = index
        cell.button.accessibilityIdentifier = (grid ? "pinyin.grid." : "pinyin.candidate.") + String(index)
        cell.button.setTitle(words[index], for: .normal)
        cell.button.titleLabel?.font = font(index)
        cell.button.textArea = (style.textY, style.textHeight)
        cell.highlightArea = (style.highlightY, style.highlightHeight)
        cell.highlight.isHidden = index != 0
        cell.highlight.layer.cornerRadius = style.corner
        cell.onTap = { [weak self] in self?.onSelect?($0) }
        cell.setNeedsLayout()
        return cell
    }

    private func font(_ index: Int) -> UIFont { .systemFont(ofSize: style.size, weight: index == 0 ? .semibold : .regular) }

    func collectionView(_ view: UICollectionView, layout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let index = indexPath.item
        let width = widths[index] ?? {
            let text = (words[index] as NSString).size(withAttributes: [.font: font(index)]).width
            return max(style.minWidth, ceil(text) + style.padding)
        }()
        widths[index] = width
        return CGSize(width: grid ? min(width, bounds.width) : width,
                      height: grid ? style.textHeight : bounds.height)
    }

    func collectionView(_ view: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard indexPath.item >= words.count - 12, !asking else { return }
        asking = true
        // 排版途中不能改数据，下一轮再要。
        DispatchQueue.main.async { [weak self] in
            self?.asking = false
            self?.onNearEnd?()
        }
    }
}

final class CandidateCell: UICollectionViewCell {
    fileprivate let button = PinyinButton(type: .custom)
    fileprivate let highlight = UIView()
    fileprivate var highlightArea: (y: CGFloat, height: CGFloat) = (0, 0)
    fileprivate var onTap: ((Int) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        highlight.backgroundColor = KeyboardColor.highlight
        highlight.isUserInteractionEnabled = false
        contentView.addSubview(highlight)
        button.setTitleColor(KeyboardColor.ink, for: .normal)
        button.titleLabel?.lineBreakMode = .byTruncatingTail
        button.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            onTap?(button.tag)
        }, for: .touchUpInside)
        contentView.addSubview(button)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        button.frame = contentView.bounds
        highlight.frame = CGRect(x: 2, y: highlightArea.y, width: contentView.bounds.width - 4, height: highlightArea.height)
    }
}

/// Takes touches over the full bar height but prints below the preedit.
final class PinyinButton: UIButton {
    var textArea: (y: CGFloat, height: CGFloat) = (0, 0) { didSet { setNeedsLayout() } }
    override func titleRect(forContentRect content: CGRect) -> CGRect {
        CGRect(x: content.minX, y: textArea.y, width: content.width, height: textArea.height)
    }
    override func imageRect(forContentRect content: CGRect) -> CGRect {
        var rect = super.imageRect(forContentRect: content)
        if textArea.height > 0 { rect.origin.y = textArea.y + (textArea.height - rect.height) / 2 }
        return rect
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        titleLabel?.textAlignment = .center
    }
}

public final class TypistKeyboardContainerView: UIView {
    public var onKey: ((String) -> Void)? { didSet { keyboardView.onKey = onKey } }
    public var onStrike: ((String) -> Void)? { didSet { keyboardView.onStrike = onStrike } }
    public var onDeleteRepeat: ((TimeInterval) -> Void)? { didSet { keyboardView.onDeleteRepeat = onDeleteRepeat } }
    public var onCandidateSelected: ((Int) -> Void)?
    public var onSettingsTap: (() -> Void)?
    public private(set) var isSettingsPanelVisible = false
    public let keyboardView = MechanicalKeyboardView()
    var onTheme: ((KeyboardTheme) -> Void)?
    var onAutoSpace: ((Bool) -> Void)?
    var onAutoCorrect: ((Bool) -> Void)?
    var onMode: ((Bool) -> Void)?
    var onSound: ((Bool) -> Void)?
    var onHaptics: ((Bool) -> Void)?
    var onKeyPreview: ((Bool) -> Void)?
    var onHoldForSymbols: ((Bool) -> Void)?
    var onCalibrate: (() -> Void)?
    var canCalibrate: (() -> Bool)?
    var bottomClearance: CGFloat = 0 { didSet { setNeedsLayout() } }
    let candidateBar = CandidateBarView()
    private let chassis = SelectricChassisView()
    private let dockMask = CAGradientLayer()
    var showsGlobe = true { didSet { updateSideKey() } }
    var showsLanguageKey = true { didSet { updateSideKey() } }
    var onPinyinCandidate: ((Int) -> Void)?
    var onLanguage: ((InputLanguage) -> Void)?
    var onLoadMore: (() -> Void)?
    var onRetryPinyin: (() -> Void)?
    var onLearnsWords: ((Bool) -> Void)?
    var onFuzzy: ((Set<FuzzyPinyin>) -> Void)?
    var onClearWords: (() -> Bool)?
    /// 展开的候选网格，盖在键区上。
    let grid = CandidateList(grid: true)
    private(set) var isExpanded = false
    /// 网格的纸底，一直接到候选栏，不露出中间的字球槽。
    private let gridPaper = UIView()
    var onPasteProviders: (([NSItemProvider]) -> Void)?
    var onClipboardHistory: ((Bool) -> Void)?
    var onOpenClipboard: (() -> Void)?
    let clipboard = ClipboardListView()
    func setClipboard(visible: Bool) {
        if visible {
            dismissSettingsPanel()
            setExpanded(false)
            keyboardView.cancelTouches()
            keyboardView.cancelPlayback()
            keyboardView.hideKeyPreviews()
        }
        clipboard.isHidden = !visible
        keyboardView.isHidden = visible || isExpanded || isSettingsPanelVisible
        if !visible { clipboard.cancelClear() }
        setNeedsLayout()
        layoutIfNeeded()
        UIAccessibility.post(notification: .layoutChanged, argument: visible ? clipboard.close : candidateBar.settings)
    }
    private var sideKey = SelectricSideKey.globe
    private func updateSideKey() {
        let next = SelectricSideKey(showsGlobe: showsGlobe, showsLanguageKey: showsLanguageKey)
        guard sideKey != next else { return }
        sideKey = next
        chassis.setHousing(next)
        keyboardView.setSideKey(next)
        setNeedsLayout()
    }
    func setLanguage(_ language: InputLanguage) { keyboardView.setLanguage(language) }
    func setReturnLegend(_ label: String) { keyboardView.setReturnLegend(label) }
    func setPinyin(preedit: String, candidates: [String]) {
        let old = (preedit: candidateBar.preedit, words: candidateBar.pinyin)
        candidateBar.setPinyin(preedit: preedit, candidates: candidates)
        guard isExpanded else { return }
        // 组合结束或清空就收起；部分选词后留着，显示剩余拼音的候选。
        if candidateBar.pinyin.isEmpty { setExpanded(false) }
        else if preedit != old.preedit || candidates != old.words {
            grid.show(candidates, restart: preedit != old.preedit || !candidates.starts(with: old.words))
        }
    }
    func setPinyinUnavailable(_ unavailable: Bool) { candidateBar.isUnavailable = unavailable }
    func setExpanded(_ expanded: Bool) {
        let expanded = expanded && !candidateBar.pinyin.isEmpty && !isSettingsPanelVisible && !replaying
        guard expanded != isExpanded else { return }
        isExpanded = expanded
        if expanded {
            keyboardView.cancelTouches()
            keyboardView.cancelPlayback()
        }
        candidateBar.isExpanded = expanded
        keyboardView.isHidden = expanded || isSettingsPanelVisible
        grid.isHidden = !expanded
        gridPaper.isHidden = !expanded
        if expanded {
            setNeedsLayout()
            layoutIfNeeded()
        }
        grid.show(expanded ? candidateBar.pinyin : [], restart: true)
        UIAccessibility.post(notification: .layoutChanged, argument: candidateBar.expand)
    }
    var systemDock = false { didSet { setNeedsLayout() } }
    private(set) var panel: MachineSettingsView?
    private var preferences: KeyboardSettings?

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = KeyboardColor.enamel
        layer.maskedCorners = SelectricChassisView.topCorners
        clipsToBounds = true
        chassis.isUserInteractionEnabled = false
        addSubview(chassis)
        addSubview(keyboardView)
        // 与候选栏的纸条同色同墨。
        gridPaper.backgroundColor = KeyboardColor.paper
        gridPaper.layer.cornerRadius = 8
        gridPaper.isHidden = true
        addSubview(gridPaper)
        grid.layer.cornerRadius = 8
        grid.isHidden = true
        grid.accessibilityIdentifier = "pinyin.grid"
        grid.onSelect = { [weak self] in self?.onPinyinCandidate?($0) }
        grid.onNearEnd = { [weak self] in self?.onLoadMore?() }
        addSubview(grid)
        clipboard.isHidden = true
        clipboard.close.addAction(UIAction { [weak self] _ in self?.setClipboard(visible: false) }, for: .touchUpInside)
        addSubview(clipboard)
        addSubview(candidateBar)
        candidateBar.onPasteProviders = { [weak self] in self?.onPasteProviders?($0) }
        candidateBar.pinyinRow.onNearEnd = { [weak self] in self?.onLoadMore?() }
        candidateBar.onExpand = { [weak self] in
            guard let self else { return }
            setExpanded(!isExpanded)
        }
        candidateBar.onRetry = { [weak self] in self?.onRetryPinyin?() }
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
        chassis.setGeometry(metrics, keybed: SelectricLayout.Keybed(size: metrics.bed.size, sideKey: sideKey))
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
        let top = metrics.bar.minY + candidateBar.touchHeight
        grid.frame = CGRect(x: 8, y: top, width: max(0, bounds.width - 16), height: max(0, metrics.bed.maxY - top - 4))
        gridPaper.frame = CGRect(x: 8, y: metrics.bar.maxY + 1, width: grid.frame.width,
                                 height: max(0, grid.frame.maxY - metrics.bar.maxY - 1))
        let compact = metrics.bar.height < 30
        let cell: CGFloat = compact ? 34 : 44
        grid.style = CandidateList.Style(size: compact ? 17 : 20, textY: 0, textHeight: cell,
                                         highlightY: 4, highlightHeight: cell - 8, corner: 6, minWidth: 48, padding: 22)
        clipboard.frame = gridPaper.frame
        panel?.frame = bounds
        panel?.bottomClearance = bottomClearance
    }
    func applyAppearance(_ settings: KeyboardSettings) {
        overrideUserInterfaceStyle = settings.theme.style
        keyboardView.overrideUserInterfaceStyle = settings.theme.style
        panel?.overrideUserInterfaceStyle = settings.theme.style
        preferences = settings
        keyboardView.holdForSymbols = settings.holdForSymbols
        if isSettingsPanelVisible { panel?.display(settings) }
        setNeedsLayout()
    }
    var replaying = false {
        didSet {
            candidateBar.isHidden = replaying || isSettingsPanelVisible
            keyboardView.isUserInteractionEnabled = !replaying
            if replaying { setExpanded(false) }
            accessibilityElementsHidden = replaying
        }
    }
    func showCandidateUndo(_ title: String?, perform: @escaping () -> Void) {
        candidateBar.updateUndo(title)
        candidateBar.onUndo = perform
    }
    func showCursorMode(_ active: Bool) { candidateBar.showCursorMode(active) }
    func showDeletion(_ text: String?) { candidateBar.showDeletion(text) }
    func setRows(_ rows: [KeyRow]) { keyboardView.rows = rows }
    func setShiftState(_ state: ShiftState) {
        keyboardView.setShiftState(state)
    }
    func setCandidateItems(_ items: [CandidateItem], currentWord: String?, strong: Int? = nil) {
        candidateBar.setItems(items, currentWord: currentWord, strong: strong)
    }
    func setSettingsPanel(visible: Bool, isShared: Bool = false, fullAccess: Bool? = nil) {
        if visible {
            setExpanded(false)
            let controls: MachineSettingsView
            if let panel { controls = panel }
            else {
                controls = MachineSettingsView(inApp: false)
                controls.back.addTarget(self, action: #selector(toggleSettings), for: .touchUpInside)
                controls.calibration.addAction(UIAction { [weak self] _ in self?.onCalibrate?() }, for: .touchUpInside)
                controls.onLanguage = { [weak self] in self?.onLanguage?($0) }
                controls.onTheme = { [weak self] in self?.onTheme?($0) }
                controls.onAutoSpace = { [weak self] in self?.onAutoSpace?($0) }
                controls.onAutoCorrect = { [weak self] in self?.onAutoCorrect?($0) }
                controls.onMode = { [weak self] in self?.onMode?($0) }
                controls.onSound = { [weak self] in self?.onSound?($0) }
                controls.onHaptics = { [weak self] in self?.onHaptics?($0) }
                controls.onKeyPreview = { [weak self] in self?.onKeyPreview?($0) }
                controls.onHoldForSymbols = { [weak self] in self?.onHoldForSymbols?($0) }
                controls.onLearnsWords = { [weak self] in self?.onLearnsWords?($0) }
                controls.onFuzzy = { [weak self] in self?.onFuzzy?($0) }
                controls.onClearWords = { [weak self] in self?.onClearWords?() == true }
                controls.onClipboardHistory = { [weak self] in self?.onClipboardHistory?($0) }
                controls.onOpenClipboard = { [weak self] in self?.onOpenClipboard?() }
                addSubview(controls)
                panel = controls
            }
            controls.overrideUserInterfaceStyle = preferences?.theme.style ?? .unspecified
            controls.frame = bounds
            controls.bottomClearance = bottomClearance
            controls.showsCalibration = canCalibrate?() == true
            controls.setSoundNote(fullAccess == false
                ? String(localized: "想听击键声，需要在系统设置里为本键盘开启「完全访问」。它用于播放声音、同步设置和显示粘贴按钮，不联网。手机静音时没有声音。") : nil)
            if let preferences { controls.display(preferences) }
            if !isSettingsPanelVisible { controls.resetScroll() }
            keyboardView.cancelPlayback()
            setClipboard(visible: false)
            controls.showsClipboard = onOpenClipboard != nil
        }
        let changed = isSettingsPanelVisible != visible
        isSettingsPanelVisible = visible
        if visible { keyboardView.hideKeyPreviews() }
        keyboardView.isHidden = visible
        candidateBar.isHidden = visible || replaying
        panel?.isHidden = !visible
        if !visible { panel?.cancelClear() }
        if changed { UIAccessibility.post(notification: .screenChanged, argument: visible ? panel?.back : candidateBar.settings) }
    }
    @objc func dismissSettingsPanel() { setSettingsPanel(visible: false) }
    @objc private func toggleSettings() { onSettingsTap?() }
}
