import UIKit

/// The editor and replay copy use the same type measure and fixed printing line.
final class TrialPaperView: UIView {
    var onCaretPosition: ((CGFloat, Bool) -> Void)?
    private let editor: UITextView
    private let copy = UITextView()
    private let surface = UIView()
    private let hint = WorkbenchStyle.text("敲一个键，开始试打", style: .body, size: 16,
                                           color: WorkbenchStyle.Trial.hint)
    static let sideInset: CGFloat = 13
    static let lineHeight: CGFloat = 37
    private let ink: [NSAttributedString.Key: Any] = {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byCharWrapping
        paragraph.minimumLineHeight = TrialPaperView.lineHeight
        paragraph.maximumLineHeight = TrialPaperView.lineHeight
        let font = UIFont(name: "CourierNewPS-BoldMT", size: 19) ?? .monospacedSystemFont(ofSize: 19, weight: .bold)
        let advance = ("M" as NSString).size(withAttributes: [.font: font]).width
        return [.font: font, .kern: 14 - advance, .baselineOffset: 5,
                .foregroundColor: UIColor(skinHex: "13232C")!, .paragraphStyle: paragraph]
    }()
    private let roll = TrialPaperRoll()
    private var feedClock: CADisplayLink?
    private var feedStart: CFTimeInterval = 0
    private var feedDistance: CGFloat = 0
    private var feedDuration = 0.18
    var isFeeding: Bool { feedClock != nil }
    private var sheet: UITextView { copy.isHidden ? editor : copy }
    private var replayCursor = 0
    private var lastLine: CGFloat?
    private var previousSize = CGSize.zero
    private var rewindSheet: UITextView?
    private var rewindClock: CADisplayLink?
    private var rewindStart: CFTimeInterval = 0
    private var rewindDuration: CFTimeInterval = 0
    private var rewindOffset: CGFloat = 0

    init(editor: UITextView) {
        self.editor = editor
        super.init(frame: .zero)
        clipsToBounds = true
        surface.overrideUserInterfaceStyle = .light
        surface.layer.cornerRadius = 12
        surface.layer.cornerCurve = .continuous
        surface.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        surface.clipsToBounds = true
        surface.backgroundColor = WorkbenchStyle.Trial.paper
        addSubview(surface)
        surface.addSubview(roll.stock)
        for sheet in [editor, copy] {
            sheet.backgroundColor = .clear
            sheet.typingAttributes = ink
            sheet.tintColor = WorkbenchStyle.Trial.caret
            sheet.textContainer.lineFragmentPadding = 0
            sheet.textContainer.lineBreakMode = .byCharWrapping
            sheet.contentInsetAdjustmentBehavior = .never
            sheet.showsVerticalScrollIndicator = false
            sheet.autocorrectionType = .no
            sheet.smartDashesType = .no
            sheet.smartQuotesType = .no
            sheet.smartInsertDeleteType = .no
            surface.addSubview(sheet)
        }
        copy.isEditable = false
        copy.isSelectable = false
        copy.isHidden = true
        hint.isAccessibilityElement = false
        hint.isUserInteractionEnabled = false
        hint.numberOfLines = 1
        surface.addSubview(hint)
        surface.addSubview(roll)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != previousSize else {
            if roll.configure(size: surface.bounds.size, traits: surface.traitCollection) {
                refreshRoll(inkChanged: true)
            }
            return
        }
        settleFeed()
        previousSize = bounds.size
        surface.frame = bounds.insetBy(dx: Self.sideInset, dy: 0)
        let margin = min(49, surface.bounds.width * 0.135)
        let textInset = UIEdgeInsets(top: max(0, surface.bounds.height - Self.lineHeight - 16),
                                     left: margin, bottom: 16, right: margin)
        for sheet in [editor, copy] {
            sheet.frame = surface.bounds
            sheet.textContainerInset = textInset
        }
        let hintLeading = textInset.left + 5
        hint.frame = CGRect(x: hintLeading, y: textInset.top,
                            width: max(0, surface.bounds.width - hintLeading - textInset.right),
                            height: Self.lineHeight)
        roll.configure(size: surface.bounds.size, traits: surface.traitCollection)
        position(animated: false)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) ||
            traitCollection.displayScale != previousTraitCollection?.displayScale {
            setNeedsLayout()
        }
    }
    func refreshRoll(inkChanged: Bool = false) {
        let visible = rewindSheet ?? sheet
        roll.update(text: visible, offset: visible.contentOffset.y - visible.transform.ty, inkChanged: inkChanged)
    }
    private func settleFeed() {
        feedClock?.invalidate()
        feedClock = nil
        sheet.transform = .identity
        refreshRoll()
    }
    @objc private func advanceFeed(_ clock: CADisplayLink) {
        let t = min(1, max(0, (clock.targetTimestamp - feedStart) / feedDuration))
        if t >= 1 { settleFeed(); return }
        let remaining = (1 - t) * (1 - t) * (1 + 1.4 * t)
        sheet.transform = CGAffineTransform(translationX: 0, y: feedDistance * remaining)
        refreshRoll()
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { settleFeed(); endRewind() }
    }
    func finishFeedBeforeSystemInput() {
        if isFeeding { settleFeed() }
    }
    func prepareStroke(_ key: String) {
        if isFeeding, key.count == 1 {
            let now = CACurrentMediaTime()
            let remaining = feedDuration - (now - feedStart)
            if remaining > 0.055 {
                feedDistance = sheet.transform.ty
                feedStart = now
                feedDuration = 0.055
            }
        }
    }
    func strike(_ key: String) {
        if isFeeding && key != FunctionKeyID.return { settleFeed() }
    }
    func position(animated: Bool, edited: Bool = false) {
        hint.isHidden = editor.hasText || !copy.isHidden
        guard bounds.height > 0, let position = sheet.position(from: sheet.beginningOfDocument, offset: copy.isHidden ? editor.selectedRange.location : replayCursor) else { return }
        sheet.layoutManager.ensureLayout(for: sheet.textContainer)
        let caret = sheet.caretRect(for: position)
        let inset = sheet.textContainerInset
        let usableWidth = sheet.bounds.width - inset.left - inset.right - 14
        if usableWidth > 0, caret.midX.isFinite {
            onCaretPosition?(min(1,max(0,(caret.midX-inset.left)/usableWidth)), animated)
        }
        let offset = max(0, caret.minY - sheet.textContainerInset.top)
        let delta = offset - (lastLine ?? offset)
        lastLine = offset
        let residual = sheet.transform.ty
        sheet.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
        let moves = animated && !UIAccessibility.isReduceMotionEnabled
        let feed = abs(delta) > 8
        if feed && moves {
            feedClock?.invalidate()
            feedDistance = min(bounds.height, max(-bounds.height, delta + residual))
            sheet.transform = CGAffineTransform(translationX: 0, y: feedDistance)
            feedDuration = 0.18
            feedStart = CACurrentMediaTime()
            let clock = CADisplayLink(target: self, selector: #selector(advanceFeed(_:)))
            clock.add(to: .main, forMode: .common)
            feedClock = clock
        } else if !moves {
            settleFeed()
        }
        refreshRoll(inkChanged: edited || !animated)
    }

    func rewind(duration: TimeInterval) {
        settleFeed()
        endRewind()
        replayCursor = 0
        copy.text = ""
        copy.selectedRange = .init(location: 0, length: 0)
        copy.isHidden = false
        editor.alpha = 0
        lastLine = nil
        position(animated: true)
        guard duration > 0 else { return }
        // Scroll the actual manuscript. Even lines above the visible page
        // pass through the printing line on the way back to the beginning.
        let rewind = UITextView(frame: surface.bounds)
        rewind.isEditable = false
        rewind.isSelectable = false
        rewind.isUserInteractionEnabled = false
        rewind.contentInsetAdjustmentBehavior = .never
        rewind.showsVerticalScrollIndicator = false
        rewind.backgroundColor = editor.backgroundColor
        rewind.textContainer.lineFragmentPadding = 0
        rewind.textContainerInset = editor.textContainerInset
        rewind.attributedText = editor.attributedText
        surface.insertSubview(rewind, belowSubview: copy)
        copy.alpha = 0
        rewindOffset = editor.contentOffset.y
        rewind.setContentOffset(CGPoint(x: 0, y: rewindOffset), animated: false)
        rewindSheet = rewind
        refreshRoll()
        rewindStart = CACurrentMediaTime()
        rewindDuration = duration
        let clock = CADisplayLink(target: self, selector: #selector(windPaper(_:)))
        clock.add(to: .main, forMode: .common)
        rewindClock = clock
    }
    @objc private func windPaper(_ clock: CADisplayLink) {
        let t = min(1, max(0, (clock.targetTimestamp-rewindStart)/rewindDuration))
        let progress = CGFloat(t*t*(3-2*t))
        rewindSheet?.setContentOffset(CGPoint(x: 0, y: rewindOffset*(1-progress)), animated: false)
        rewindSheet?.transform = CGAffineTransform(translationX: 0, y: 50*progress)
        refreshRoll()
        if t >= 1 { endRewind() }
    }
    private func endRewind() {
        rewindClock?.invalidate()
        rewindClock = nil
        rewindSheet?.removeFromSuperview()
        rewindSheet = nil
        copy.alpha = 1
        refreshRoll()
    }

    func loadDraft(_ text: String, selection: NSRange) {
        editor.attributedText = NSAttributedString(string: text, attributes: ink)
        editor.typingAttributes = ink
        editor.selectedRange = selection
        position(animated: false)
    }

    func type(_ character: String) {
        copy.textStorage.append(NSAttributedString(string: character, attributes: ink))
        replayCursor = copy.textStorage.length
        copy.selectedRange = NSRange(location: replayCursor, length: 0)
        position(animated: true, edited: true)
    }

    func restore() {
        settleFeed()
        endRewind()
        copy.isHidden = true
        copy.text = ""
        editor.alpha = 1
        lastLine = nil
        position(animated: false)
    }
    #if DEBUG
    var replayText: String { copy.text }
    #endif
}

/// The physical key for one printed grapheme; the paper keeps its exact string.
func trialReplayKey(_ character: Character) -> String {
    if character.isNewline { return FunctionKeyID.return }
    if character == " " { return FunctionKeyID.space }
    return String(character).lowercased()
}
