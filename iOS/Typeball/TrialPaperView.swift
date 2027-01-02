import UIKit

/// The editor and replay copy share the same type measure and scroll top-down.
final class TrialPaperView: UIView {
    var onCaretPosition: ((CGFloat, Bool) -> Void)?
    private let editor: UITextView
    private let copy = UITextView()
    private let surface = UIView()
    private let hint = WorkbenchStyle.text(String(localized: "敲一个键，开始试打"), style: .body, size: 16,
                                           color: WorkbenchStyle.Trial.hint)
    private let fillSample = UIButton(type: .system)
    var onFillSample: (() -> Void)?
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
    var isFeeding: Bool { false }
    private var sheet: UITextView { copy.isHidden ? editor : copy }
    private var replayCursor = 0
    private(set) var isComposing = false
    private(set) var isFloatingCursorActive = false
    private var previousSize = CGSize.zero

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

        var sampleConfig = UIButton.Configuration.tinted()
        sampleConfig.title = String(localized: "填入示例试试重播")
        sampleConfig.image = UIImage(systemName: "text.badge.plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        sampleConfig.imagePadding = 6
        sampleConfig.cornerStyle = .capsule
        sampleConfig.baseBackgroundColor = UIColor(rgb: 0x07565D).withAlphaComponent(0.10)
        sampleConfig.baseForegroundColor = UIColor(rgb: 0x07565D)
        sampleConfig.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12)
        sampleConfig.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var updated = attributes
            updated.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .systemFont(ofSize: 13, weight: .semibold), maximumPointSize: 17)
            return updated
        }
        fillSample.configuration = sampleConfig
        fillSample.accessibilityIdentifier = "trial.fillSample"
        fillSample.addAction(UIAction { [weak self] _ in self?.onFillSample?() }, for: .touchUpInside)
        surface.addSubview(fillSample)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != previousSize else { return }
        previousSize = bounds.size
        surface.frame = bounds.insetBy(dx: Self.sideInset, dy: 0)
        let margin = Self.textMargin(surface.bounds.width)
        let textInset = UIEdgeInsets(top: 16, left: margin, bottom: 16, right: margin)
        for sheet in [editor, copy] {
            sheet.frame = surface.bounds
            sheet.textContainerInset = textInset
        }
        let hintLeading = textInset.left + 5
        let hintWidth = max(0, surface.bounds.width - hintLeading - textInset.right)
        hint.frame = CGRect(x: hintLeading, y: textInset.top, width: hintWidth, height: Self.lineHeight)
        let sampleSize = fillSample.sizeThatFits(CGSize(width: hintWidth, height: 44))
        fillSample.frame = CGRect(x: hintLeading, y: hint.frame.maxY + 8,
                                  width: min(hintWidth, max(44, sampleSize.width)),
                                  height: max(36, sampleSize.height))
        position(animated: false)
    }

    func setComposing(_ value: Bool) {
        isComposing = value
        updateHint()
    }

    func setFloatingCursor(active: Bool) {
        guard isFloatingCursorActive != active else { return }
        isFloatingCursorActive = active
        if !active {
            position(animated: true)
        }
    }

    /// 试打页浮点光标实时移动时平滑卷动稿纸并同步水平字球比例。
    func followFloatingCursor(at point: CGPoint) {
        let inset = editor.textContainerInset
        let topMargin: CGFloat = 24
        let bottomMargin: CGFloat = 16
        let currentOffset = editor.contentOffset.y
        let used = editor.layoutManager.usedRect(for: editor.textContainer)
        let extra = editor.layoutManager.extraLineFragmentRect
        let contentHeight = max(editor.contentSize.height, max(used.maxY, extra.maxY) + inset.top + inset.bottom)
        let maxOffset = max(0, contentHeight - editor.bounds.height)
        if point.y < currentOffset + topMargin {
            editor.setContentOffset(CGPoint(x: 0, y: max(0, point.y - topMargin)), animated: false)
        } else if point.y > currentOffset + editor.bounds.height - bottomMargin {
            let target = min(maxOffset, point.y - (editor.bounds.height - bottomMargin))
            editor.setContentOffset(CGPoint(x: 0, y: max(0, target)), animated: false)
        }
        let usableWidth = editor.bounds.width - inset.left - inset.right - 14
        if usableWidth > 0, point.x.isFinite {
            onCaretPosition?(min(1, max(0, (point.x - inset.left) / usableWidth)), false)
        }
    }
    private func updateHint() {
        let empty = !editor.hasText && copy.isHidden && !isComposing
        hint.isHidden = !empty
        fillSample.isHidden = !empty
    }

    func position(animated: Bool, edited: Bool = false) {
        updateHint()
        let loc = copy.isHidden ? editor.selectedRange.location : replayCursor
        guard bounds.height > 0, let position = sheet.position(from: sheet.beginningOfDocument, offset: loc) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sheet.layoutManager.ensureLayout(for: sheet.textContainer)
        let caret = sheet.caretRect(for: position)
        let inset = sheet.textContainerInset
        if sheet.bounds.height > 0 {
            let currentOffset = sheet.contentOffset.y
            let contentHeight = max(sheet.contentSize.height,
                                    sheet.layoutManager.usedRect(for: sheet.textContainer).height + inset.top + inset.bottom)
            let maxOffset = max(0, contentHeight - sheet.bounds.height)
            let visibleTop = currentOffset + inset.top
            let visibleBottom = currentOffset + sheet.bounds.height - inset.bottom
            var targetOffset = currentOffset
            if caret.minY < visibleTop {
                targetOffset = caret.minY - inset.top
            } else if caret.maxY > visibleBottom {
                targetOffset = caret.maxY - (sheet.bounds.height - inset.bottom)
            }
            let clampedOffset = min(maxOffset, max(0, targetOffset))
            if abs(clampedOffset - currentOffset) > 0.5 {
                sheet.setContentOffset(CGPoint(x: 0, y: clampedOffset), animated: false)
            }
        }
        sheet.layoutIfNeeded()
        CATransaction.commit()
        let usableWidth = sheet.bounds.width - inset.left - inset.right - 14
        if usableWidth > 0, caret.midX.isFinite {
            onCaretPosition?(min(1, max(0, (caret.midX - inset.left) / usableWidth)), animated)
        }
    }

    func rewind(duration: TimeInterval) {
        replayCursor = 0
        copy.text = ""
        copy.selectedRange = NSRange(location: 0, length: 0)
        copy.contentOffset = .zero
        copy.isHidden = false
        editor.alpha = 0
        position(animated: false)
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
        copy.isHidden = true
        copy.text = ""
        editor.alpha = 1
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
