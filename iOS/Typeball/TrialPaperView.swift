import UIKit

/// The editor and replay copy use the same type measure and fixed printing line.
final class TrialPaperView: UIView {
    var onCaretPosition: ((CGFloat, Bool) -> Void)?
    private let editor: UITextView
    private let copy = UITextView()
    private let surface = UIView()
    private let hint = WorkbenchStyle.text(String(localized: "敲一个键，开始试打"), style: .body, size: 16,
                                           color: WorkbenchStyle.Trial.hint)
    static let sideInset: CGFloat = 13
    static let lineHeight: CGFloat = 37
    private static let ink: [NSAttributedString.Key: Any] = {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byCharWrapping
        paragraph.minimumLineHeight = TrialPaperView.lineHeight
        paragraph.maximumLineHeight = TrialPaperView.lineHeight
        let font = UIFont.monospacedSystemFont(ofSize: 19, weight: .bold)
        let advance = ("M" as NSString).size(withAttributes: [.font: font]).width
        return [.font: font, .kern: 14 - advance, .baselineOffset: 5,
                .foregroundColor: UIColor(rgb: 0x13232C), .paragraphStyle: paragraph]
    }()
    private static func textMargin(_ width: CGFloat) -> CGFloat { min(49, width * 0.135) }
    private let roll = TrialPaperRoll()
    private var feedClock: CADisplayLink?
    private var feedStart: CFTimeInterval = 0
    private var feedDistance: CGFloat = 0
    private var feedDuration = 0.18
    var isFeeding: Bool { feedClock != nil }
    private var sheet: UITextView { copy.isHidden ? editor : copy }
    private var replayCursor = 0
    private(set) var isComposing = false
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
            sheet.typingAttributes = Self.ink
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
        hint.maximumContentSizeCategory = .extraExtraExtraLarge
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
        let margin = Self.textMargin(surface.bounds.width)
        let bottomInset: CGFloat = surface.bounds.height < 120 ? 8 : 16
        let textInset = UIEdgeInsets(top: max(0, surface.bounds.height - Self.lineHeight - bottomInset),
                                     left: margin, bottom: bottomInset, right: margin)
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
    func setComposing(_ value: Bool) {
        isComposing = value
        updateHint()
    }
    private func updateHint() {
        hint.isHidden = editor.hasText || !copy.isHidden || isComposing
    }

    func position(animated: Bool, edited: Bool = false) {
        updateHint()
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
        editor.attributedText = NSAttributedString(string: text, attributes: Self.ink)
        editor.typingAttributes = Self.ink
        editor.selectedRange = selection
        position(animated: false)
    }

    func type(_ character: String) {
        copy.textStorage.append(NSAttributedString(string: character, attributes: Self.ink))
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

    // MARK: Share

    /// The width the image is laid out at: the sheet as it is on screen.
    var sheetWidth: CGFloat { surface.bounds.width }

    /// 4 bytes a pixel: at most 64 MB for the bitmap.
    static let sharePixelLimit: CGFloat = 16_000_000
    /// The largest texture current devices can show in one piece.
    static let shareSideLimit: CGFloat = 16_384

    /// The screen scale, reduced as far as 1x to stay within both limits; nil if even 1x does not fit.
    static func shareScale(size: CGSize, screenScale: CGFloat) -> CGFloat? {
        let scale = min(screenScale, shareSideLimit / max(size.width, size.height),
                        (sharePixelLimit / (size.width * size.height)).squareRoot())
        return scale >= 1 ? scale : nil
    }

    /// The same TextKit measure as the sheet, so lines break where they do on screen.
    static func shareLayout(_ text: String, width: CGFloat) -> (NSTextStorage, NSLayoutManager, NSTextContainer) {
        let storage = NSTextStorage(string: text, attributes: Self.ink)
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: width - 2 * textMargin(width),
                                                     height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.lineBreakMode = .byCharWrapping
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        return (storage, manager, container)
    }

    /// The whole manuscript on its paper, or nil when it is too long for one image.
    /// Paper is paper: the same light sheet in either appearance. Safe off the main thread.
    static func shareImage(_ text: String, width: CGFloat, screenScale: CGFloat) -> UIImage? {
        let (storage, manager, container) = shareLayout(text, width: width)
        let top = 2 * lineHeight
        let size = CGSize(width: width, height: ceil(manager.usedRect(for: container).maxY) + 2 * top)
        guard let scale = shareScale(size: size, screenScale: screenScale) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        format.preferredRange = .standard
        let tile = TrialPaperRoll.makeTile(width: width, ruling: top.truncatingRemainder(dividingBy: lineHeight),
                                           dark: false, paperColor: WorkbenchStyle.Trial.paper, scale: scale)
        return withExtendedLifetime(storage) {
            UIGraphicsImageRenderer(size: size, format: format).image { _ in
                for y in stride(from: 0, to: size.height, by: tile.size.height) {
                    tile.draw(at: CGPoint(x: 0, y: y))
                }
                manager.drawGlyphs(forGlyphRange: manager.glyphRange(for: container),
                                   at: CGPoint(x: textMargin(width), y: top))
            }
        }
    }
}

/// 重放一个字符要按的键、所在语言/页面与 shift（大写用 oneShot 键位，shift 灯同步）。
struct TrialReplayStep: Equatable {
    let key: String
    let language: InputLanguage
    let page: KeyboardPage
    let shift: ShiftState
}

/// 当前键位先查；打不出时按 当前语言→另一语言、字母(小写/大写)→数字→符号 找第一套含有的键位。
/// 长按才能给出的字退回对应长按源键；仍找不到用空格键走位，稿纸始终写原字符。
func trialReplayStep(for character: Character, language: InputLanguage,
                     page: KeyboardPage, shift: ShiftState) -> TrialReplayStep {
    if character.isNewline { return TrialReplayStep(key: FunctionKeyID.return, language: language, page: page, shift: .off) }
    if character == " " { return TrialReplayStep(key: FunctionKeyID.space, language: language, page: page, shift: .off) }
    if character.unicodeScalars.first?.properties.isIdeographic == true,
       let letter = String(character).applyingTransform(.mandarinToLatin, reverse: false)?
        .applyingTransform(.stripDiacritics, reverse: false)?.lowercased().first,
       ("a"..."z").contains(letter) {
        return TrialReplayStep(key: String(letter), language: language, page: .letters, shift: .off)
    }
    func match(_ lang: InputLanguage, _ pg: KeyboardPage, _ sh: ShiftState) -> TrialReplayStep? {
        let ids = KeyboardLayout.rows(page: pg, shift: sh, language: lang).flatMap { $0 }.map(\.id)
        if character.isASCII, character.isLetter {
            let key = String(character).lowercased()
            guard pg == .letters, ids.contains(key) else { return nil }
            if character.isUppercase { return sh != .off ? TrialReplayStep(key: key, language: lang, page: pg, shift: .oneShot) : nil }
            return sh == .off ? TrialReplayStep(key: key, language: lang, page: pg, shift: .off) : nil
        }
        guard ids.contains(String(character)) else { return nil }
        return TrialReplayStep(key: String(character), language: lang, page: pg, shift: .off)
    }
    if let current = match(language, page, shift) { return current }
    let languages: [InputLanguage] = language == .chinese ? [.chinese, .english] : [.english, .chinese]
    for lang in languages {
        for candidate: (KeyboardPage, ShiftState) in [(.letters, .off), (.letters, .oneShot), (.numbers, .off), (.symbols, .off)] {
            if let found = match(lang, candidate.0, candidate.1) { return found }
        }
    }
    for lang in languages {
        let holds = KeyboardLayout.holdSymbols(language: lang)
        if let source = holds.keys.sorted().first(where: { holds[$0] == String(character) }) {
            for p in KeyboardPage.allCases where KeyboardLayout.rows(page: p, language: lang).flatMap({ $0 }).contains(where: { $0.id == source }) {
                return TrialReplayStep(key: source, language: lang, page: p, shift: .off)
            }
        }
    }
    return TrialReplayStep(key: FunctionKeyID.space, language: language, page: page, shift: .off)
}
