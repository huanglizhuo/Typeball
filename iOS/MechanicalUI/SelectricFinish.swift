import UIKit
import CoreText
import ImageIO

/// R25：键盘的颜色对照表（浅色 / 深色），视图只从这里取色。
/// `UIColor` 属性随外观自动换色；`CGColor` 要在外观变化时重新解析。
enum KeyboardColor {
    static let enamel = pair(UIColor(rgb: 0xc0b8ac), UIColor(rgb: 0x212427))
    static let edge = pair(UIColor(rgb: 0xd9cdbf), UIColor(rgb: 0x2a2e31))
    /// 候选栏纸条与候选网格。
    static let paper = pair(UIColor(rgb: 0xe1dcd2), UIColor(rgb: 0x14171a))
    static let ink = inkAt(1)
    static let preeditInk = inkAt(222.0 / 255.0)
    static let disabledInk = inkAt(0.65)
    static let undoInk = inkAt(204.0 / 255.0)
    static let undoChip = inkAt(23.0 / 255.0)
    static let highlight = pair(UIColor(rgb: 0x192932).withAlphaComponent(0.11), UIColor(rgb: 0xf3ebdc).withAlphaComponent(0.14))
    /// R59 首选候选的浅底与候选栏里的分隔线。
    static let pill = pair(UIColor(rgb: 0x192932).withAlphaComponent(0.09), UIColor(rgb: 0xf3ebdc).withAlphaComponent(0.12))
    static let hairline = pair(UIColor(rgb: 0x192932).withAlphaComponent(0.16), UIColor(rgb: 0xf3ebdc).withAlphaComponent(0.13))
    static let lip = pair(UIColor(red: 1, green: 0.98, blue: 0.91, alpha: 0.62), UIColor(rgb: 0x6b7175).withAlphaComponent(0.35))
    static let shade = pair(UIColor(red: 0.23, green: 0.16, blue: 0.09, alpha: 1), .black)
    static let letterLegend = pair(UIColor(rgb: 0x19292e), UIColor(rgb: 0xf3ebdc))
    static let functionLegend = pair(UIColor(rgb: 0xf7f3eb), UIColor(rgb: 0xf3ebdc))
    /// 粘贴按钮：与键盘右侧机械海军蓝功能键（⌫ / 重输）一致。
    static let pasteKey = pair(UIColor(rgb: 0x324c63), UIColor(rgb: 0x283d50))
    /// 空格键上的语言名：比字母铭文淡，键面上仍 ≥ 4.5:1。
    static let spaceLegend = pair(UIColor(rgb: 0x3a464b), UIColor(rgb: 0xd8d2c6))
    /// 字母键右上角的长按提示：比字母淡，键面上仍 ≥ 4.5:1。
    static let hintLegend = pair(UIColor(rgb: 0x465359), UIColor(rgb: 0xd8d2c6))
    static let latchOn = UIColor(rgb: 0xff833d)
    /// R63 删除模式的玻璃窗。
    static let eraseGlass = UIColor(rgb: 0xd63428)
    static let latchOff = pair(UIColor(rgb: 0x172832), UIColor(rgb: 0x0e161c))
    static let previewInk = pair(UIColor(rgb: 0x1b2a33), UIColor(rgb: 0xf3ebdc))
    /// R69.6 预览板九宫格字母下方的小字整组。
    static let previewGroupInk = pair(UIColor(rgb: 0x1b2a33).withAlphaComponent(0.64), UIColor(rgb: 0xf3ebdc).withAlphaComponent(0.64))

    private static func inkAt(_ alpha: CGFloat) -> UIColor {
        pair(UIColor(rgb: 0x192932).withAlphaComponent(alpha), UIColor(rgb: 0xf3ebdc).withAlphaComponent(alpha))
    }
    private static func pair(_ light: UIColor, _ dark: UIColor) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? dark : light }
    }
}

/// Corner radii in pt of the bay opening, shared by the housing and the glass pane.
func openingCornerX(_ bay: CGRect, compactLandscape: Bool) -> CGFloat {
    compactLandscape ? 9.3 * bay.height / 56 : 9.3 * bay.width / 368
}

/// Source corner radius 9.3: its first 6 points scale with the bar, the rest with the bore wall.
/// R49 横屏圆角横竖同一个比例（按开口高）。
func openingCornerY(_ bay: CGRect, barHeight: CGFloat, compactLandscape: Bool) -> CGFloat {
    let sy = barHeight / 38
    return compactLandscape ? 9.3 * bay.height / 56 : 6 * sy + 3.3 * (bay.height - 12 * sy) / 44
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
        let compact = keybedLayout?.compactLandscape == true
        well.isHidden = compact
        well.frame = CGRect(x: 0, y: 0, width: bounds.width, height: barHeight > 0 ? barHeight : height * 38 / 324)
        rim.colors = [edge.cgColor, edge.withAlphaComponent(0).cgColor,
                      edge.withAlphaComponent(0).cgColor, bottom.cgColor]
        rim.locations = [0, NSNumber(value: 4.5 / 324),
                         NSNumber(value: 314.0 / 324), 1]
        CATransaction.commit()
    }

    private let rim = CAGradientLayer()
    private let well = SelectricCandidateWell()
    private var keybedLayout: SelectricLayout.Keybed?
    private var barHeight: CGFloat = 0
    private var castingHeight: CGFloat = 0
    private var bedTop: CGFloat = 0
    private var housingContents: CGImage?
    private var lastBakedSize: CGSize = .zero
    private var lastBakedScale: CGFloat = 0
    private var bedSize: CGSize = .zero

    /// 系统底座：只露出候选条、球窗和铭牌，其余让出给系统底色。
    var openingsOnly = false {
        didSet {
            guard oldValue != openingsOnly else { return }
            isOpaque = !openingsOnly
            housingContents = nil
            updateMask()
            setNeedsLayout()
        }
    }
    private let openings = CAShapeLayer()

    /// 390 × 38 设计坐标。纸条位置变化时，机身贴图、开口和内阴影一起调整。
    var candidatePaper = SelectricLayout.artworkCandidatePaper {
        didSet {
            guard oldValue != candidatePaper else { return }
            well.paper = candidatePaper
            housingContents = nil
            setNeedsLayout()
        }
    }

    private func updateMask() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard openingsOnly, let kb = keybedLayout else {
            layer.mask = nil
            return
        }
        let path = CGMutablePath()
        func add(_ rect: CGRect, _ rx: CGFloat, _ ry: CGFloat) {
            guard !rect.isEmpty else { return }
            path.addRoundedRect(in: rect, cornerWidth: min(rx, rect.width / 2), cornerHeight: min(ry, rect.height / 2))
        }
        if kb.compactLandscape {
            add(kb.candidateSlot.offsetBy(dx: 0, dy: bedTop), 6.7, 6.7)
        } else {
            let sx = bounds.width / 390, sy = barHeight / 38
            // Scale the corner with the paper band in the housing.
            add(candidatePaper.applying(CGAffineTransform(scaleX: sx, y: sy)), 6 * sx,
                6 * candidatePaper.height / SelectricLayout.artworkCandidatePaper.height * sy)
        }
        add(kb.bay.offsetBy(dx: 0, dy: bedTop),
            openingCornerX(kb.bay, compactLandscape: kb.compactLandscape),
            openingCornerY(kb.bay, barHeight: barHeight, compactLandscape: kb.compactLandscape))
        if let plate = kb.nameplate {
            let radius = plate.height * 3 / 29 // 铭牌图的圆角约 3 px（高 29 px）
            add(plate.offsetBy(dx: 0, dy: bedTop), radius, radius)
        }
        openings.frame = bounds
        openings.path = path
        layer.mask = openings
    }

    func setGeometry(_ metrics: SelectricLayout, keybed: SelectricLayout.Keybed) {
        let geometryChanged = barHeight != metrics.bar.height || castingHeight != metrics.casting.height
            || bedSize != metrics.bed.size || bedTop != metrics.bed.minY
            || keybedLayout?.bay != keybed.bay
            || keybedLayout?.compactLandscape != keybed.compactLandscape
            || keybedLayout?.trimmed != keybed.trimmed
            || keybedLayout?.nameplate != keybed.nameplate
        keybedLayout = keybed
        barHeight = metrics.bar.height
        castingHeight = metrics.casting.height
        bedSize = metrics.bed.size
        bedTop = metrics.bed.minY
        if geometryChanged { housingContents = nil; setNeedsLayout() }
        if geometryChanged || layer.contents == nil { updateHousingContents(force: true) }
        updateMask()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateHousingContents()
        updateMask()
    }

    private func visibleBitmapSize(for kb: SelectricLayout.Keybed) -> CGSize {
        if openingsOnly {
            let maxY = max(barHeight, bedTop + max(kb.bay.maxY, kb.nameplate?.maxY ?? 0)) + 2
            return CGSize(width: bounds.width, height: min(bounds.height, maxY))
        }
        let hostHeight = superview.map { $0.bounds.height } ?? bounds.height
        let maxY = hostHeight > 0 ? min(bounds.height, hostHeight) : bounds.height
        return CGSize(width: bounds.width, height: maxY)
    }

    private func updateHousingContents(force: Bool = false) {
        guard let kb = keybedLayout, bounds.width > 0, bounds.height > 0 else { return }
        // 跳过键盘扩展在 bodyHeight 激活前那一帧未收缩的 _UIHostedWindow 尺寸（如 375 × 667）。
        if traitCollection.userInterfaceIdiom == .phone && bounds.height > 450 && window != nil { return }
        let targetSize = visibleBitmapSize(for: kb)
        guard targetSize.width > 0, targetSize.height > 0 else { return }
        let scale = window?.screen.scale ?? UIScreen.main.scale
        var rebuilt = false
        if housingContents == nil || lastBakedSize != targetSize || lastBakedScale != scale {
            guard let url = housingURL else { return }
            let needsBody = !openingsOnly || kb.compactLandscape
            let baked: CGImage? = autoreleasepool {
                // 顶部 housing.png 为 1170 × 288（设计坐标 0..96 / 420），宽 > 高，maxPixelSize 直接取目标像素宽。
                let maxPixelSize = min(1170, max(1, Int((targetSize.width * scale).rounded())))
                let sourceOpts: CFDictionary = [
                    kCGImageSourceShouldCache: false,
                    kCGImageSourceShouldCacheImmediately: false
                ] as CFDictionary
                let thumbOpts: CFDictionary = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: false,
                    kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                    kCGImageSourceShouldCache: false,
                    kCGImageSourceShouldCacheImmediately: false
                ] as CFDictionary
                guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOpts),
                      let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts)
                        ?? CGImageSourceCreateImageAtIndex(source, 0, sourceOpts) else {
                    assertionFailure("Missing typewriter housing")
                    return nil
                }
                let topImage = UIImage(cgImage: cg)
                // 默认系统底座竖屏（openingsOnly == true && !compactLandscape）下完全不加载 housing-body.png。
                let bodyImage: UIImage?
                if needsBody, let bodyURL = TypewriterSkin.artwork("housing-body", extension: "png", dark: isDark),
                   let bodySource = CGImageSourceCreateWithURL(bodyURL as CFURL, sourceOpts),
                   let bodyCG = CGImageSourceCreateImageAtIndex(bodySource, 0, sourceOpts) {
                    bodyImage = UIImage(cgImage: bodyCG)
                } else {
                    bodyImage = nil
                }
                return housingBitmap(kb, topImage: topImage, bodyImage: bodyImage, size: targetSize, scale: scale).cgImage
            }
            guard let baked else { return }
            lastBakedSize = targetSize
            lastBakedScale = scale
            housingContents = baked
            rebuilt = true
        }
        if force || rebuilt || layer.contents == nil, let cg = housingContents {
            // UIKit's CALayer is non-flipped: .bottomLeft anchors the bitmap at visual y = 0 (top).
            layer.contentsGravity = .bottomLeft
            layer.contentsScale = scale
            layer.contents = cg
        }
    }

    private func housingBitmap(_ bed: SelectricLayout.Keybed, topImage: UIImage, bodyImage: UIImage?,
                               size: CGSize, scale: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { [self] ctx in
            let context = ctx.cgContext
            context.interpolationQuality = .high
            if bed.compactLandscape {
                // R49 素机身：从 housing-body.png（94..420 / 420）中取 337..413 铺满。
                if let cg = bodyImage?.cgImage {
                    let sy0 = Int(Double(cg.height) * (337.0 - 94.0) / 326.0)
                    let sy1 = Int(Double(cg.height) * (413.0 - 94.0) / 326.0)
                    if let plain = cg.cropping(to: CGRect(x: 0, y: sy0, width: cg.width, height: max(1, sy1 - sy0))) {
                        UIImage(cgImage: plain).draw(in: bounds)
                    }
                }
                drawLandscapeRow(topImage, bed, into: context)
            } else {
                drawBands(topImage, bodyImage: bodyImage, bed, into: context)
                if bed.trimmed { drawTrimmedBay(topImage, bed, into: context) }
                if let plate = bed.nameplate {
                    // R61 深浅色共用一张；仅在需要绘制时按需解码，用完即释放。
                    autoreleasepool {
                        let opts: CFDictionary = [
                            kCGImageSourceShouldCache: false,
                            kCGImageSourceShouldCacheImmediately: false
                        ] as CFDictionary
                        guard let url = TypewriterSkin.artwork("nameplate", extension: "png"),
                              let source = CGImageSourceCreateWithURL(url as CFURL, opts),
                              let cg = CGImageSourceCreateImageAtIndex(source, 0, opts) else { return }
                        UIImage(cgImage: cg).draw(in: plate.offsetBy(dx: 0, dy: bedTop))
                    }
                }
            }
        }
    }

    /// R50: repaint the recess inside the shorter opening centred on the ball (38 + 29.94).
    private func drawTrimmedBay(_ image: UIImage, _ kb: SelectricLayout.Keybed, into context: CGContext) {
        guard let cg = image.cgImage else { return }
        let recess = kb.bay.offsetBy(dx: 0, dy: bedTop)
        let rx = openingCornerX(kb.bay, compactLandscape: false)
        let ry = openingCornerY(kb.bay, barHeight: barHeight, compactLandscape: false)
        let path = CGPath(roundedRect: recess, cornerWidth: min(rx, recess.width / 2),
                          cornerHeight: min(ry, recess.height / 2), transform: nil)
        let half = 56 * SelectricLayout.Keybed.trimmedBay / 2
        // 顶部 housing.png 对应设计坐标 0..96。
        let unit = CGFloat(cg.height) / 96
        let sx = Int(CGFloat(cg.width) * 11 / 390)
        let sw = max(1, Int(CGFloat(cg.width) * 368 / 390))
        let sy = Int((38 + 29.94 - half) * unit)
        let sh = max(1, Int(2 * half * unit))
        context.saveGState()
        context.addPath(path)
        context.clip()
        if let crop = cg.cropping(to: CGRect(x: sx, y: sy, width: sw, height: sh)) {
            UIImage(cgImage: crop).draw(in: recess)
        }
        let colors = [UIColor.black.withAlphaComponent(0xB0 / 255.0).cgColor, UIColor.clear.cgColor] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            context.drawLinearGradient(grad, start: CGPoint(x: 0, y: recess.minY),
                                       end: CGPoint(x: 0, y: recess.minY + 7), options: [])
        }
        context.restoreGState()
    }

    /// R49 横屏并排的一行：左边候选条凹槽，右边机芯开口。
    /// R64 开口比 368:56 宽：源图两端各 80（立柱、滚轮）按高等比，中段横向拉伸。
    private func drawLandscapeRow(_ image: UIImage, _ kb: SelectricLayout.Keybed, into context: CGContext) {
        let top = bedTop
        let shade = KeyboardColor.shade.resolvedColor(with: traitCollection)
        let lip = KeyboardColor.lip.resolvedColor(with: traitCollection)
        let paperColor = KeyboardColor.paper.resolvedColor(with: traitCollection)
        func recess(_ rect: CGRect, radius: CGFloat) -> CGRect {
            let r = rect.offsetBy(dx: 0, dy: top)
            let outer = CGRect(x: r.minX - 0.7, y: r.minY - 1, width: r.width + 1.4, height: r.height + 2)
            shade.withAlphaComponent(0.36).setFill()
            UIBezierPath(roundedRect: outer, cornerRadius: radius + 1).fill()
            let lower = CGRect(x: r.minX, y: r.minY + 1, width: r.width + 0.3, height: r.height + 0.4)
            lip.setFill()
            UIBezierPath(roundedRect: lower, cornerRadius: radius).fill()
            return r
        }
        let paperRect = recess(kb.candidateSlot, radius: 6.7)
        paperColor.setFill()
        UIBezierPath(roundedRect: paperRect, cornerRadius: 6.7).fill()
        let corner = openingCornerY(kb.bay, barHeight: barHeight, compactLandscape: true)
        let opening = recess(kb.bay, radius: corner)
        context.saveGState()
        context.addPath(UIBezierPath(roundedRect: opening, cornerRadius: corner).cgPath)
        context.clip()
        // 段界落在整设备像素上；每段画顶部 housing.png（设计高 96）再裁，接缝两侧取样连续。
        let pixel = context.ctm.a
        let k = opening.height / 56
        let xa = ((opening.minX + 80 * k) * pixel).rounded() / pixel
        let xb = ((opening.maxX - 80 * k) * pixel).rounded() / pixel
        let src: [CGFloat] = [11, 91, 299, 379]
        let dst = [opening.minX, xa, xb, opening.maxX]
        for i in 0..<3 {
            let a = (dst[i + 1] - dst[i]) / (src[i + 1] - src[i])
            context.saveGState()
            context.clip(to: CGRect(x: dst[i], y: opening.minY, width: dst[i + 1] - dst[i], height: opening.height))
            image.draw(in: CGRect(x: dst[i] - a * src[i], y: opening.minY - 38 * k,
                                  width: 390 * a, height: 96 * k))
            context.restoreGState()
        }
        context.restoreGState()
    }

    /// 顶部 housing.png（0..96）分段画候选条与打字舱；下部 housing-body.png（94..420）画素机身。
    private func drawBands(_ topImage: UIImage, bodyImage: UIImage?, _ kb: SelectricLayout.Keybed, into context: CGContext) {
        let sy = barHeight / 38
        let bayBottom = barHeight + kb.bay.height
        let art = SelectricLayout.artworkCandidatePaper
        let shortened = candidatePaper.maxX < art.maxX - 0.01
        if shortened {
            context.saveGState()
            context.clip(to: CGRect(x: -1, y: 0, width: candidatePaper.maxX * bounds.width / 390 + 1, height: barHeight))
        }
        if candidatePaper.minY != art.minY || candidatePaper.height != art.height {
            let paperTop = candidatePaper.minY * sy, paperBottom = candidatePaper.maxY * sy
            drawBand(topImage, context, 0, art.minY, 0, paperTop)
            drawBand(topImage, context, art.minY, art.maxY, paperTop, paperBottom)
            drawBand(topImage, context, art.maxY, 38, paperBottom, barHeight)
        } else {
            drawBand(topImage, context, 0, 38, 0, barHeight)
        }
        if shortened {
            context.restoreGState()
            let rightX = candidatePaper.maxX * bounds.width / 390
            let gapRect = CGRect(x: rightX, y: 0, width: max(0, bounds.width - rightX), height: barHeight)
            if let cg = topImage.cgImage {
                let sx = Int(CGFloat(cg.width) * art.maxX / 390)
                let sw = max(1, cg.width - sx)
                let sh = max(1, Int(CGFloat(cg.height) * 38 / 96))
                if let margin = cg.cropping(to: CGRect(x: sx, y: 0, width: sw, height: sh)) {
                    UIImage(cgImage: margin).draw(in: gapRect)
                }
            } else {
                KeyboardColor.enamel.resolvedColor(with: traitCollection).setFill()
                UIRectFill(gapRect)
            }
        }
        drawBand(topImage, context, 38, 44, barHeight, barHeight + 6 * sy)
        drawBand(topImage, context, 44, 88, barHeight + 6 * sy, bayBottom - 6 * sy)
        drawBand(topImage, context, 88, 94, bayBottom - 6 * sy, bayBottom)
        if let bodyImage {
            drawBand(bodyImage, context, 94, 420, bayBottom, max(castingHeight, bounds.height),
                     sourceStart: 94, sourceSpan: 326)
        }
    }

    private func drawBand(_ image: UIImage, _ context: CGContext, _ s0: CGFloat, _ s1: CGFloat,
                          _ d0: CGFloat, _ d1: CGFloat, sourceStart: CGFloat = 0, sourceSpan: CGFloat = 96) {
        guard s1 > s0, d1 > d0 else { return }
        let a = (d1 - d0) / (s1 - s0), b = d0 - a * s0
        let target = CGRect(x: 0, y: b + a * sourceStart, width: bounds.width, height: a * sourceSpan)
        let top = max(0, d0 - 0.4), bottom = min(bounds.height, d1 + 0.4)
        guard bottom > top else { return }
        context.saveGState()
        context.clip(to: CGRect(x: -1, y: top, width: bounds.width + 2, height: bottom - top))
        image.draw(in: target)
        context.restoreGState()
    }

    /// 当前持有的机壳图及其外观。换外观时旧图随赋值释放。
    private(set) var housingURL: URL?
    private var isDark = false

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        let dark = traitCollection.userInterfaceStyle == .dark
        guard dark != isDark else { return }
        isDark = dark
        loadHousing()
        well.setNeedsDisplay()
        superview?.setNeedsLayout() // 金属边的图层色在 finishEdges 里重取
    }

    private func loadHousing() {
        housingURL = TypewriterSkin.artwork("housing", extension: "png", dark: isDark)
        housingContents = nil
        // 不在此同步重绘：让冷启动的外观、openingsOnly、candidatePaper 与 setGeometry 合并为同一帧的一次绘制。
        setNeedsLayout()
    }

    init() {
        super.init(frame: .zero)
        isDark = traitCollection.userInterfaceStyle == .dark
        housingURL = TypewriterSkin.artwork("housing", extension: "png", dark: isDark)
        isOpaque = true
        backgroundColor = KeyboardColor.enamel
        layer.addSublayer(rim)
        addSubview(well)
        accessibilityElementsHidden = true
    }

    required init?(coder: NSCoder) { fatalError() }
}

private final class SelectricCandidateWell: UIView {
    /// The paper in 390×38 bar coordinates. The housing maps the art's paper band onto this rect.
    var paper = SelectricLayout.artworkCandidatePaper { didSet { if oldValue != paper { setNeedsDisplay() } } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError() }

    // Match the aperture in the 1170 × 1260 housing pass. Draw the recess
    // below the labels and only when the size changes, never per keystroke.
    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), bounds.width > 0, bounds.height > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.scaleBy(x: bounds.width / 390, y: bounds.height / 38)
        // Use the housing's mapping so the lip and shade sit on the paper's edges.
        let art = SelectricLayout.artworkCandidatePaper
        context.translateBy(x: 0, y: paper.minY)
        context.scaleBy(x: 1, y: paper.height / art.height)
        context.translateBy(x: 0, y: -art.minY)
        let rect = CGRect(x: paper.minX, y: art.minY, width: paper.width, height: art.height)
        let edge = UIBezierPath(roundedRect: rect, cornerRadius: 6)
        let outside = UIBezierPath(rect: rect.insetBy(dx: -12, dy: -12))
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
    fileprivate enum Shape: String {
        case ivory, navy
        case enter = "return"

        init(slot: Int, nineKey: Bool = false) {
            // R69：九宫格的功能键在 3、7、12、13、15，回车在 16。
            let navy = nineKey ? [3, 7, 12, 13, 15] : [19, 27, 28, 29]
            switch slot {
            case nineKey ? 16 : 31: self = .enter
            case let index where navy.contains(index): self = .navy
            default: self = .ivory
            }
        }

        private static func makeCapImage(from cg: CGImage, sourceScale: CGFloat, targetScale: CGFloat) -> UIImage {
            let scaled: CGImage
            if targetScale < sourceScale - 0.01 {
                let ratio = targetScale / sourceScale
                let w = max(1, Int((CGFloat(cg.width) * ratio).rounded()))
                let h = max(1, Int((CGFloat(cg.height) * ratio).rounded()))
                let space = cg.colorSpace ?? CGColorSpaceCreateDeviceRGB()
                if let ctx = CGContext(
                    data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) {
                    ctx.interpolationQuality = .high
                    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
                    scaled = ctx.makeImage() ?? cg
                } else {
                    scaled = cg
                }
            } else {
                scaled = cg
            }
            let effectiveScale = (scaled === cg) ? sourceScale : targetScale
            // R52：键帽角不随键的大小缩放。
            return UIImage(cgImage: scaled, scale: effectiveScale, orientation: .up)
                .resizableImage(withCapInsets: UIEdgeInsets(top: 14, left: 14, bottom: 18, right: 14),
                                resizingMode: .stretch)
        }

        func frames(dark: Bool = false, scale: CGFloat = 3, restingOnly: Bool = false) -> [UIImage] {
            let targetScale = min(3, max(1, scale))
            return autoreleasepool {
                let opts: CFDictionary = [
                    kCGImageSourceShouldCache: false,
                    kCGImageSourceShouldCacheImmediately: false
                ] as CFDictionary
                guard let url = TypewriterSkin.artwork("key-" + rawValue, extension: "png", dark: dark),
                      let source = CGImageSourceCreateWithURL(url as CFURL, opts),
                      let strip = CGImageSourceCreateImageAtIndex(source, 0, opts),
                      strip.height.isMultiple(of: 10) else {
                    assertionFailure("Missing key strip " + rawValue)
                    return []
                }
                let h = strip.height / 10
                let count = restingOnly ? 1 : 10
                return (0..<count).compactMap { frame in
                    guard let image = strip.cropping(to: CGRect(x: 0, y: h * frame, width: strip.width, height: h)) else {
                        return nil
                    }
                    return Self.makeCapImage(from: image, sourceScale: 3, targetScale: targetScale)
                }
            }
        }
    }

    /// 键帽贴图按外观与缩放率共享；冷启动只解 frame 0，首次按下再补解 1..9，内存告急时回收 1..9。
    final class ArtworkBank {
        let dark: Bool
        let scale: CGFloat
        private var cache: [Shape: [UIImage]] = [:]

        init(dark: Bool, scale: CGFloat) {
            self.dark = dark
            self.scale = min(3, max(1, scale))
        }

        fileprivate func resting(for shape: Shape) -> [UIImage] {
            if let existing = cache[shape], !existing.isEmpty { return existing }
            let made = shape.frames(dark: dark, scale: scale, restingOnly: true)
            cache[shape] = made
            return made
        }

        fileprivate func all(for shape: Shape) -> [UIImage] {
            if let existing = cache[shape], existing.count == 10 { return existing }
            let made = shape.frames(dark: dark, scale: scale, restingOnly: false)
            cache[shape] = made
            return made
        }

        func releaseTravelFrames() {
            for (shape, images) in cache where images.count > 1 {
                cache[shape] = Array(images.prefix(1))
            }
        }
    }

    static func keybed() -> [SelectricKeycapView] {
        let bank = ArtworkBank(dark: false, scale: 3)
        return (0..<SelectricLayout.Keybed.slotCount).map { index in
            let shape = Shape(slot: index)
            let cap = SelectricKeycapView(shape: shape, frames: bank.resting(for: shape))
            cap.artworkBank = bank
            return cap
        }
    }

    /// 延迟加载版本：创建键帽视图但不解码 PNG，等进入窗口或首次排版时按实际深浅色解码一次。
    static func emptyKeybed() -> [SelectricKeycapView] {
        (0..<SelectricLayout.Keybed.slotCount).map { index in
            SelectricKeycapView(shape: Shape(slot: index), frames: [])
        }
    }

    /// 单个槽位的轻量键帽工厂（九宫格按需只创建 17 个）。
    static func makeCap(slot: Int, nineKey: Bool, bank: ArtworkBank?) -> SelectricKeycapView {
        let shape = Shape(slot: slot, nineKey: nineKey)
        let cap = SelectricKeycapView(shape: shape, frames: bank?.resting(for: shape) ?? [])
        cap.artworkBank = bank
        return cap
    }

    /// 独立的左列象牙帽工厂，不依赖 caps 数组非空。
    static func makeStripCap(bank: ArtworkBank?) -> SelectricKeycapView {
        let cap = SelectricKeycapView(shape: .ivory, frames: bank?.resting(for: .ivory) ?? [])
        cap.artworkBank = bank
        cap.isStrip = true
        return cap
    }

    /// R69：左列的独立象牙帽，与键帽共用一份图。
    static func strip(sharing caps: [SelectricKeycapView]) -> SelectricKeycapView {
        let donor = caps.first { $0.shape == .ivory }
        let cap = SelectricKeycapView(shape: .ivory, frames: donor?.loadedFrames ?? [])
        cap.artworkBank = donor?.artworkBank
        cap.isStrip = true
        return cap
    }

    /// R69：换版式时整套帽按新槽位换形状，同一形状的帽共用一份图。
    static func restyle(_ caps: [SelectricKeycapView], nineKey: Bool, bank: ArtworkBank? = nil) {
        var cache: [Shape: [UIImage]] = [:]
        for cap in caps where cache[cap.shape] == nil { cache[cap.shape] = cap.loadedFrames }
        for (slot, cap) in caps.enumerated() {
            if let bank { cap.artworkBank = bank }
            cap.setShape(Shape(slot: slot, nineKey: nineKey), from: cache, bank: bank)
        }
    }

    /// 换外观：整套键帽换图（先只解 frame 0），旧的一套随 bank 替换释放。
    static func reload(_ caps: [SelectricKeycapView], dark: Bool, scale: CGFloat = 3, bank: ArtworkBank? = nil) {
        let activeBank = bank ?? ArtworkBank(dark: dark, scale: scale)
        for cap in caps {
            cap.artworkBank = activeBank
            cap.show(activeBank.resting(for: cap.shape))
        }
    }

    /// 回收所有键帽的行程帧 1..9，仅保留静止帧 0。
    static func releaseTravelFrames(_ caps: [SelectricKeycapView]) {
        for cap in caps where cap.loadedFrames.count > 1 {
            cap.loadedFrames = Array(cap.loadedFrames.prefix(1))
            cap.frameIndex = -1
            cap.upper?.removeFromSuperview()
            cap.upper = nil
            cap.updateTravel()
        }
    }

    /// R69：帽的形状跟槽位走；换了形状图与字色一起换。
    private var shape: Shape
    private var artworkBank: ArtworkBank?
    private var loadedFrames: [UIImage]
    /// 读取全部 10 帧（用于动画与对比度测试）；静止显示只用 loadedFrames[0]。
    var frames: [UIImage] {
        ensureFullFrames()
        return loadedFrames
    }

    private func ensureFullFrames() {
        guard loadedFrames.count < 10, let bank = artworkBank else { return }
        let full = bank.all(for: shape)
        if full.count == 10 { loadedFrames = full }
    }

    private func show(_ new: [UIImage]) {
        loadedFrames = new
        frameIndex = -1
        upper?.removeFromSuperview()
        upper = nil
        setNeedsLayout()
        updateTravel()
    }

    /// R69：同一个槽在九宫格里可能是功能键，帽随版式换，字色也跟着换。
    private func setShape(_ new: Shape, from cache: [Shape: [UIImage]], bank: ArtworkBank? = nil) {
        guard new != shape else { return }
        shape = new
        let activeBank = bank ?? artworkBank
        let images = (activeBank?.resting(for: new)).flatMap { $0.isEmpty ? nil : $0 } ?? cache[new]
        if let images, !images.isEmpty {
            show(images)
        } else {
            loadedFrames = []
            frameIndex = -1
            upper?.removeFromSuperview()
            upper = nil
            lower.image = nil
        }
        let ink = new == .ivory ? KeyboardColor.letterLegend : KeyboardColor.functionLegend
        if currentKeyID != FunctionKeyID.space { label.textColor = ink }
        icon?.tintColor = ink
    }
    private let lower = UIImageView()
    private var upper: UIImageView?
    private let label = UILabel()
    private var hint: UILabel?
    private var hintText: String?
    private var icon: UIImageView?
    private var latch: CALayer?
    /// f、j 的定位凸条和它下面的发丝阴影（按需懒创建）。
    private var bump: CALayer?
    private var latched = false
    private var legendOffset: CGFloat = 0
    private var hintOffset = CGPoint.zero
    private var legendScale: CGFloat = 1
    private var landscape = false
    private var isStrip = false

    /// R69.3：单字母读法（m、n）与 ni、mi 同一字号。
    var wordSize = false

    /// R69.3：左列的读法分深浅；`configure` 会重取字色，要在它之后调。
    func setLegendColor(_ color: UIColor) { label.textColor = color }

    /// R53 铭文按键盘宽缩放；R60 横屏用小一档的字号、不显示角标。
    func setLegendStyle(scale: CGFloat, landscape: Bool) {
        guard scale != legendScale || landscape != self.landscape else { return }
        legendScale = scale
        self.landscape = landscape
        setNeedsLayout()
    }

    func setLatch(_ active: Bool) {
        latched = active
        updateShiftIcon()
        colorLatch()
        updateTravel()
    }

    private func makeLatch() -> CALayer {
        if let latch { return latch }
        let view = CALayer()
        view.cornerRadius = 1.6
        view.bounds.size = CGSize(width: 3.2, height: 3.2)
        layer.addSublayer(view)
        latch = view
        return view
    }

    private func makeBump() -> CALayer {
        if let bump { return bump }
        let view = CALayer()
        view.cornerRadius = 0.65
        view.bounds.size = CGSize(width: 8, height: 1.3)
        let shade = CALayer()
        shade.backgroundColor = UIColor(white: 0, alpha: 0.16).cgColor
        shade.frame = CGRect(x: 0.4, y: 1.3, width: 7.2, height: 0.5)
        view.addSublayer(shade)
        layer.addSublayer(view)
        bump = view
        return view
    }

    private func colorLatch() {
        let color = latched ? KeyboardColor.latchOn : KeyboardColor.latchOff
        latch?.backgroundColor = color.resolvedColor(with: traitCollection).cgColor
        let white: CGFloat = traitCollection.userInterfaceStyle == .dark ? 0.28 : 0.95
        bump?.backgroundColor = UIColor(white: 1, alpha: white).cgColor
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previous) { colorLatch() }
    }
    private var currentDepth: CGFloat = 0
    private(set) var frameIndex = -1

    private func makeUpper() -> UIImageView {
        if let upper { return upper }
        let view = UIImageView()
        view.frame = lower.frame
        insertSubview(view, aboveSubview: lower)
        upper = view
        return view
    }

    private func makeHint() -> UILabel {
        if let hint { return hint }
        let view = UILabel()
        view.accessibilityIdentifier = "key.hint"
        view.textAlignment = .center
        view.textColor = KeyboardColor.hintLegend
        addSubview(view)
        hint = view
        return view
    }

    private func makeIcon() -> UIImageView {
        if let icon { return icon }
        let view = UIImageView()
        view.tintColor = label.textColor
        view.contentMode = .scaleAspectFit
        addSubview(view)
        icon = view
        return view
    }

    private init(shape: Shape, frames: [UIImage]) {
        self.shape = shape
        self.loadedFrames = frames
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        addSubview(lower)
        addSubview(label)
        label.textAlignment = .center
        let lightCap = shape == .ivory
        label.textColor = lightCap ? KeyboardColor.letterLegend : KeyboardColor.functionLegend
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.5
        label.lineBreakMode = .byClipping
        label.baselineAdjustment = .alignCenters
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(id: String, legend: String, hint: String? = nil) {
        hintText = hint
        if let hint {
            makeHint().text = hint
        } else {
            self.hint?.text = nil
            self.hint?.isHidden = true
        }
        let needsLatch = id == FunctionKeyID.shift
        if needsLatch {
            makeLatch().isHidden = false
            colorLatch()
        } else {
            latch?.isHidden = true
        }
        let needsBump = !isStrip && ["f", "j"].contains(legend.lowercased())
        if needsBump {
            makeBump().isHidden = false
            colorLatch()
        } else {
            bump?.isHidden = true
        }
        let symbol: String?
        switch id {
        case FunctionKeyID.shift:
            symbol = legend == "⇪" ? "capslock.fill" : (latched ? "shift.fill" : "shift")
        case FunctionKeyID.delete: symbol = "delete.left"
        case FunctionKeyID.nextKeyboard, FunctionKeyID.language: symbol = "globe"
        case FunctionKeyID.return: symbol = legend == "⏎" ? "return" : nil
        default: symbol = nil
        }
        currentSymbol = symbol
        currentKeyID = id
        currentLegend = legend
        // R69：同一个槽随版式换键（如 14 在九宫格是空格），字色按这次的键与帽重取。
        label.textColor = id == FunctionKeyID.space ? KeyboardColor.spaceLegend
            : (shape == .ivory ? KeyboardColor.letterLegend : KeyboardColor.functionLegend)
        if let symbol {
            let iconView = makeIcon()
            iconView.tintColor = label.textColor
            iconView.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(weight: .medium))
            iconView.isHidden = false
            label.text = nil
        } else {
            icon?.image = nil
            icon?.isHidden = true
            label.text = legend
        }
        setNeedsLayout()
    }

    private var currentSymbol: String?
    private var currentKeyID = ""
    private var currentLegend = ""

    private func updateShiftIcon() {
        guard currentKeyID == FunctionKeyID.shift, currentLegend != "⇪" else { return }
        let name = latched ? "shift.fill" : "shift"
        guard name != currentSymbol else { return }
        currentSymbol = name
        makeIcon().image = UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(weight: .medium))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !bounds.isEmpty else { return }
        // R52：帽条四周的余量（投影）固定 pt 数。
        lower.frame = bounds.inset(by: UIEdgeInsets(top: -2, left: -3, bottom: -6, right: -3))
        upper?.frame = lower.frame
        let text = label.text ?? ""
        let multi = wordSize || text.count > 1
        // R69：左列竖屏的帽可以矮过 34，字仍与旁边的字母键一样大。
        let low = landscape || (!isStrip && bounds.height < 34)
        let unit = legendScale
        let lowerLetter = !multi && (text.first.map { ("a"..."z").contains($0) } ?? false)
        let lowPunct = !multi && (text.first.map { ",.，。、".contains($0) } ?? false)
        let quiet = currentKeyID == FunctionKeyID.space
        // R53 字号（390 宽）：字母 19.5、逗句号大 2、其他单字符小 0.5；空格 13、功能字 15；矮键与横屏缩小。
        var size: CGFloat
        if quiet { size = low ? 11.5 : 13 }
        else if multi { size = low ? 12.5 : 15 }
        else { size = (low ? 15 : 19.5) + (lowerLetter ? 0 : (lowPunct ? 2 : -0.5)) }
        size *= unit
        if multi {
            let measured = (text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: .medium)]).width
            let room = max(1, min(bounds.width * 0.72, bounds.width - (quiet ? 12 : 10)))
            if measured > room { size *= room / measured }
        }
        label.font = .systemFont(ofSize: size, weight: .medium)
        label.bounds.size = CGSize(width: max(1, multi ? bounds.width - 8 : bounds.width * 0.8), height: bounds.height)
        // R51 角标横屏与矮键隐藏。
        let showsHint = !low && hintText != nil && !multi
        if !low, let mark = hintText?.first {
            let hintView = makeHint()
            hintView.isHidden = false
            let small = mark.isNumber || "@#$&".contains(mark)
            hintView.font = .systemFont(ofSize: (small ? 9.6 : 11.5) * unit, weight: .medium)
            hintView.bounds.size = CGSize(width: 20 * unit, height: hintView.font.lineHeight)
            let ink = Self.inkBounds(String(mark), font: hintView.font)
            let textRect = hintView.textRect(forBounds: hintView.bounds, limitedToNumberOfLines: 1)
            hintOffset = CGPoint(x: hintView.bounds.midX - textRect.minX - ink.midX,
                                 y: hintView.font.lineHeight / 2 - hintView.font.ascender + ink.midY)
        } else {
            hint?.isHidden = true
        }
        // 竖直：小写字母按 x 高居中（基线齐），其余按实际字形外框居中。横向：标点与数字按字墨居中。
        var shift = CGPoint.zero
        if let first = text.first {
            let ink = Self.inkBounds(text, font: label.font)
            let toBaseline = label.font.lineHeight / 2 - label.font.ascender
            shift.y = toBaseline + (lowerLetter ? label.font.xHeight / 2 : ink.midY)
            if showsHint { shift.y += 3.2 * unit }
            if lowPunct { shift.y += 3 * unit }
            if !multi && !first.isLetter {
                let textRect = label.textRect(forBounds: CGRect(origin: .zero, size: label.bounds.size), limitedToNumberOfLines: 1)
                shift.x = label.bounds.midX - textRect.minX - ink.midX
            }
        }
        legendOffset = shift.y
        label.transform = CGAffineTransform(translationX: shift.x, y: 0)
        if let icon {
            let isReturn = currentSymbol == "return"
            let isGlobe = currentSymbol == "globe"
            let iconSize = min((low ? 13 : isReturn ? 18.5 : isGlobe ? 17.5 : 18) * unit, bounds.height * 0.5)
            icon.bounds.size = CGSize(width: min(bounds.width - 9, iconSize * 1.32), height: iconSize)
        }
        updateTravel()
    }

    /// 字墨外框，原点在基线、y 向上。
    private static func inkBounds(_ text: String, font: UIFont) -> CGRect {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        return CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    }

    func press(_ depth: CGFloat) {
        guard depth != currentDepth else { return }
        currentDepth = depth
        updateTravel()
    }

    private func updateTravel() {
        guard !loadedFrames.isEmpty else { return }
        let latchVisible = latch?.isHidden == false
        let depth = max(currentDepth, latched && latchVisible ? 0.65 : -0.065)
        if depth > 0, loadedFrames.count < 10 { ensureFullFrames() }
        let phase = loadedFrames.count == 10 ? min(9, max(0, depth * 9)) : 0
        let i = Int(phase)
        let alpha = phase - CGFloat(i)
        if frameIndex != i {
            lower.image = loadedFrames[i]
            frameIndex = i
        }
        if alpha > 0.001, loadedFrames.count == 10 {
            let upperView = makeUpper()
            upperView.image = loadedFrames[min(9, i + 1)]
            upperView.alpha = alpha
            upperView.isHidden = false
        } else {
            upper?.isHidden = true
            upper?.alpha = 0
        }
        // 键面比外轮廓偏上（顶 2.6、底 5.6），按下时随帽条下移 1.9。
        let travel = 1.9 * max(0, min(1, depth))
        // 键面中心比键心高 1.5。
        label.center = CGPoint(x: bounds.midX, y: bounds.midY - 1.5 + legendOffset + travel)
        // R53 角标中心：键面右缘内 6.6、上缘下 8。
        hint?.center = CGPoint(x: bounds.width - 3.3 - 6.6 * legendScale + hintOffset.x,
                               y: 2.6 + 8 * legendScale + hintOffset.y + travel)
        icon?.center = CGPoint(x: bounds.midX - (currentSymbol == "delete.left" ? 0.5 : 0), y: bounds.midY - 1.5 + travel)
        if latch != nil || bump != nil {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            bump?.opacity = bounds.height < 34 ? 0 : 1    // 矮键上凸条会压到字母
            latch?.position = CGPoint(x: 0.214 * bounds.width, y: bounds.height * 0.25 + 0.55 + travel)
            bump?.position = CGPoint(x: bounds.midX, y: bounds.height - 5.6 - 5.4 + 0.65 + travel)
            CATransaction.commit()
        }
    }
}
