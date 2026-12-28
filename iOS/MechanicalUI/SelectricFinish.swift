import UIKit
import CoreText

/// R25：键盘的颜色对照表（浅色 / 深色），视图只从这里取色。
/// `UIColor` 属性随外观自动换色；`CGColor` 要在外观变化时重新解析。
enum KeyboardColor {
    static let enamel = pair(UIColor(rgb: 0xc0b8ac), UIColor(rgb: 0x212427))
    static let edge = pair(UIColor(rgb: 0xd9cdbf), UIColor(rgb: 0x2a2e31))
    /// 候选栏纸条与候选网格。
    static let paper = pair(UIColor(rgb: 0xe1dcd2), UIColor(rgb: 0x14171a))
    static let ink = inkAt(1)
    static let preeditInk = inkAt(0.75)
    static let disabledInk = inkAt(0.65)
    static let highlight = pair(UIColor(rgb: 0x192932).withAlphaComponent(0.11), UIColor(rgb: 0xf3ebdc).withAlphaComponent(0.14))
    static let lip = pair(UIColor(red: 1, green: 0.98, blue: 0.91, alpha: 0.62), UIColor(rgb: 0x6b7175).withAlphaComponent(0.35))
    static let shade = pair(UIColor(red: 0.23, green: 0.16, blue: 0.09, alpha: 1), .black)
    static let letterLegend = pair(UIColor(rgb: 0x19292e), UIColor(rgb: 0xf3ebdc))
    static let functionLegend = pair(UIColor(rgb: 0xf7f3eb), UIColor(rgb: 0xf3ebdc))
    /// 空格键上的语言名：比字母铭文淡，键面上仍 ≥ 4.5:1。
    static let spaceLegend = pair(UIColor(rgb: 0x3a464b), UIColor(rgb: 0xbfbab0))
    /// 字母键右上角的长按提示：比字母淡，键面上仍 ≥ 3:1。
    static let hintLegend = pair(UIColor(rgb: 0x55646b), UIColor(rgb: 0xa9a59c))
    static let latchOn = UIColor(rgb: 0xff833d)
    static let latchOff = pair(UIColor(rgb: 0x172832), UIColor(rgb: 0x0e161c))
    static let previewPlate = pair(UIColor(rgb: 0xefe9dc), UIColor(rgb: 0x5a6166))
    static let previewInk = pair(UIColor(rgb: 0x1b2a33), UIColor(rgb: 0xf3ebdc))
    static let previewBorder = pair(UIColor(rgb: 0x2a3038).withAlphaComponent(0.35), UIColor.black.withAlphaComponent(0.45))

    private static func inkAt(_ alpha: CGFloat) -> UIColor {
        pair(UIColor(rgb: 0x192932).withAlphaComponent(alpha), UIColor(rgb: 0xf3ebdc).withAlphaComponent(alpha))
    }
    private static func pair(_ light: UIColor, _ dark: UIColor) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? dark : light }
    }
}

/// The fixed sockets, cast shadows and formed badge share one Cycles pass.
final class SelectricChassisView: UIView {
    static let dockRadius: CGFloat = 27
    static let topCorners: CACornerMask = [.layerMinXMinYCorner, .layerMaxXMinYCorner]

    // Feather the ends of the metal into the lighter ivory rim, outside the
    // switch openings and candidate strip. The app has a continuous lower deck.
    func finishEdges(at height: CGFloat, extendsBelowKeys: Bool) {
        guard height > 0 else { return }
        let edge = KeyboardColor.edge.resolvedColor(with: traitCollection)
        let bottom = extendsBelowKeys ? edge.withAlphaComponent(0) : edge
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rim.frame = CGRect(x: 0, y: 0, width: bounds.width, height: height)
        well.frame = CGRect(x: 0, y: 0, width: bounds.width, height: height * 38 / 324)
        rim.colors = [edge.cgColor, edge.withAlphaComponent(0).cgColor,
                      edge.withAlphaComponent(0).cgColor, bottom.cgColor]
        rim.locations = [0, NSNumber(value: 4.5 / 324),
                         NSNumber(value: 314.0 / 324), 1]
        CATransaction.commit()
    }

    private var housingImage: UIImage?
    private let rim = CAGradientLayer()
    private let well = SelectricCandidateWell()
    private var keybedLayout: SelectricLayout.Keybed?
    private var barHeight: CGFloat = 0
    private var castingHeight: CGFloat = 0
    var coversDividers: Bool {
        get { well.coversDividers }
        set { well.coversDividers = newValue }
    }

    private var contentsCache: [Int: CGImage] = [:]
    private var displayedSecondRow = 9
    private var lastLayoutSize: CGSize = .zero
    private var bedSize: CGSize = .zero

    func setGeometry(_ metrics: SelectricLayout, keybed: SelectricLayout.Keybed) {
        let geometryChanged = barHeight != metrics.bar.height || castingHeight != metrics.casting.height
            || bedSize != metrics.bed.size || keybedLayout?.usesVerticalBands != keybed.usesVerticalBands
            || keybedLayout?.showsBadge != keybed.showsBadge
        let secondChanged = keybedLayout?.secondRowCount != keybed.secondRowCount
        keybedLayout = keybed
        barHeight = metrics.bar.height
        castingHeight = metrics.casting.height
        bedSize = metrics.bed.size
        if geometryChanged { contentsCache.removeAll(); setNeedsLayout() }
        if geometryChanged || secondChanged || layer.contents == nil { updateHousingContents(force: true) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateHousingContents()
    }

    private func updateHousingContents(force: Bool = false) {
        guard let image = housingImage, let kb = keybedLayout,
              bounds.width > 0, bounds.height > 0 else { return }
        let second = kb.secondRowCount
        var rebuilt = false
        if contentsCache.isEmpty || lastLayoutSize != bounds.size {
            lastLayoutSize = bounds.size
            contentsCache[9] = housingBitmap(secondRowCount: 9, image: image)?.cgImage ?? image.cgImage
            contentsCache[10] = housingBitmap(secondRowCount: 10, image: image)?.cgImage ?? image.cgImage
            rebuilt = true
        }
        if (force || rebuilt || displayedSecondRow != second || layer.contents == nil), let cg = contentsCache[second] {
            displayedSecondRow = second
            layer.contentsGravity = .resize
            layer.contentsScale = window?.screen.scale ?? UIScreen.main.scale
            layer.contents = cg
        }
    }

    private func housingBitmap(secondRowCount: Int, image: UIImage) -> UIImage? {
        let bed = SelectricLayout.Keybed(size: bedSize, sideKey: sideKey, secondRowCount: secondRowCount)
        guard secondRowCount == 10 || bed.usesVerticalBands else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = window?.screen.scale ?? UIScreen.main.scale
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: bounds.size, format: format).image { [self] ctx in
            drawHousingBands(image, bed, into: ctx.cgContext)
        }
    }

    private func drawHousingBands(_ image: UIImage, _ kb: SelectricLayout.Keybed, into context: CGContext) {
        let bands = housingBands(kb)
        context.interpolationQuality = .high
        for band in bands {
            if let cross = band.cross {
                drawCrossFade(image, context, band.s0, band.s1, cross.s0, cross.s1, band.d0, band.d1)
            } else {
                drawBand(image, context, band.s0, band.s1, band.d0, band.d1)
            }
            if band.badgePatch { drawBadgePatch(image, context, band.d0, band.d1) }
        }
    }

    private func drawBand(_ image: UIImage, _ context: CGContext, _ s0: CGFloat, _ s1: CGFloat,
                          _ d0: CGFloat, _ d1: CGFloat, overlap: CGFloat = 0.4) {
        guard s1 > s0, d1 > d0 else { return }
        let a = (d1 - d0) / (s1 - s0), b = d0 - a * s0
        let target = CGRect(x: 0, y: b, width: bounds.width, height: a * 420)
        let top = max(0, d0 - overlap), bottom = min(bounds.height, d1 + overlap)
        guard bottom > top else { return }
        context.saveGState()
        context.clip(to: CGRect(x: -1, y: top, width: bounds.width + 2, height: bottom - top))
        image.draw(in: target)
        context.restoreGState()
    }

    // Cross-fade strip B over strip A across the whole gap with an alpha ramp from
    // 0 to 1. A starts at a0 and B ends at b1, matching the adjacent bands' tones.
    private func drawCrossFade(_ image: UIImage, _ context: CGContext, _ a0: CGFloat, _ a1: CGFloat,
                               _ b0: CGFloat, _ b1: CGFloat, _ d0: CGFloat, _ d1: CGFloat) {
        guard d1 > d0 else { return }
        context.saveGState()
        context.clip(to: CGRect(x: 0, y: d0, width: bounds.width, height: d1 - d0))
        drawBand(image, context, a0, a1, d0, d1, overlap: 0)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        drawBand(image, context, b0, b1, d0, d1, overlap: 0)
        context.setBlendMode(.destinationIn)
        let colors = [UIColor.black.withAlphaComponent(0).cgColor, UIColor.black.cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: d0), end: CGPoint(x: 0, y: d1), options: [])
        }
        context.endTransparencyLayer()
        context.restoreGState()
    }

    // Badge drawn at its original sy scale in a small source patch; only the outer
    // margin (outside the badge box) is feathered into the cross-faded background.
    private func drawBadgePatch(_ image: UIImage, _ context: CGContext, _ d0: CGFloat, _ d1: CGFloat) {
        let sx = bounds.width / 390, sy = barHeight / 38
        let srcX: CGFloat = 164.35, srcY: CGFloat = 99.0, srcW: CGFloat = 61.0, srcH: CGFloat = 10.5
        let w = srcW * sx, h = srcH * sy
        guard h <= d1 - d0 + 0.001 else { return }
        let x = srcX * sx, y = (d0 + d1 - h) / 2
        let patch = CGRect(x: x, y: y, width: w, height: h)
        let target = CGRect(x: x - srcX * sx, y: y - srcY * sy, width: 390 * sx, height: 420 * sy)
        context.saveGState()
        context.clip(to: patch)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        image.draw(in: target)
        context.setBlendMode(.destinationIn)
        let fx = 3.5 * sx, fy = 0.45 * sy
        fadeMask(context, from: CGPoint(x: x, y: 0), to: CGPoint(x: x + fx, y: 0), ascending: true,
                 clip: CGRect(x: x, y: y, width: fx, height: h))
        fadeMask(context, from: CGPoint(x: x + w - fx, y: 0), to: CGPoint(x: x + w, y: 0), ascending: false,
                 clip: CGRect(x: x + w - fx, y: y, width: fx, height: h))
        fadeMask(context, from: CGPoint(x: 0, y: y), to: CGPoint(x: 0, y: y + fy), ascending: true,
                 clip: CGRect(x: x, y: y, width: w, height: fy))
        fadeMask(context, from: CGPoint(x: 0, y: y + h - fy), to: CGPoint(x: 0, y: y + h), ascending: false,
                 clip: CGRect(x: x, y: y + h - fy, width: w, height: fy))
        context.endTransparencyLayer()
        context.restoreGState()
    }

    private func fadeMask(_ context: CGContext, from: CGPoint, to: CGPoint, ascending: Bool, clip: CGRect) {
        let colors = [UIColor.black.withAlphaComponent(ascending ? 0 : 1).cgColor,
                      UIColor.black.withAlphaComponent(ascending ? 1 : 0).cgColor] as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) else { return }
        context.saveGState()
        context.clip(to: clip)
        context.drawLinearGradient(gradient, start: from, end: to, options: [])
        context.restoreGState()
    }

    private struct HousingBand {
        let s0, s1, d0, d1: CGFloat
        var cross: (s0: CGFloat, s1: CGFloat)? = nil
        var badgePatch = false
    }

    // Source bands are in 390x420 reference points (the 1170x1260 render at 3x).
    // Caps holding bore corners and rims keep their sy scale; only straight bore
    // walls and plain enamel strips stretch, so adjacent bands meet continuously.
    private func housingBands(_ kb: SelectricLayout.Keybed) -> [HousingBand] {
        let sy = barHeight / 38
        var segs: [HousingBand] = []
        func add(_ s0: CGFloat, _ s1: CGFloat, _ d0: CGFloat, _ d1: CGFloat) {
            if s1 > s0 + 0.001, d1 > d0 + 0.001 { segs.append(HousingBand(s0: s0, s1: s1, d0: d0, d1: d1)) }
        }
        add(0, 38, 0, barHeight)
        let bayBottom = barHeight + kb.bay.height
        add(38, 44, barHeight, barHeight + 6 * sy)
        add(44, 88, barHeight + 6 * sy, bayBottom - 6 * sy)
        add(88, 94, bayBottom - 6 * sy, bayBottom)
        let rowStart = [0, 10, 19, 28]
        let row0TopCut = barHeight + kb.keys[0].minY - 1.6 * sy
        if row0TopCut > bayBottom + 0.001 {
            // Clean enamel strips cross-faded across the whole gap. Source 94 and
            // 113.05 meet the bay bottom cap and row-0 top cap without a tone step.
            segs.append(HousingBand(s0: 95.2, s1: 96.9, d0: bayBottom, d1: row0TopCut,
                                    cross: (s0: 111.6, s1: 112.95), badgePatch: kb.showsBadge))
        }
        for r in 0..<4 {
            // 10 键页第二排借第一排的带（源 y 114.65 起），第二排也有 10 个插座。
            let srcRow = r == 1 && kb.secondRowCount == 10 ? 0 : r
            let ftSrc = 114.65 + CGFloat(srcRow) * 51, fbSrc = ftSrc + 43.9
            let key = kb.keys[rowStart[r]]
            let ftDst = barHeight + key.minY, fbDst = barHeight + key.maxY
            add(ftSrc - 1.6, ftSrc + 8, ftDst - 1.6 * sy, ftDst + 8 * sy)
            add(ftSrc + 8, fbSrc - 8, ftDst + 8 * sy, fbDst - 8 * sy)
            add(fbSrc - 8, fbSrc + 2.8, fbDst - 8 * sy, fbDst + 2.8 * sy)
            if r < 3 {
                let nextFtDst = barHeight + kb.keys[rowStart[r + 1]].minY
                // 带间 2.7 源点是纯搪瓷直条；借来的带间也用它，不带进相邻排的插座影。
                add(fbSrc + 2.8, fbSrc + 5.5, fbDst + 2.8 * sy, nextFtDst - 1.6 * sy)
            }
        }
        add(314.35, 420, barHeight + kb.keys[31].maxY + 2.8 * sy, castingHeight)
        return segs
    }

    /// 当前持有的机壳图及其外观。换外观时旧图随赋值释放。
    private(set) var housingURL: URL?
    private var sideKey = SelectricSideKey.globe
    private var isDark = false

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        let dark = traitCollection.userInterfaceStyle == .dark
        guard dark != isDark else { return }
        isDark = dark
        setHousing(sideKey)
        well.setNeedsDisplay()
        superview?.setNeedsLayout() // 金属边的图层色在 finishEdges 里重取
    }

    func setHousing(_ sideKey: SelectricSideKey) {
        self.sideKey = sideKey
        let name = sideKey == .hidden ? "housing-wide" : "housing"
        housingURL = TypewriterSkin.artwork(name, extension: "png", dark: isDark)
        housingImage = housingURL.flatMap { UIImage(contentsOfFile: $0.path) }
        contentsCache.removeAll()
        assert(housingImage != nil, "Missing Selectric housing " + name)
        updateHousingContents(force: true)
    }

    init() {
        super.init(frame: .zero)
        setHousing(.globe)
        isOpaque = true
        backgroundColor = KeyboardColor.enamel
        layer.addSublayer(rim)
        addSubview(well)
        accessibilityElementsHidden = true
    }

    required init?(coder: NSCoder) { fatalError() }
}

private final class SelectricCandidateWell: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError() }

    var coversDividers = false { didSet { if oldValue != coversDividers { setNeedsDisplay() } } }

    // Match the aperture in the 1170 × 1260 housing pass. Draw the recess
    // below the labels and only when the size changes, never per keystroke.
    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), bounds.width > 0, bounds.height > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.scaleBy(x: bounds.width / 390, y: bounds.height / 38)
        // 纸色一直盖住四个方格，齿轮图标由候选栏画在上面。
        KeyboardColor.paper.setFill()
        context.fill(CGRect(x: 21, y: 9, width: 20, height: 20))
        if coversDividers {
            // Paint the strip's paper over its two printed slot dividers, under the shade.
            for x in [154, 257] as [CGFloat] { context.fill(CGRect(x: x - 2, y: 9, width: 4, height: 20)) }
        }
        let aperture = CGRect(x: 12.7, y: 4.5, width: 364.6, height: 29)
        let edge = UIBezierPath(roundedRect: aperture, cornerRadius: 6)
        let outside = UIBezierPath(rect: aperture.insetBy(dx: -12, dy: -12))
        outside.append(edge)
        outside.usesEvenOddFillRule = true

        // A narrow illuminated lower lip and an occluded upper wall.
        KeyboardColor.lip.setStroke()
        context.saveGState()
        context.translateBy(x: 0, y: 0.52)
        edge.lineWidth = 0.72
        edge.stroke()
        context.restoreGState()
        edge.addClip()
        let shade = KeyboardColor.shade.resolvedColor(with: traitCollection)
        shade.setFill()
        context.setShadow(offset: CGSize(width: 0, height: 2.1), blur: 3.5,
                          color: shade.withAlphaComponent(0.43).cgColor)
        outside.fill()
        context.setShadow(offset: CGSize(width: 0, height: 0.65), blur: 0.9,
                          color: shade.withAlphaComponent(0.36).cgColor)
        outside.fill()
    }
}

final class SelectricKeycapView: UIView {
    private enum Shape: String {
        case ivory, home, shift, mode, globe, space
        case enter = "return"
        case wideSpace = "space-wide"

        init(slot: Int) {
            switch slot {
            case 13, 16: self = .home
            case 19, 27: self = .shift
            case 28: self = .mode
            case 29: self = .globe
            case 30: self = .space
            case 31: self = .enter
            default: self = .ivory
            }
        }

        func frames(dark: Bool = false) -> [UIImage] {
            guard let url = TypewriterSkin.artwork("key-" + rawValue, extension: "png", dark: dark),
                  let strip = UIImage(contentsOfFile: url.path)?.cgImage,
                  strip.height.isMultiple(of: 10) else {
                assertionFailure("Missing Selectric key strip " + rawValue)
                return []
            }
            let h = strip.height / 10
            return (0..<10).compactMap { frame in
                guard let image = strip.cropping(to: CGRect(x: 0, y: h * frame, width: strip.width, height: h)) else {
                    return nil
                }
                return UIImage(cgImage: image, scale: 3, orientation: .up)
            }
        }
    }

    static func keybed() -> [SelectricKeycapView] {
        var cache: [Shape: [UIImage]] = [:]
        return (0..<SelectricLayout.Keybed.slotCount).map { index in
            let shape = Shape(slot: index)
            if cache[shape] == nil { cache[shape] = shape.frames() }
            return SelectricKeycapView(shape: shape, frames: cache[shape] ?? [])
        }
    }

    /// 换外观：整套键帽换图，旧的一套随赋值释放。
    static func reload(_ caps: [SelectricKeycapView], dark: Bool) {
        var cache: [Shape: [UIImage]] = [:]
        for cap in caps {
            if cache[cap.shape] == nil { cache[cap.shape] = cap.shape.frames(dark: dark) }
            cap.show(cache[cap.shape] ?? [])
        }
    }

    private var shape: Shape
    private(set) var frames: [UIImage]

    func setSpaceWidth(wide: Bool, dark: Bool) {
        shape = wide ? .wideSpace : .space
        show(shape.frames(dark: dark))
    }

    private func show(_ new: [UIImage]) {
        frames = new
        frameIndex = -1
        setNeedsLayout()
        updateTravel()
    }
    private let lower = UIImageView()
    private let upper = UIImageView()
    private let label = UILabel()
    private let hint = UILabel()
    private let icon = UIImageView()
    private let latch = CALayer()
    private var latched = false
    private var opticalKey: String?
    private var opticalPointSize: CGFloat = 0
    private var opticalShift: CGFloat = 0

    func setLatch(_ active: Bool) {
        latched = active
        colorLatch()
        updateTravel()
    }

    private func colorLatch() {
        let color = latched ? KeyboardColor.latchOn : KeyboardColor.latchOff
        latch.backgroundColor = color.resolvedColor(with: traitCollection).cgColor
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previous) { colorLatch() }
    }
    private var currentDepth: CGFloat = 0
    private(set) var frameIndex = -1

    private init(shape: Shape, frames: [UIImage]) {
        self.shape = shape
        self.frames = frames
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        for view in [lower, upper, label, hint, icon] { addSubview(view) }
        hint.accessibilityIdentifier = "key.hint"
        hint.textAlignment = .right
        hint.textColor = KeyboardColor.hintLegend
        label.textAlignment = .center
        let lightCap = shape == .ivory || shape == .home
        label.textColor = lightCap ? KeyboardColor.letterLegend : KeyboardColor.functionLegend
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.5
        label.lineBreakMode = .byClipping
        label.baselineAdjustment = .alignCenters
        icon.tintColor = label.textColor
        icon.contentMode = .scaleAspectFit
        latch.isHidden = true
        latch.cornerRadius = 1.6
        latch.bounds.size = CGSize(width: 3.2, height: 3.2)
        layer.addSublayer(latch)
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(id: String, legend: String, hint: String? = nil) {
        self.hint.text = hint
        latch.isHidden = id != FunctionKeyID.shift
        let symbol: String?
        switch id {
        case FunctionKeyID.shift: symbol = legend == "⇪" ? "capslock.fill" : "shift"
        case FunctionKeyID.delete: symbol = "delete.left"
        case FunctionKeyID.nextKeyboard, FunctionKeyID.language: symbol = "globe"
        case FunctionKeyID.return: symbol = legend == "⏎" ? "return" : nil
        default: symbol = nil
        }
        icon.image = symbol.flatMap { UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(weight: .medium)) }
        label.text = symbol == nil ? legend : nil
        if id == FunctionKeyID.space { label.textColor = KeyboardColor.spaceLegend }
        opticalKey = nil
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !bounds.isEmpty else { return }
        let side = min(bounds.width, bounds.height)
        let gutter = (frames.first?.size.width ?? 34.3) - 2
        lower.frame = bounds.insetBy(dx: -bounds.width / gutter, dy: -2.05 * bounds.height / 43.9)
        upper.frame = lower.frame
        let multi = (label.text?.count ?? 0) > 1
        let size = min(23, side * 0.46, bounds.height * 0.34)
        if shape == .space || shape == .wideSpace {
            // 语言名比字母小、淡，和其他多字铭文同一字族（R26.2）。
            label.font = .systemFont(ofSize: min(14, size * 0.8), weight: .medium)
        } else if multi, let text = label.text {
            let candidate = min(16, size * 1.1)
            let baseFont = UIFont.systemFont(ofSize: candidate, weight: .medium)
            let measured = NSAttributedString(string: text, attributes: [.font: baseFont]).size().width
            let fitted = measured > 0 ? candidate * (0.68 * bounds.width) / measured : candidate
            label.font = .systemFont(ofSize: max(7, min(candidate, fitted)), weight: .medium)
        } else {
            label.font = UIFont(name: "HelveticaNeue-Medium", size: size) ?? .systemFont(ofSize: size, weight: .medium)
        }
        label.bounds.size = CGSize(width: max(1, bounds.width * (multi ? 0.88 : 0.8)), height: bounds.height)
        // 全角及半角标点的字墨在字宽里偏左/偏右：按 CTLine 实测字墨与 textRect 把视觉中心移回键心。
        if let text = label.text, text.count == 1, let ch = text.first,
           !ch.isLetter, !ch.isNumber {
            if opticalKey != text || opticalPointSize != label.font.pointSize {
                opticalKey = text
                opticalPointSize = label.font.pointSize
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: label.font]))
                let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
                let textRect = label.textRect(forBounds: CGRect(origin: .zero, size: label.bounds.size), limitedToNumberOfLines: 1)
                opticalShift = label.bounds.midX - textRect.minX - ink.midX
            }
            label.transform = CGAffineTransform(translationX: opticalShift, y: 0)
        } else {
            label.transform = .identity
        }
        hint.font = .systemFont(ofSize: min(12, side * 0.27), weight: .medium)
        hint.bounds.size = CGSize(width: bounds.width * 0.4, height: hint.font.lineHeight)
        let iconSize = min(26, side * 0.49)
        icon.bounds.size = CGSize(width: min(bounds.width - 9, iconSize * 1.32), height: iconSize)
        updateTravel()
    }

    func press(_ depth: CGFloat) {
        guard depth != currentDepth else { return }
        currentDepth = depth
        updateTravel()
    }

    private func updateTravel() {
        guard frames.count == 10 else { return }
        let depth = max(currentDepth, latched && !latch.isHidden ? 0.65 : -0.065)
        let phase = min(9, max(0, 1 + (depth < 0 ? depth / 0.065 : depth * 8)))
        let i = Int(phase)
        if frameIndex != i {
            lower.image = frames[i]
            upper.image = frames[min(9, i + 1)]
            frameIndex = i
        }
        upper.alpha = phase - CGFloat(i)
        // Project the pitched stem and the height of the inlay into camera space.
        let travel = (0.55 + 1.36 * depth) * bounds.height / 43.9
        label.center = CGPoint(x: bounds.midX, y: bounds.midY + travel)
        hint.center = CGPoint(x: bounds.width * 0.69, y: bounds.height * 0.20 + travel)
        icon.center = label.center
        if !latch.isHidden {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            latch.position = CGPoint(x: 0.214 * bounds.width, y: bounds.height * 0.25 + travel)
            CATransaction.commit()
        }
    }
}
