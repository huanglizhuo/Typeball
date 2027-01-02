import ImageIO
import UIKit

/// R53：铭文随键盘宽缩放；横屏用小一档的字号（R60）。
func legendUnit(_ width: CGFloat, compactLandscape: Bool) -> CGFloat {
    compactLandscape ? 1 : min(1.2, width / 390)
}

final class SelectricKeybedView: UIView {
    private let bay = UIView()
    private let bayMask = CAShapeLayer()
    private let carriage = UIView()
    private let support: UIImageView
    private let ribbon: UIImageView
    let element: SelectricElement
    private let glassPane = GlassPaneView()
    private var caps: [SelectricKeycapView] = []
    private var shiftState: ShiftState = .off
    /// R69：左列的帽归左列管（位置与按压），这里只记着，换外观时一起换图。
    private var stripCaps: [SelectricKeycapView] = []
    var sideKey = SelectricSideKey.globe {
        didSet {
            // 藏着的侧键在排版里没有框，帽随之藏起，所以要重排。
            guard oldValue != sideKey else { return }
            setNeedsLayout()
        }
    }
    var compactLandscape: Bool? {
        didSet {
            guard oldValue != compactLandscape else { return }
            if !bounds.isEmpty { setNeedsLayout() }
        }
    }
    var showsLoupe: Bool {
        get { element.showsLoupe }
        set {
            element.showsLoupe = newValue
            glassPane.isHidden = !newValue || layout.bay.isEmpty
        }
    }
    /// R63 删除模式：整块玻璃窗染红。
    var erasing: Bool {
        get { glassPane.erasing }
        set { glassPane.erasing = newValue }
    }
    private(set) var secondRowCount = 9
    /// R69：首行 4 个键的版式。
    private(set) var nineKey = false
    private(set) var layout = SelectricLayout.Keybed.forDisplay(size: .zero)
    private var fraction: CGFloat = 0
    private var move: (from: CGFloat, to: CGFloat, start: CFTimeInterval, cue: SelectricSound?)?
    private var feed: (cue: SelectricSound, expires: CFTimeInterval)?

    // Caret restoration and dragging can also move the carriage. Only a
    // recent printing or spacing key can arm its escapement.
    func prepareFeed(for key: String) {
        feed = nil
        if key == FunctionKeyID.return {
            feed = (.platen, CACurrentMediaTime() + 0.25)
        } else if key.count == 1 || key == FunctionKeyID.space {
            feed = (.feed, CACurrentMediaTime() + 0.25)
        }
    }

    var isAnimating: Bool { move != nil || element.isAnimating }

    init() {
        let scale = min(3, max(1, UIScreen.main.scale))
        func plate(_ part: String) -> UIImage {
            autoreleasepool {
                let sourceOpts: CFDictionary = [
                    kCGImageSourceShouldCache: false,
                    kCGImageSourceShouldCacheImmediately: false
                ] as CFDictionary
                guard let url = TypewriterSkin.artwork("window-" + part, extension: "png"),
                      let source = CGImageSourceCreateWithURL(url as CFURL, sourceOpts) else {
                    assertionFailure("Missing window pass " + part)
                    return UIImage()
                }
                if scale < 2.99,
                   let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                   let origW = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
                   let origH = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
                   origW > 0, origH > 0 {
                    let maxPixel = max(1, Int((CGFloat(max(origW, origH)) * scale / 3).rounded()))
                    let thumbOpts: CFDictionary = [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: false,
                        kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                        kCGImageSourceShouldCache: false,
                        kCGImageSourceShouldCacheImmediately: false
                    ] as CFDictionary
                    if let scaled = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts) {
                        return UIImage(cgImage: scaled, scale: scale, orientation: .up)
                    }
                }
                guard let cg = CGImageSourceCreateImageAtIndex(source, 0, sourceOpts) else {
                    assertionFailure("Missing window pass " + part)
                    return UIImage()
                }
                return UIImage(cgImage: cg, scale: 3, orientation: .up)
            }
        }
        support = UIImageView(image: plate("carrier"))
        ribbon = UIImageView(image: plate("ribbon"))
        element = SelectricElement()
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        bay.clipsToBounds = true
        bay.layer.mask = bayMask
        addSubview(bay)
        bay.addSubview(carriage)
        carriage.addSubview(support)
        carriage.addSubview(ribbon)
        carriage.addSubview(element)
        addSubview(glassPane)
    }
    required init?(coder: NSCoder) { fatalError() }

    private var loadedDark: Bool?
    private var artworkBank: SelectricKeycapView.ArtworkBank?

    private func ensureKeycapsLoaded() {
        let dark = traitCollection.userInterfaceStyle == .dark
        guard loadedDark != dark else { return }
        loadedDark = dark
        let scale = min(3, max(1, traitCollection.displayScale > 0 ? traitCollection.displayScale : UIScreen.main.scale))
        let bank = SelectricKeycapView.ArtworkBank(dark: dark, scale: scale)
        artworkBank = bank
        SelectricKeycapView.reload(caps + stripCaps, dark: dark, scale: scale, bank: bank)
    }

    func releaseTravelFrames() {
        artworkBank?.releaseTravelFrames()
        SelectricKeycapView.releaseTravelFrames(caps + stripCaps)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { ensureKeycapsLoaded() }
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if loadedDark != nil || window != nil {
            ensureKeycapsLoaded()
        }
    }

    func trimWheels() {
        element.trimWheels()
    }

    private func ensureCaps(count: Int) {
        guard caps.count < count else { return }
        for slot in caps.count..<count {
            let cap = SelectricKeycapView.makeCap(slot: slot, nineKey: nineKey, bank: artworkBank)
            if let last = caps.last {
                insertSubview(cap, aboveSubview: last)
            } else {
                insertSubview(cap, aboveSubview: glassPane)
            }
            if slot == 19 { cap.setLatch(shiftState != .off) }
            caps.append(cap)
        }
    }

    func makeStripCap() -> SelectricKeycapView {
        let cap = SelectricKeycapView.makeStripCap(bank: artworkBank)
        stripCaps.append(cap)
        return cap
    }

    func setShiftState(_ state: ShiftState) {
        shiftState = state
        if caps.indices.contains(19) { caps[19].setLatch(state != .off) }
    }

    /// R28 键面右上角的小字，按键 id。
    var hints: [String: String] = [:]

    func configure(_ keys: KeyRow, secondRowCount: Int, nineKey: Bool = false) {
        let labels = keys.isEmpty ? KeyboardLayout.rows(page: .letters).flatMap { $0 } : keys
        let layoutChanged = secondRowCount != self.secondRowCount || nineKey != self.nineKey
        self.secondRowCount = secondRowCount
        self.nineKey = nineKey
        if nineKey {
            while caps.count > 17 { caps.removeLast().removeFromSuperview() }
            ensureCaps(count: 17)
        } else {
            ensureCaps(count: SelectricLayout.Keybed.slotCount)
        }
        if layoutChanged {
            setNeedsLayout()
            layoutIfNeeded()
        }
        // R69：同一个槽在九宫格里可能是功能键，帽随版式换。
        SelectricKeycapView.restyle(caps, nineKey: nineKey, bank: artworkBank)
        for i in caps.indices {
            let item = labels.indices.contains(i) ? labels[i] : (id: FunctionKeyID.language, label: "英")
            caps[i].configure(id: item.id, legend: item.label, hint: hints[item.id])
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if !caps.isEmpty {
            ensureCaps(count: nineKey ? 17 : SelectricLayout.Keybed.slotCount)
        }
        if !bounds.isEmpty { ensureKeycapsLoaded() }
        layout = SelectricLayout.Keybed.forDisplay(
            size: bounds.size, sideKey: sideKey, secondRowCount: secondRowCount,
            compactLandscape: compactLandscape, nineKey: nineKey
        )
        // R69：没有框的帽（第二排第十键、藏着的侧键、另一版式用不到的槽）在这里一并藏起：
        // 帽自己不裁，空框时也不排子视图，不藏就会堆在左上角。
        for (i, cap) in caps.enumerated() {
            cap.frame = layout.keys.indices.contains(i) ? layout.keys[i] : .zero
            cap.isHidden = cap.frame.isEmpty
            cap.setLegendStyle(scale: legendUnit(bounds.width, compactLandscape: layout.compactLandscape),
                               landscape: layout.compactLandscape)
        }
        bay.frame = layout.bay
        let barHeight = bounds.height * 38 / 286
        let rx = openingCornerX(layout.bay, compactLandscape: layout.compactLandscape)
        let ry = openingCornerY(layout.bay, barHeight: barHeight, compactLandscape: layout.compactLandscape)
        let cornerX = min(rx, layout.bay.width / 2)
        let cornerY = min(ry, layout.bay.height / 2)
        bayMask.frame = bay.bounds
        bayMask.path = CGPath(roundedRect: bay.bounds, cornerWidth: cornerX, cornerHeight: cornerY, transform: nil)
        carriage.frame = carriageRect(at: fraction)
        support.bounds = carriage.bounds
        support.center = CGPoint(x: carriage.bounds.midX, y: carriage.bounds.midY)
        ribbon.bounds = carriage.bounds
        ribbon.center = support.center
        element.frame = layout.elementFrame
        glassPane.frame = layout.bay
        glassPane.isHidden = !element.showsLoupe || layout.bay.isEmpty
        glassPane.configure(
            openingSize: layout.bay.size,
            paneWidth: layout.pane(at: 0).width,
            rx: cornerX,
            ry: cornerY
        )
        updatePanePosition()
    }

    private func updatePanePosition() {
        let localLeft = paneBounds.minX - layout.bay.minX
        glassPane.paneLeft = localLeft
    }

    private func carriageRect(at value: CGFloat) -> CGRect {
        layout.carriage(at: min(1, max(0, value)))
    }

    /// 键区坐标系里的滑动玻璃窗范围；两端与开口完全贴合。
    var paneBounds: CGRect { paneBounds(at: fraction) }

    /// R57 字车走完当前这一步时玻璃窗的位置。
    var finalPaneBounds: CGRect { paneBounds(at: move?.to ?? fraction) }

    private func paneBounds(at value: CGFloat) -> CGRect {
        let bay = layout.bay
        let width = layout.pane(at: 0).width
        let first = bay.minX
        let last = bay.maxX - width
        let c = carriageRect(at: value)
        var left = bay.minX + c.midX - width / 2
        if left < first + 0.51 { left = first }
        else if left > last - 0.51 { left = last }
        return CGRect(x: left, y: bay.minY, width: width, height: bay.height)
    }

    /// 键区坐标系里围绕字球的热区与预览避让范围。
    var loupeBounds: CGRect {
        let c = carriageRect(at: fraction)
        let frame = layout.elementFrame
        return CGRect(x: layout.bay.minX + c.minX + frame.minX,
                      y: layout.bay.minY + c.minY + frame.minY,
                      width: frame.width, height: frame.height)
    }

    func followCaret(_ value: CGFloat, animated: Bool) {
        let target = min(1, max(0, value))
        if animated && !UIAccessibility.isReduceMotionEnabled && window != nil {
            guard target != (move?.to ?? fraction) else { return }
            let now = CACurrentMediaTime()
            let cue = feed.flatMap { now < $0.expires ? $0.cue : nil }
            let earliest = cue == .feed ? element.escapementTime : nil
            move = (fraction, target, max(now + 0.032, earliest ?? now), cue)
            feed = nil
        } else {
            followDragFraction(target)
        }
    }

    /// 球头拖拽跟手：R48 行程由滑动玻璃窗定，端点硬停，并立即取消尚未播完的归位动画。
    func followDragFraction(_ value: CGFloat) {
        move = nil
        feed = nil
        fraction = min(1, max(0, value))
        carriage.frame = carriageRect(at: fraction)
        updatePanePosition()
    }

    private func advanceCarriage(at now: CFTimeInterval) {
        guard let motion = move else { return }
        let duration = min(0.38, 0.105 + 0.275 * abs(motion.to - motion.from))
        let t = (now - motion.start) / duration
        if t >= 0, let cue = motion.cue {
            move?.cue = nil
            if t < 1 { element.onSound?(cue) }
        }
        // The easing overshoots a little; the pane stops dead at the ends.
        let eased = motion.from + (motion.to - motion.from) * SelectricMotion.carriage(t)
        fraction = min(1, max(0, eased))
        if t >= 1 {
            fraction = motion.to
            move = nil
        }
        carriage.frame = carriageRect(at: fraction)
        updatePanePosition()
    }

    func render(depths: [Int: CGFloat], at now: CFTimeInterval) {
        element.advance(to: now)
        advanceCarriage(at: now)
        let unit = carriage.bounds.height / 56
        ribbon.transform = CGAffineTransform(translationX: 0, y: -3.85 * unit * element.ribbonLift)
        for (index, cap) in caps.enumerated() { cap.press(depths[index] ?? 0) }
    }
}

/// R48: The glass window sliding in front of the ball, matching Android's GlassPane.
/// Clipped to the housing's rounded opening; no glare (R49).
/// Only the small sliding pane (~82×48 pt) has a backing store; translating it avoids
/// redrawing the whole bay (~368×48 pt) on every carriage move.
private final class GlassPaneView: UIView {
    var paneLeft: CGFloat = 0 {
        didSet {
            guard abs(oldValue - paneLeft) > 0.01 else { return }
            paneView.frame.origin.x = paneLeft
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            tint.position.x = paneLeft
            CATransaction.commit()
        }
    }
    private let openingMask = CAShapeLayer()
    private let paneView = PaneSurfaceView()
    private var paneWidth: CGFloat = 0
    /// R63 删除色盖在画好的玻璃上；只有透明度做动画，半途反向从当前值接着走。
    private let tint = CAShapeLayer()
    var erasing = false {
        didSet {
            guard oldValue != erasing else { return }
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.12)
            CATransaction.setDisableActions(UIAccessibility.isReduceMotionEnabled)
            tint.opacity = erasing ? 1 : 0
            CATransaction.commit()
        }
    }
    private var cornerX: CGFloat = 0
    private var cornerY: CGFloat = 0
    private var openingSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        layer.mask = openingMask
        addSubview(paneView)
        tint.fillColor = KeyboardColor.eraseGlass.withAlphaComponent(0.3).cgColor
        tint.strokeColor = KeyboardColor.eraseGlass.cgColor
        tint.lineWidth = 2
        tint.opacity = 0
        layer.addSublayer(tint)
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(openingSize: CGSize, paneWidth: CGFloat, rx: CGFloat, ry: CGFloat) {
        guard self.openingSize != openingSize || self.paneWidth != paneWidth ||
              self.cornerX != rx || self.cornerY != ry else { return }
        self.openingSize = openingSize
        self.paneWidth = paneWidth
        self.cornerX = min(rx, paneWidth / 2)
        self.cornerY = min(ry, openingSize.height / 2)
        let bounds = CGRect(origin: .zero, size: openingSize)
        let pane = CGRect(x: 0, y: 0, width: paneWidth, height: openingSize.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        openingMask.frame = bounds
        openingMask.path = CGPath(roundedRect: bounds, cornerWidth: cornerX, cornerHeight: cornerY, transform: nil)
        tint.path = CGPath(roundedRect: pane.insetBy(dx: 1, dy: 1), cornerWidth: max(0, cornerX - 1),
                           cornerHeight: max(0, cornerY - 1), transform: nil)
        tint.position.x = paneLeft
        CATransaction.commit()
        paneView.frame = CGRect(x: paneLeft, y: 0, width: paneWidth, height: openingSize.height)
        paneView.configure(cornerX: cornerX, cornerY: cornerY)
    }
}

private final class PaneSurfaceView: UIView {
    private var cornerX: CGFloat = 0
    private var cornerY: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(cornerX: CGFloat, cornerY: CGFloat) {
        self.cornerX = cornerX
        self.cornerY = cornerY
        setNeedsDisplay()
    }

    // R54.2 one 1.3 pt rim and a barely visible side tint; no glare (R49).
    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), !bounds.isEmpty else { return }
        let pane = bounds
        func fill(_ path: CGPath, _ stops: [(CGFloat, UIColor)], to end: CGPoint) {
            guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                            colors: stops.map { $0.1.cgColor } as CFArray,
                                            locations: stops.map { $0.0 }) else { return }
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            ctx.drawLinearGradient(gradient, start: pane.origin, end: end, options: [])
            ctx.restoreGState()
        }
        let edgeTint = UIColor(white: 1, alpha: 0.10), middle = UIColor(white: 1, alpha: 0.015)
        fill(CGPath(roundedRect: pane, cornerWidth: cornerX, cornerHeight: cornerY, transform: nil),
             [(0, edgeTint), (0.05, middle), (0.95, middle), (1, edgeTint)], to: CGPoint(x: pane.maxX, y: 0))
        func glass(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> UIColor {
            UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: a)
        }
        let rim = CGPath(roundedRect: pane.insetBy(dx: 0.7, dy: 0.7), cornerWidth: max(0, cornerX - 0.6),
                         cornerHeight: max(0, cornerY - 0.6), transform: nil)
        fill(rim.copy(strokingWithWidth: 1.3, lineCap: .butt, lineJoin: .round, miterLimit: 10),
             [(0, glass(226, 238, 246, 0.92)), (0.45, glass(196, 212, 224, 0.42)), (1, glass(214, 228, 238, 0.62))],
             to: CGPoint(x: pane.minX, y: pane.maxY))
    }
}
