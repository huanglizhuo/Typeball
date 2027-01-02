import UIKit

private final class CandidatePasteControl: UIPasteControl {
    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        // UIKit can learn the size after the control is attached.
        (superview as? CandidateBarView)?.notifyPasteSlotChanged()
        superview?.setNeedsLayout()
    }
}

final class CandidateBarView: UIView {
    let settings = UIButton(type: .system)
    private let settingsIcon = UIImageView()
    let words = (0..<3).map { _ in PinyinButton(type: .custom) }
    var onWord: ((Int) -> Void)?
    private let undo = UIButton(type: .system)
    private let undoChip = UIView()
    private let cursorLabel = UILabel()
    private let deletionLabel = UILabel()
    private let deletionCountLabel = UILabel()
    let pinyinRow = CandidateList(grid: false)
    let expand = PinyinButton(type: .system)
    let retry = PinyinButton(type: .system)
    private let preeditLabel = UILabel()
    /// R59 拼音与候选之间的竖线，以及英文相邻两词之间的分隔线。
    private let preeditSeparator = UIView()
    private let dividers = [UIView(), UIView()]
    private(set) var preedit = ""
    private(set) var pinyin: [String] = []
    var onPinyinCandidate: ((Int) -> Void)?
    var onExpand: (() -> Void)?
    var onRetry: (() -> Void)?
    var isExpanded = false { didSet { updateExpand() } }
    var landscapeCompact = false {
        didSet {
            guard oldValue != landscapeCompact else { return }
            setNeedsLayout()
        }
    }
    var stripHeight: CGFloat = 0 {
        didSet {
            guard oldValue != stripHeight else { return }
            setNeedsLayout()
        }
    }
    /// 候选内容对准 390 × 38 设计坐标里的纸条。
    var artworkPaper = SelectricLayout.artworkCandidatePaper {
        didSet {
            guard oldValue != artworkPaper else { return }
            setNeedsLayout()
        }
    }
    private func updateExpand() {
        expand.setImage(UIImage(systemName: isExpanded ? "chevron.up" : "chevron.down"), for: .normal)
        expand.accessibilityLabel = isExpanded ? String(localized: "收起候选") : String(localized: "展开候选")
    }
    var isUnavailable = false { didSet {
        if isUnavailable { hideSwitchHint() }
        if oldValue != isUnavailable { updateVisibility() }
    } }
    /// 打中文时候选的点击高度：至少 40 pt，横屏的矮栏至少 32 pt，超出部分伸进键区上方的字球槽。
    var touchHeight: CGFloat { max(bounds.height, bounds.height >= 30 ? 40 : 32) }
    /// 候选栏内容换了（打中文与否随之改变）。
    var onComposing: (() -> Void)?
    var onUndo: (() -> Void)?
    private(set) var undoTitle: String?
    /// R32.1 系统的粘贴按钮：点它不弹系统询问，键盘在点之前读不到内容。
    private(set) var pasteControl: UIPasteControl?
    var onPasteProviders: (([NSItemProvider]) -> Void)?
    /// 竖屏下右侧为粘贴按钮预留的宽度（按钮宽 + 6 pt 间隔）；隐藏或未测出尺寸时为 0。
    var onPasteSlotChanged: (() -> Void)?
    private var lastPasteSlotWidth: CGFloat = 0
    private var pasteStyleOverride: UIUserInterfaceStyle = .unspecified
    private var lastPasteStyle: UIUserInterfaceStyle = .unspecified

    var pasteSlotWidth: CGFloat {
        guard let pasteControl, !pasteControl.isHidden else { return 0 }
        let width = pasteControl.intrinsicContentSize.width
        return width > 0 ? width + 6 : 0
    }

    fileprivate func notifyPasteSlotChanged() {
        let width = pasteSlotWidth
        guard abs(width - lastPasteSlotWidth) > 0.01 else { return }
        lastPasteSlotWidth = width
        onPasteSlotChanged?()
    }

    private func effectivePasteStyle(_ style: UIUserInterfaceStyle) -> UIUserInterfaceStyle {
        style == .unspecified ? traitCollection.userInterfaceStyle : style
    }

    private func makePasteControl() -> CandidatePasteControl {
        let configuration = UIPasteControl.Configuration()
        configuration.displayMode = .iconAndLabel
        configuration.cornerStyle = .fixed
        configuration.cornerRadius = 6
        configuration.baseBackgroundColor = KeyboardColor.pasteKey
        configuration.baseForegroundColor = KeyboardColor.functionLegend
        let control = CandidatePasteControl(configuration: configuration)
        if #available(iOS 17.0, *) {
            control.traitOverrides.preferredContentSizeCategory = .extraSmall
        }
        control.overrideUserInterfaceStyle = pasteStyleOverride
        lastPasteStyle = effectivePasteStyle(pasteStyleOverride)
        pasteConfiguration = UIPasteConfiguration(forAccepting: NSString.self)
        control.target = self
        control.accessibilityIdentifier = "clipboard.paste"
        addSubview(control)
        return control
    }

    /// 外观切换时同步 UIPasteControl，必要时重建以避免 pasted 渲染出错误底色。
    func syncPasteAppearance(_ style: UIUserInterfaceStyle) {
        pasteStyleOverride = style
        guard let control = pasteControl else { return }
        let effective = effectivePasteStyle(style)
        let styleFlipped = lastPasteStyle != .unspecified && effective != .unspecified && lastPasteStyle != effective
        control.overrideUserInterfaceStyle = style
        lastPasteStyle = effective
        guard styleFlipped else { return }
        let wasHidden = control.isHidden
        control.removeFromSuperview()
        if pasteOffered {
            let rebuilt = makePasteControl()
            rebuilt.isHidden = wasHidden
            pasteControl = rebuilt
        } else {
            pasteControl = nil
        }
        setNeedsLayout()
        notifyPasteSlotChanged()
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previous) {
            syncPasteAppearance(pasteStyleOverride)
        }
    }

    func showPaste(_ visible: Bool) {
        if visible { hideSwitchHint() }
        if visible, pasteControl == nil {
            pasteControl = makePasteControl()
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

    /// R39 / 首次提示借光标提示的那一行。只在栏里没有别的内容时出现（返回 true）；之后任何内容都把它撤掉。
    func showHint(_ text: String) -> Bool {
        guard preedit.isEmpty, !isUnavailable, undoTitle == nil, !pasteOffered, items.isEmpty, currentWord == nil,
              cursorLabel.isHidden, deletionLabel.isHidden else { return false }
        hinting = true
        cursorLabel.text = text
        cursorLabel.isHidden = false
        updateVisibility()
        return true
    }
    func showSwitchHint() -> Bool { showHint(String(localized: "长按中/英键换输入法")) }
    func showBallHint() -> Bool { showHint(String(localized: "左右拖动字球，也能移动光标")) }
    func hideSwitchHint() {
        guard hinting else { return }
        hinting = false
        cursorLabel.text = String(localized: "左右滑动移动光标")
        cursorLabel.isHidden = true
        updateVisibility()
    }
    private var hinting = false
    var showsSwitchHint: Bool { hinting }

    /// R63.8 删除模式的提示与已删字数。
    func showEraseMode(deleted: Int) {
        showCursorMode(true)
        cursorLabel.text = deleted > 0 ? "⌫  \(deleted)" : String(localized: "左滑删除 · 右滑恢复")
    }

    /// R63.2 点候选栏任何地方都结束删除模式。
    var onTouch: (() -> Void)?
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        if hit != nil { onTouch?() }
        return hit
    }

    func showCursorMode(_ active: Bool) {
        hideSwitchHint()
        cursorLabel.text = String(localized: "左右滑动移动光标")
        cursorLabel.isHidden = !active
        updateVisibility()
    }
    func showCursorOffset(_ offset: Int) {
        guard !cursorLabel.isHidden else { return }
        if offset < 0 { cursorLabel.text = "←  \(-offset)" }
        else if offset > 0 { cursorLabel.text = "\(offset)  →" }
        else { cursorLabel.text = String(localized: "左右滑动移动光标") }
    }
    /// R29 将要删掉的文字：划掉显示，末尾总看得见；steps > 0 时左侧显示计数与取消提示。
    func showDeletion(_ text: String?, steps: Int = 0) {
        let countText = steps > 0 ? String(localized: "×\(steps)  → 取消") : ""
        let countChanged = (deletionCountLabel.text ?? "") != countText
        deletionCountLabel.text = countText
        deletionCountLabel.isHidden = countText.isEmpty || text == nil
        if text != nil { hideSwitchHint() }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingHead
        style.alignment = .center
        deletionLabel.attributedText = text.map {
            NSAttributedString(string: $0.replacingOccurrences(of: "\n", with: "⏎"), attributes: [
                .strikethroughStyle: NSUnderlineStyle.single.rawValue, .paragraphStyle: style,
                .foregroundColor: KeyboardColor.ink, .font: UIFont.preferredFont(forTextStyle: .body)])
        }
        deletionLabel.isHidden = text == nil
        if countChanged { setNeedsLayout() }
        updateVisibility()
    }
    private func updateVisibility() {
        let deleting = !deletionLabel.isHidden
        let cursor = !cursorLabel.isHidden || deleting, composing = !preedit.isEmpty
        let taken = cursor || composing || isUnavailable
        let pasting = pasteOffered && !taken && undoTitle == nil
        let hasUndo = !taken && undoTitle != nil
        words[0].isHidden = taken
        words[1].isHidden = taken
        // R51: 撤销与粘贴占第三格，前两个词不再移动。
        words[2].isHidden = taken || hasUndo || pasting
        pasteControl?.isHidden = !pasting
        undo.isHidden = !hasUndo
        undoChip.isHidden = !hasUndo
        deletionCountLabel.isHidden = !deleting || (deletionCountLabel.text ?? "").isEmpty
        pinyinRow.isHidden = cursor || !composing
        preeditLabel.isHidden = pinyinRow.isHidden
        expand.isHidden = pinyinRow.isHidden || pinyin.isEmpty
        retry.isHidden = cursor || composing || !isUnavailable
        // R59: 拼音占齿轮的位置。
        settings.isHidden = !preeditLabel.isHidden
        settingsIcon.isHidden = settings.isHidden
        preeditSeparator.isHidden = preeditLabel.isHidden
        notifyPasteSlotChanged()
        setNeedsLayout()
        onComposing?()
    }
    func setPinyin(preedit: String, candidates: [String]) {
        guard preedit != self.preedit || candidates != pinyin else { return }
        if !preedit.isEmpty { hideSwitchHint() }
        // 加载更多只在末尾追加：保持滚动位置。
        let restart = preedit != self.preedit || !candidates.starts(with: pinyin)
        self.preedit = preedit
        pinyin = preedit.isEmpty ? [] : candidates
        preeditLabel.text = preedit
        updateVisibility()
        layoutPinyin()
        pinyinRow.show(pinyin, restart: restart)
    }
    private var barHeight: CGFloat { stripHeight > 0 ? stripHeight : bounds.height }
    private func layoutPaste() {
        guard let pasteControl, !pasteControl.isHidden else {
            pasteControl?.bounds = .zero
            return
        }
        let size = pasteControl.intrinsicContentSize
        guard bounds.width > 0, barHeight > 0, size.width > 0, size.height > 0 else {
            pasteControl.bounds = .zero
            return
        }
        // Keep UIPasteControl at its native untransformed size: shrinking its bounds drops
        // the remote label (leaving a blue placeholder), and scaling via transform fails
        // pasteboardd's ButtonTooTransformed authentication check.
        let rightEdge = landscapeCompact
            ? bounds.maxX - 2
            : SelectricLayout.artworkCandidatePaper.maxX * bounds.width / 390
        pasteControl.transform = .identity
        pasteControl.bounds = CGRect(origin: .zero, size: size)
        pasteControl.center = CGPoint(x: rightEdge - size.width / 2, y: barHeight / 2)
    }
    private func layoutUndo() {
        let slot = words[2].frame
        let h = barHeight
        let baseFont = wordFont(strong: false)
        let textSize = baseFont.pointSize * 0.85
        let pad: CGFloat = 7
        let inset: CGFloat = 4
        let iconGap: CGFloat = undoArrowShown ? 3 : 0
        let iconSize: CGFloat = undoArrowShown ? textSize * 1.15 : 0
        let textWidth = ((undo.currentTitle ?? "") as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: textSize)]).width
        let maxContent = max(1, slot.width - 2 * (inset + pad))
        let content = min(maxContent, iconSize + iconGap + textWidth)
        let chipW = content + 2 * pad
        let chipH = min(textSize * 1.9, h * 0.66)
        let chipTop = strip.midY - chipH / 2
        undoChip.frame = CGRect(x: slot.midX - chipW / 2, y: chipTop, width: chipW, height: chipH)
        undo.frame = CGRect(x: slot.minX, y: 0, width: slot.width, height: h)
        var config = undo.configuration ?? UIButton.Configuration.plain()
        config.baseForegroundColor = KeyboardColor.undoInk
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: inset + pad, bottom: 0, trailing: inset + pad)
        if undoArrowShown {
            let symbol = UIImage.SymbolConfiguration(pointSize: textSize * 0.9, weight: .medium)
            config.image = UIImage(systemName: "arrow.uturn.backward", withConfiguration: symbol)
            config.imagePadding = 3
        } else {
            config.image = nil
            config.imagePadding = 0
        }
        let titleText = undoShownText
        if let titleText, !titleText.isEmpty {
            var attrs = AttributeContainer()
            attrs.font = UIFont.systemFont(ofSize: textSize, weight: .regular)
            config.attributedTitle = AttributedString(titleText, attributes: attrs)
        } else {
            config.attributedTitle = nil
        }
        undo.configuration = config
    }
    /// 印候选的纸条：竖屏是机壳图上的开口，横屏是整条凹槽。
    var strip: CGRect {
        let h = barHeight
        if landscapeCompact { return CGRect(x: 0, y: 0, width: bounds.width, height: h) }
        return artworkPaper.applying(CGAffineTransform(scaleX: bounds.width / 390, y: h / 38))
    }
    /// 390 宽时的字号 `size`，按宽缩放，矮纸条按高收小。
    private func fontSize(_ size: CGFloat) -> CGFloat {
        let scale = landscapeCompact ? 1 : min(1.2, bounds.width / 390)
        let heightScale = landscapeCompact ? strip.height / 29 : barHeight / 38
        return max(10, size * min(scale, heightScale))
    }
    /// R59 一行：拼音、竖线、候选；拼音与候选同一基线。
    private func layoutPinyin() {
        let strip = strip, h = strip.midY * 2
        let rightLimit = landscapeCompact ? max(0, bounds.width - 44) : 338 * bounds.width / 390
        let size = fontSize(18)
        let candidate = UIFont.systemFont(ofSize: size)
        preeditLabel.font = .systemFont(ofSize: fontSize(14), weight: .medium)
        let baseline = (h - candidate.lineHeight) / 2 + candidate.ascender
        let top = baseline - (h - preeditLabel.font.lineHeight) / 2 - preeditLabel.font.ascender
        let width = min(strip.width * (landscapeCompact ? 0.3 : 0.45), ceil(preeditLabel.intrinsicContentSize.width))
        preeditLabel.frame = CGRect(x: strip.minX + 11, y: top, width: width, height: h)
        let length = min(14, strip.height * 0.5)
        preeditSeparator.frame = CGRect(x: preeditLabel.frame.maxX + 9, y: strip.midY - length / 2,
                                        width: 0.7, height: length)
        let rowStart = preeditSeparator.frame.maxX + 7
        pinyinRow.frame = CGRect(x: rowStart, y: 0, width: max(0, rightLimit - rowStart),
                                 height: landscapeCompact ? bounds.height : touchHeight)
        expand.frame = CGRect(x: rightLimit, y: 0,
                              width: landscapeCompact ? max(0, bounds.width - rightLimit) : 38 * bounds.width / 390,
                              height: pinyinRow.frame.height)
        let retryStart: CGFloat = landscapeCompact ? 46 : 54 * bounds.width / 390
        retry.frame = CGRect(x: retryStart, y: 0,
                             width: max(0, (landscapeCompact ? bounds.width - 2 : 374 * bounds.width / 390) - retryStart),
                             height: pinyinRow.frame.height)
        retry.titleLabel?.font = .systemFont(ofSize: landscapeCompact ? 17 : min(17, max(12, h * 0.42)))
        // 点击区比纸条高，图标和文字仍印在纸条中间。
        expand.textArea = (0, h)
        retry.textArea = (0, h)
        pinyinRow.style = CandidateList.Style(
            size: size, textY: 0, textHeight: h,
            highlightY: strip.minY + 3.6, highlightHeight: max(0, strip.height - 7.2),
            corner: 5, minWidth: 36, padding: 18)
    }
    /// 分隔线只在两侧都有内容时画；第三格的内容也可能是撤销（粘贴按钮在纸条外侧独立插槽）。
    private func layoutDividers() {
        var filled = words.map { !$0.isHidden && !($0.currentTitle ?? "").isEmpty }
        filled[2] = filled[2] || !undo.isHidden
        let strip = strip, length = min(14, strip.height * 0.5)
        for (i, divider) in dividers.enumerated() {
            divider.isHidden = !(filled[i] && filled[i + 1])
            divider.frame = CGRect(x: words[i + 1].frame.minX - 0.35, y: strip.midY - length / 2,
                                   width: 0.7, height: length)
        }
    }
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let height = pinyinRow.isHidden && retry.isHidden ? bounds.height : touchHeight
        return CGRect(x: 0, y: 0, width: bounds.width, height: height).contains(point)
    }
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear

        let ink = KeyboardColor.ink
        // The casting's four menu studs are painted over; this button adds the gear and hit area.
        settings.accessibilityLabel = String(localized: "键盘设置")
        settingsIcon.image = UIImage(systemName: "gearshape", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular))
        settingsIcon.tintColor = ink
        settingsIcon.contentMode = .scaleAspectFit
        settingsIcon.isUserInteractionEnabled = false
        settingsIcon.isAccessibilityElement = false
        settingsIcon.accessibilityIdentifier = "candidate.settings.icon"
        addSubview(settings)
        addSubview(settingsIcon)

        undoChip.backgroundColor = KeyboardColor.undoChip
        undoChip.layer.cornerRadius = 6
        undoChip.isUserInteractionEnabled = false
        undoChip.isHidden = true
        addSubview(undoChip)

        var undoConfig = UIButton.Configuration.plain()
        undoConfig.baseForegroundColor = KeyboardColor.undoInk
        undoConfig.titleLineBreakMode = .byTruncatingTail
        undo.configuration = undoConfig
        undo.titleLabel?.adjustsFontSizeToFitWidth = true
        undo.titleLabel?.minimumScaleFactor = 0.75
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
        for line in dividers + [preeditSeparator] {
            line.backgroundColor = KeyboardColor.hairline
            line.isUserInteractionEnabled = false
            addSubview(line)
        }
        addSubview(cursorLabel)
        deletionCountLabel.textColor = ink
        deletionCountLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        deletionCountLabel.adjustsFontSizeToFitWidth = true
        deletionCountLabel.minimumScaleFactor = 0.8
        deletionCountLabel.isHidden = true
        addSubview(deletionCountLabel)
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
        // 两种排法的收尾相同。
        defer { layoutPaste(); layoutDividers(); layoutPinyin() }
        if landscapeCompact { layoutLandscapeBar(); return }
        cursorLabel.adjustsFontSizeToFitWidth = false
        let h = barHeight
        let unit = bounds.width / 390
        // 图标中心对准原四个方格的中心（x 31）；矮栏图标不超过纸条内高的 0.75。
        settings.frame = CGRect(x: 0, y: 0, width: 51 * unit, height: h)
        let side = min(18, strip.height * 0.75)
        settingsIcon.frame = CGRect(x: 31 * unit - side / 2, y: strip.midY - side / 2, width: side, height: side)
        for (i, button) in words.enumerated() {
            let x = 51 + 103 * CGFloat(i)
            button.frame = CGRect(x: x * unit, y: 0, width: 103 * unit, height: h)
            button.textArea = (0, strip.midY * 2) // 点击区仍是整格，字印在纸条中线
            button.titleLabel?.font = wordFont(strong: button.tag == strong)
        }
        layoutUndo()
        cursorLabel.frame = words[0].frame.union(words[2].frame)
        let countW: CGFloat = deletionCountLabel.isHidden ? 0 : min(92, 99 * unit)
        deletionCountLabel.font = .systemFont(ofSize: min(13, wordFont(strong: false).pointSize), weight: .semibold)
        deletionCountLabel.frame = CGRect(x: 54 * unit, y: 0, width: countW, height: h)
        deletionLabel.frame = CGRect(x: 56 * unit + countW, y: 0, width: max(0, 299 * unit - countW), height: h)
    }
    private func layoutLandscapeBar() {
        let h = barHeight
        settings.frame = CGRect(x: 0, y: 0, width: 44, height: h)
        let side = min(18, h * 0.68)
        settingsIcon.frame = CGRect(x: 22 - side / 2, y: (h - side) / 2, width: side, height: side)
        let slotStart: CGFloat = 46
        // R64 这一排出现时没有展开键，不留它的位置。
        let end = max(0, bounds.width - 2)
        let slotW = min(160, max(0, (end - slotStart) / 3))
        for (i, button) in words.enumerated() {
            button.frame = CGRect(x: slotStart + CGFloat(i) * slotW, y: 0, width: slotW, height: h)
            button.textArea = (0, h)
            button.titleLabel?.font = wordFont(strong: button.tag == strong)
        }
        layoutUndo()
        cursorLabel.frame = CGRect(x: slotStart, y: 0, width: max(0, end - slotStart), height: h)
        cursorLabel.adjustsFontSizeToFitWidth = true
        cursorLabel.minimumScaleFactor = 0.7
        let countW: CGFloat = deletionCountLabel.isHidden ? 0 : min(84, max(0, end - slotStart) * 0.4)
        deletionCountLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        deletionCountLabel.frame = CGRect(x: slotStart, y: 0, width: countW, height: h)
        deletionLabel.frame = CGRect(x: slotStart + countW, y: 0, width: max(0, end - slotStart - countW), height: h)
    }
    private func wordFont(strong: Bool) -> UIFont {
        .systemFont(ofSize: fontSize(18), weight: strong ? .semibold : .regular)
    }
    private var undoShownText: String?
    private var undoArrowShown = false
    private var items: [CandidateItem] = []
    private var currentWord: String?
    /// R30.5 按空格会用的候选，半粗体。
    private var strong: Int?
    func setItems(_ items: [CandidateItem], currentWord: String?, strong: Int? = nil) {
        if !items.isEmpty || currentWord != nil { hideSwitchHint() }
        self.strong = strong
        self.items = items
        self.currentWord = currentWord
        displayWords()
        if !items.isEmpty { KeyboardPerfTrace.shared.mark(.candidatesShown) }
    }
    private func displayWords() {
        setNeedsLayout()
        for (i, button) in words.enumerated() {
            let index = i - (currentWord == nil ? 0 : 1)
            let item = items.indices.contains(index) ? items[index] : nil
            button.setTitle(index < 0 ? currentWord : item?.word, for: .normal)
            button.tag = index
            button.titleLabel?.font = wordFont(strong: index == strong)
            button.isEnabled = index < 0 || item != nil
        }
    }
    /// `title` 是读屏名称，`shown` 是按钮上显示的短文字（`arrow` 为真时前面带撤销图标）。
    func updateUndo(_ title: String?, shown: String? = nil, arrow: Bool = false) {
        if title != nil { hideSwitchHint() }
        undoTitle = title
        undoShownText = shown ?? title
        undoArrowShown = arrow
        undo.setTitle(undoShownText, for: .normal)
        undo.accessibilityLabel = title
        updateVisibility()
        displayWords()
        setNeedsLayout()
    }
    @objc private func choose(_ button: UIButton) { onWord?(button.tag) }
}

/// 固定 5 列网格：每项占整数列，左边缘严格落在列线上，行尾空着也不拉间距。
final class CandidateGridLayout: UICollectionViewLayout {
    var itemHeight: CGFloat = 44 { didSet { invalidateLayout() } }
    var lineSpacing: CGFloat = 4 { didSet { invalidateLayout() } }
    var columnsForItem: ((Int) -> Int)?
    private var frames: [CGRect] = []

    override var collectionViewContentSize: CGSize {
        CGSize(width: collectionView?.bounds.width ?? 0, height: frames.last?.maxY ?? 0)
    }

    override func prepare() {
        super.prepare()
        guard let cv = collectionView else { return }
        let column = max(1, floor(cv.bounds.width / 5))
        let stride = itemHeight + lineSpacing
        var col = 0
        var y: CGFloat = 0
        var result: [CGRect] = []
        let count = cv.numberOfItems(inSection: 0)
        result.reserveCapacity(count)
        for i in 0..<count {
            let span = min(5, max(1, columnsForItem?(i) ?? 1))
            if col + span > 5 { col = 0; y += stride }
            result.append(CGRect(x: CGFloat(col) * column, y: y, width: CGFloat(span) * column, height: itemHeight))
            col += span
            if col == 5 { col = 0; y += stride }
        }
        frames = result
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        var result: [UICollectionViewLayoutAttributes] = []
        for (i, frame) in frames.enumerated() where frame.intersects(rect) {
            let attributes = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: i, section: 0))
            attributes.frame = frame
            result.append(attributes)
        }
        return result
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard frames.indices.contains(indexPath.item) else { return nil }
        let attributes = UICollectionViewLayoutAttributes(forCellWith: indexPath)
        attributes.frame = frames[indexPath.item]
        return attributes
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        newBounds.width != collectionView?.bounds.width
    }
}

/// 拼音候选：栏里横排，展开后竖排。单元格复用，上千个候选也只有看得见的那些视图。
/// 展开后为固定 5 列网格。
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
        textWidths.removeAll()
        if style.textHeight > 0 { (collectionViewLayout as? CandidateGridLayout)?.itemHeight = style.textHeight }
        reloadData()
    } }
    private(set) var words: [String] = []
    /// 网格首格对应的原候选序号。
    private(set) var indexOffset = 0
    private var widths: [Int: CGFloat] = [:]
    private var textWidths: [Int: CGFloat] = [:]
    private var asking = false
    private let grid: Bool
    private let fadeMask = CAGradientLayer()

    init(grid: Bool) {
        self.grid = grid
        let layout: UICollectionViewLayout
        if grid {
            layout = CandidateGridLayout()
        } else {
            let flow = UICollectionViewFlowLayout()
            flow.scrollDirection = .horizontal
            flow.minimumLineSpacing = 3.5
            flow.minimumInteritemSpacing = 0
            layout = flow
        }
        super.init(frame: .zero, collectionViewLayout: layout)
        backgroundColor = .clear
        dataSource = self
        delegate = self
        register(CandidateCell.self, forCellWithReuseIdentifier: "candidate")
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = grid
        contentInsetAdjustmentBehavior = .never
        if let gridLayout = layout as? CandidateGridLayout {
            gridLayout.columnsForItem = { [weak self] index in self?.columnSpan(index) ?? 1 }
        } else {
            fadeMask.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
            fadeMask.startPoint = CGPoint(x: 0, y: 0.5)
            fadeMask.endPoint = CGPoint(x: 1, y: 0.5)
        }
        // 键盘扩展里系统会给滚动内容加边缘模糊，整行候选都会糊掉。
        if #available(iOS 26.0, *) {
            for edge in [topEdgeEffect, bottomEdgeEffect, leftEdgeEffect, rightEdgeEffect] { edge.isHidden = true }
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func touchesShouldCancel(in view: UIView) -> Bool { true }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateFadeMask()
    }

    /// 右边还有没滚到的内容时，末端 20 pt 渐隐；滚到底或全放下就不渐隐。
    private func updateFadeMask() {
        guard !grid else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let remaining = contentSize.width - (contentOffset.x + bounds.width)
        if remaining > 0.5, bounds.width > 20 {
            fadeMask.frame = bounds
            fadeMask.locations = [0, NSNumber(value: Double(1 - 20 / bounds.width)), 1]
            if layer.mask !== fadeMask { layer.mask = fadeMask }
        } else if layer.mask != nil {
            layer.mask = nil
        }
        CATransaction.commit()
    }

    /// `restart`：换了一组候选，回到开头；否则是在末尾追加。
    /// `indexOffset` 为首格的原候选序号。
    func show(_ new: [String], restart: Bool, indexOffset: Int = 0) {
        words = new
        self.indexOffset = indexOffset
        if restart { widths.removeAll(); textWidths.removeAll() }
        reloadData()
        if restart { contentOffset = .zero }
        setNeedsLayout()
    }

    func collectionView(_ view: UICollectionView, numberOfItemsInSection section: Int) -> Int { words.count }

    func collectionView(_ view: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = view.dequeueReusableCell(withReuseIdentifier: "candidate", for: indexPath) as! CandidateCell
        let index = indexPath.item
        let original = index + indexOffset
        cell.button.tag = original
        cell.button.accessibilityIdentifier = (grid ? "pinyin.grid." : "pinyin.candidate.") + String(original)
        cell.button.setTitle(words[index], for: .normal)
        cell.button.titleLabel?.font = font(index)
        cell.button.textArea = (style.textY, style.textHeight)
        cell.highlightArea = (style.highlightY, style.highlightHeight)
        cell.highlightInset = grid ? 2 : 0
        cell.highlight.backgroundColor = grid ? KeyboardColor.highlight : KeyboardColor.pill
        cell.highlight.isHidden = grid ? !(indexOffset == 0 && index == 0) : index != 0
        cell.highlight.layer.cornerRadius = style.corner
        cell.onTap = { [weak self] in self?.onSelect?($0) }
        cell.setNeedsLayout()
        return cell
    }

    private func font(_ index: Int) -> UIFont {
        .systemFont(ofSize: style.size, weight: index + indexOffset == 0 ? .semibold : .regular)
    }

    private func textWidth(_ index: Int) -> CGFloat {
        if let cached = textWidths[index] { return cached }
        let width = (words[index] as NSString).size(withAttributes: [.font: font(index)]).width
        textWidths[index] = width
        return width
    }

    private func columnSpan(_ index: Int) -> Int {
        guard index < words.count else { return 1 }
        let column = max(1, floor(bounds.width / 5))
        return min(5, max(1, Int(ceil((textWidth(index) + style.padding) / column))))
    }

    func collectionView(_ view: UICollectionView, layout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let index = indexPath.item
        let width = widths[index] ?? max(style.minWidth, ceil(textWidth(index)) + style.padding)
        widths[index] = width
        return CGSize(width: width, height: bounds.height)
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
    fileprivate var highlightInset: CGFloat = 2
    fileprivate var onTap: ((Int) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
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
        highlight.frame = CGRect(x: highlightInset, y: highlightArea.y,
                                 width: max(0, contentView.bounds.width - 2 * highlightInset), height: highlightArea.height)
    }
}

/// Takes touches over the full bar height but prints on the strip.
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
    public var onCandidateSelected: ((Int) -> Void)?
    public var onSettingsTap: (() -> Void)?
    public private(set) var isSettingsPanelVisible = false
    public let keyboardView = MechanicalKeyboardView()
    let actions = SettingsActions()
    var onCalibrate: (() -> Void)?
    var canCalibrate: (() -> Bool)?
    var bottomClearance: CGFloat = 0 { didSet { setNeedsLayout() } }
    let candidateBar = CandidateBarView()
    private let chassis = SelectricChassisView()
    var showsGlobe = true { didSet { updateSideKey() } }
    var showsLanguageKey = true { didSet { updateSideKey() } }
    var onPinyinCandidate: ((Int) -> Void)?
    /// R69 点了左列的一个读法，锁定它（不敲击）。
    public var onReading: ((Int) -> Void)?
    /// 是否有未上屏拼音（只反映 preedit，不含撤销、光标等提示）。
    var onPinyinChange: ((Bool) -> Void)?
    var onLoadMore: (() -> Void)?
    var onRetryPinyin: (() -> Void)?
    /// 展开的候选网格，盖在键区上；首次展开或被读取时才创建。
    private var _grid: CandidateList?
    var grid: CandidateList {
        if let _grid { return _grid }
        let list = CandidateList(grid: true)
        list.layer.cornerRadius = 8
        list.isHidden = true
        list.accessibilityIdentifier = "pinyin.grid"
        list.onSelect = { [weak self] in self?.onPinyinCandidate?($0) }
        list.onNearEnd = { [weak self] in self?.onLoadMore?() }
        insertSubview(list, aboveSubview: gridPaper)
        _grid = list
        return list
    }
    /// R69：九宫格的左列（标点 / 读法），盖在键区的左列上，自己收触摸；按需懒创建。
    private var _readingsStrip: ReadingStripView?
    private func makeReadingsStrip() -> ReadingStripView {
        if let _readingsStrip { return _readingsStrip }
        let strip = ReadingStripView { [unowned keyboardView] in keyboardView.makeStripCap() }
        strip.onReading = { [weak self] in self?.onReading?($0) }
        strip.onPress = { [unowned keyboardView] in keyboardView.pressStripKey($0, id: $1, sound: $2, action: $3) }
        strip.isUserInteractionEnabled = !replaying
        strip.isHidden = true
        insertSubview(strip, belowSubview: gridPaper)
        _readingsStrip = strip
        return strip
    }
    private(set) var isExpanded = false
    private var gridStart = 0
    /// 网格的纸底，一直接到候选栏，不露出中间的字球槽。
    private let gridPaper = UIView()
    var onPasteProviders: (([NSItemProvider]) -> Void)?
    var onClipboardPaste: ((String) -> Void)?
    var onClipboardPin: ((Bool, String) -> Void)?
    var onClipboardDelete: ((String) -> Void)?
    var onClipboardClearAll: (() -> Void)?
    var onEnableClipboardHistory: (() -> Void)?
    /// 剪贴板列表：首次打开或被读取时才创建，冷启动不分配 UITableView。
    private var _clipboard: ClipboardListView?
    var clipboard: ClipboardListView {
        if let _clipboard { return _clipboard }
        let list = ClipboardListView()
        list.isHidden = true
        list.onPaste = { [weak self] in self?.onClipboardPaste?($0) }
        list.onPin = { [weak self] in self?.onClipboardPin?($0, $1) }
        list.onDelete = { [weak self] in self?.onClipboardDelete?($0) }
        list.onClearAll = { [weak self] in self?.onClipboardClearAll?() }
        list.onEnableHistory = { [weak self] in self?.onEnableClipboardHistory?() }
        list.close.addAction(UIAction { [weak self] _ in self?.setClipboard(visible: false) }, for: .touchUpInside)
        insertSubview(list, belowSubview: candidateBar)
        _clipboard = list
        return list
    }
    func setClipboard(visible: Bool) {
        if visible {
            dismissSettingsPanel()
            setExpanded(false)
            keyboardView.cancelTouches()
            keyboardView.cancelPlayback()
            keyboardView.hideKeyPreviews()
            clipboard.isHidden = false
        } else {
            guard _clipboard != nil else { return }
            _clipboard?.isHidden = true
            _clipboard?.cancelClear()
        }
        gridPaper.isHidden = !visible && !isExpanded
        keyboardView.isHidden = visible || isExpanded || isSettingsPanelVisible
        updateReadingsStrip()
        setNeedsLayout()
        layoutIfNeeded()
        UIAccessibility.post(notification: .layoutChanged, argument: visible ? clipboard.close : candidateBar.settings)
    }
    private var sideKey = SelectricSideKey.globe
    private func updateSideKey() {
        let next = SelectricSideKey(showsGlobe: showsGlobe, showsLanguageKey: showsLanguageKey)
        guard sideKey != next else { return }
        sideKey = next
        keyboardView.setSideKey(next)
        setNeedsLayout()
    }
    /// R69：九宫格的左列；空的读法显示标点。
    public func setReadings(_ readings: [String]) {
        guard keyboardView.nineKey || !readings.isEmpty || _readingsStrip != nil else { return }
        makeReadingsStrip().setReadings(readings)
    }
    /// R69：左列属于九宫格的键区，键区被盖住时一起藏，恢复时一起回来。
    private func updateReadingsStrip() {
        let shouldShow = !keyboardView.isHidden && keyboardView.nineKey
        guard shouldShow || _readingsStrip != nil else { return }
        if shouldShow { makeReadingsStrip().isHidden = false }
        else { _readingsStrip?.isHidden = true }
    }
    func setPinyin(preedit: String, candidates: [String]) {
        let old = (preedit: candidateBar.preedit, words: candidateBar.pinyin)
        candidateBar.setPinyin(preedit: preedit, candidates: candidates)
        if !candidates.isEmpty { KeyboardPerfTrace.shared.mark(.candidatesShown) }
        guard isExpanded else { return }
        // 组合结束或清空就收起；部分选词后留着，显示剩余拼音的候选。
        // 部分选词换组时重算面板起点。
        if candidateBar.pinyin.isEmpty { gridStart = 0; setExpanded(false) }
        else if preedit != old.preedit || candidates != old.words {
            let restart = preedit != old.preedit || !candidates.starts(with: old.words)
            if restart {
                candidateBar.pinyinRow.layoutIfNeeded()
                gridStart = firstHiddenCandidateIndex()
            }
            grid.show(Array(candidateBar.pinyin.dropFirst(gridStart)), restart: restart, indexOffset: gridStart)
        }
    }

    /// 候选栏里第一个没有完整露出的候选序号；全部放下时回到 0。
    private func firstHiddenCandidateIndex() -> Int {
        let row = candidateBar.pinyinRow
        row.layoutIfNeeded()
        let minX = row.contentOffset.x - 0.5
        let maxX = row.contentOffset.x + row.bounds.width + 0.5
        for i in row.words.indices {
            guard let frame = row.layoutAttributesForItem(at: IndexPath(item: i, section: 0))?.frame else { continue }
            if frame.minX < minX || frame.maxX > maxX { return i }
        }
        return 0
    }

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
        updateReadingsStrip()
        grid.isHidden = !expanded
        gridPaper.isHidden = !expanded
        if expanded {
            setNeedsLayout()
            layoutIfNeeded()
            // 先把候选栏滚回开头，再从未完整显示的那个候选起排面板。
            candidateBar.pinyinRow.setContentOffset(.zero, animated: false)
            candidateBar.pinyinRow.layoutIfNeeded()
            gridStart = firstHiddenCandidateIndex()
        } else {
            gridStart = 0
        }
        grid.show(expanded ? Array(candidateBar.pinyin.dropFirst(gridStart)) : [], restart: true, indexOffset: expanded ? gridStart : 0)
        UIAccessibility.post(notification: .layoutChanged, argument: candidateBar.expand)
    }
    var systemDock = false {
        didSet {
            paintBody()
            setNeedsLayout()
        }
    }
    /// 不能用 .clear：键盘扩展里全透明的地方收不到触摸（iOS 27 实测）。
    private static let dockedBackground = UIColor(white: 0.5, alpha: 0.004)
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
        addSubview(candidateBar)
        candidateBar.onPasteProviders = { [weak self] in self?.onPasteProviders?($0) }
        candidateBar.onPasteSlotChanged = { [weak self] in self?.setNeedsLayout() }
        candidateBar.pinyinRow.onNearEnd = { [weak self] in self?.onLoadMore?() }
        candidateBar.onExpand = { [weak self] in
            guard let self else { return }
            setExpanded(!isExpanded)
        }
        candidateBar.onRetry = { [weak self] in self?.onRetryPinyin?() }
        candidateBar.settings.addTarget(self, action: #selector(toggleSettings), for: .touchUpInside)
        candidateBar.onWord = { [weak self] in self?.onCandidateSelected?($0) }
        candidateBar.onComposing = { [weak self] in
            guard let self else { return }
            onPinyinChange?(!candidateBar.preedit.isEmpty)
        }
        candidateBar.onPinyinCandidate = { [weak self] in self?.onPinyinCandidate?($0) }
    }
    required init?(coder: NSCoder) { fatalError() }

    /// R69：左列盖在键区的左列上，与键同一坐标系。右到键帽旁那条缝的中间（缝里的点归近的一侧）。
    private func placeReadingsStrip(_ metrics: SelectricLayout, _ kb: SelectricLayout.Keybed) {
        guard kb.nineKey, let first = kb.keys.first else { return }
        makeReadingsStrip().place(
            strip: kb.strip.offsetBy(dx: metrics.bed.minX, dy: metrics.bed.minY),
            hitWidth: (kb.strip.maxX + first.minX) / 2 - kb.strip.minX,
            item: kb.stripItem, gap: kb.stripGap, count: kb.stripCount,
            unit: legendUnit(metrics.bed.width, compactLandscape: metrics.landscapeCompact),
            landscape: metrics.landscapeCompact
        )
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let raw = SelectricLayout(size: bounds.size, clearance: bottomClearance)
        let metrics = raw.displayed()
        keyboardView.compactLandscape = metrics.landscapeCompact
        let kb = SelectricLayout.Keybed.forDisplay(
            size: metrics.bed.size,
            sideKey: sideKey,
            secondRowCount: SelectricLayout.Keybed.secondRowCount(for: keyboardView.rows),
            compactLandscape: metrics.landscapeCompact,
            nineKey: keyboardView.nineKey
        )
        chassis.frame = metrics.casting
        let dockedPhonePortrait = systemDock && traitCollection.userInterfaceIdiom == .phone && !metrics.landscapeCompact
        var paper = SelectricLayout.candidatePaper(barHeight: metrics.bar.height, dockedPhonePortrait: dockedPhonePortrait)
        let pasteReserve = (!metrics.landscapeCompact && bounds.width > 0) ? candidateBar.pasteSlotWidth : 0
        if pasteReserve > 0 {
            paper.size.width = max(40, paper.size.width - pasteReserve * 390 / bounds.width)
        }
        chassis.candidatePaper = paper
        candidateBar.artworkPaper = paper
        // Docked and not painting: the host draws the backdrop and rounds its corners.
        paintBody()
        chassis.setGeometry(metrics, keybed: kb)
        layer.cornerRadius = paintsBody ? min(13, metrics.bar.height * 0.4) : 0
        chassis.finishEdges(at: metrics.bed.maxY, extendsBelowKeys: bottomClearance > 0)
        candidateBar.landscapeCompact = metrics.landscapeCompact
        if metrics.landscapeCompact {
            let slot = kb.candidateSlot
            candidateBar.stripHeight = slot.height
            candidateBar.frame = CGRect(x: metrics.bed.minX + slot.minX, y: metrics.bed.minY,
                                        width: slot.width, height: metrics.bar.height)
        } else {
            candidateBar.stripHeight = metrics.bar.height
            candidateBar.frame = metrics.bar
        }
        keyboardView.frame = metrics.bed
        keyboardView.layoutIfNeeded()
        placeReadingsStrip(metrics, kb)
        updateReadingsStrip()
        // 网格排在候选栏的点击区之下（横屏的候选栏从 landscapeGap 起，比 bar.maxY 低）；纸底仍从 bar.maxY 接起。
        let top = candidateBar.frame.minY + candidateBar.touchHeight
        let gridFrame = CGRect(x: 8, y: top, width: max(0, bounds.width - 16), height: max(0, metrics.bed.maxY - top - 4))
        let paperTop = metrics.bar.maxY + (metrics.landscapeCompact ? 0 : 1)
        gridPaper.frame = CGRect(x: 8, y: paperTop, width: gridFrame.width,
                                 height: max(0, gridFrame.maxY - paperTop))
        if let grid = _grid {
            grid.frame = gridFrame
            let compact = metrics.landscapeCompact || metrics.bar.height < 30
            let cell: CGFloat = compact ? 34 : 44
            grid.style = CandidateList.Style(size: compact ? 17 : 20, textY: 0, textHeight: cell,
                                             highlightY: 4, highlightHeight: cell - 8, corner: 6, minWidth: 48, padding: 12)
        }
        _clipboard?.frame = metrics.landscapeCompact ? gridFrame : gridPaper.frame
        panel?.frame = bounds
        panel?.bottomClearance = bottomClearance
    }
    /// 系统底座的底色由宿主按它自己的外观画，扩展改不了：有效外观与宿主相反时自己画机身。
    private var paintsBody: Bool {
        guard systemDock else { return true }
        let effective = overrideUserInterfaceStyle
        let host = superview?.traitCollection.userInterfaceStyle ?? .unspecified
        return effective != .unspecified && host != .unspecified && effective != host
    }
    private func paintBody() {
        let paints = paintsBody
        backgroundColor = paints ? KeyboardColor.enamel : Self.dockedBackground
        if chassis.openingsOnly == paints { chassis.openingsOnly = !paints }
        panel?.backgroundColor = paints ? .systemGroupedBackground : Self.dockedBackground
    }
    /// 宿主强制的外观与系统不一致时（如浅色系统下的 Spotlight），由控制器写入系统外观；固定主题时忽略。
    var systemStyle: UIUserInterfaceStyle = .unspecified {
        didSet {
            guard systemStyle != oldValue else { return }
            if preferences == nil || preferences?.theme == .system { applyTheme() }
        }
    }
    private func applyTheme() {
        let fixed = preferences?.theme.style ?? .unspecified
        overrideUserInterfaceStyle = fixed == .unspecified ? systemStyle : fixed
        paintBody()
        candidateBar.syncPasteAppearance(overrideUserInterfaceStyle)
    }
    func applyAppearance(_ settings: KeyboardSettings) {
        preferences = settings
        applyTheme()
        keyboardView.showsLoupe = settings.loupeEnabled
        keyboardView.holdForSymbols = settings.holdForSymbols
        keyboardView.numberHintsOnly = settings.numberHintsOnly
        if isSettingsPanelVisible { panel?.display(settings) }
        setNeedsLayout()
    }
    var replaying = false {
        didSet {
            candidateBar.isHidden = replaying || isSettingsPanelVisible
            keyboardView.isUserInteractionEnabled = !replaying
            _readingsStrip?.isUserInteractionEnabled = !replaying
            if replaying { setExpanded(false) }
            accessibilityElementsHidden = replaying
        }
    }
    func showCandidateUndo(_ title: String?, shown: String? = nil, arrow: Bool = false, perform: @escaping () -> Void) {
        candidateBar.updateUndo(title, shown: shown, arrow: arrow)
        candidateBar.onUndo = perform
    }
    func setSettingsPanel(visible: Bool, isShared: Bool = false, fullAccess: Bool? = nil) {
        if visible {
            setExpanded(false)
            let controls: MachineSettingsView
            if let panel { controls = panel }
            else {
                controls = MachineSettingsView(inApp: false, actions: actions)
                controls.back.addTarget(self, action: #selector(toggleSettings), for: .touchUpInside)
                controls.calibration.addAction(UIAction { [weak self] _ in self?.onCalibrate?() }, for: .touchUpInside)
                addSubview(controls)
                panel = controls
            }
            paintBody()
            controls.frame = bounds
            controls.bottomClearance = bottomClearance
#if DEBUG
            controls.showsCalibration = canCalibrate?() == true
#endif
            controls.setSoundRestricted(fullAccess == false)
            controls.setSoundNote(fullAccess == false
                ? String(localized: "想听击键声，需要在系统设置里为本键盘开启「完全访问」。它用于播放声音、同步设置和显示粘贴按钮，不联网。手机静音时没有声音。") : nil)
            if let preferences { controls.display(preferences) }
            if !isSettingsPanelVisible { controls.resetScroll() }
            keyboardView.cancelPlayback()
            setClipboard(visible: false)
            controls.showsClipboard = actions.onOpenClipboard != nil
        }
        let changed = isSettingsPanelVisible != visible
        isSettingsPanelVisible = visible
        if visible { keyboardView.hideKeyPreviews() }
        keyboardView.isHidden = visible
        updateReadingsStrip()
        candidateBar.isHidden = visible || replaying
        panel?.isHidden = !visible
        chassis.isHidden = visible
        if !visible { panel?.cancelClear() }
        if changed { UIAccessibility.post(notification: .screenChanged, argument: visible ? panel?.back : candidateBar.settings) }
    }
    @objc func dismissSettingsPanel() { setSettingsPanel(visible: false) }
    @objc private func toggleSettings() { onSettingsTap?() }
}
