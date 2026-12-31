import UIKit

final class SelectricKeybedView: UIView {
    private let bay = UIView()
    private let bayMask = CAShapeLayer()
    private let carriage = UIView()
    private let support: UIImageView
    private let ribbon: UIImageView
    let element: SelectricElement
    private let glassPane = GlassPaneView()
    private let caps: [SelectricKeycapView]
    var sideKey = SelectricSideKey.globe {
        didSet {
            guard oldValue != sideKey else { return }
            applySideKey()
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
    private(set) var secondRowCount = 9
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
        func plate(_ part: String) -> UIImage {
            guard let url = TypewriterSkin.artwork("window-" + part, extension: "png"),
                  let image = UIImage(contentsOfFile: url.path) else {
                assertionFailure("Missing window pass " + part)
                return UIImage()
            }
            return image
        }
        support = UIImageView(image: plate("carrier"))
        ribbon = UIImageView(image: plate("ribbon"))
        caps = SelectricKeycapView.keybed()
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
        caps.forEach(addSubview)
        applySideKey()
    }
    required init?(coder: NSCoder) { fatalError() }

    private var isDark = false

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        let dark = traitCollection.userInterfaceStyle == .dark
        guard dark != isDark else { return }
        isDark = dark
        SelectricKeycapView.reload(caps, dark: dark)
    }

    private func applySideKey() {
        caps[SelectricLayout.Keybed.globe].isHidden = sideKey == .hidden
        caps[SelectricLayout.Keybed.space].setSpaceWidth(wide: sideKey == .hidden, dark: isDark)
    }

    func setShiftState(_ state: ShiftState) {
        caps[19].setLatch(state != .off)
    }

    /// R28 键面右上角的小字，按键 id。
    var hints: [String: String] = [:]

    func configure(_ keys: KeyRow, secondRowCount: Int) {
        let labels = keys.isEmpty ? KeyboardLayout.rows(page: .letters).flatMap { $0 } : keys
        if secondRowCount != self.secondRowCount {
            self.secondRowCount = secondRowCount
            setNeedsLayout()
            layoutIfNeeded()
        }
        for i in caps.indices {
            let item = labels.indices.contains(i) ? labels[i] : (id: FunctionKeyID.language, label: "英")
            caps[i].configure(id: item.id, legend: item.label, hint: hints[item.id])
        }
        caps[SelectricLayout.Keybed.extraRow1Key].isHidden = secondRowCount != 10
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layout = SelectricLayout.Keybed.forDisplay(
            size: bounds.size, sideKey: sideKey, secondRowCount: secondRowCount,
            compactLandscape: compactLandscape
        )
        caps[SelectricLayout.Keybed.extraRow1Key].isHidden = secondRowCount != 10
        for (i, cap) in caps.enumerated() {
            cap.frame = layout.keys.indices.contains(i) ? layout.keys[i] : .zero
        }
        bay.frame = layout.bay
        let barHeight = bounds.height * 38 / 286
        let rx = openingCornerX(layout.bay)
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
            unit: layout.carriage(at: 0).height / 56,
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
            move = nil
            feed = nil
            fraction = target
            carriage.frame = carriageRect(at: target)
            updatePanePosition()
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

/// R48: The bevelled glass window sliding in front of the ball, matching Android's GlassPane.
/// Clipped to the housing's rounded opening; no glare (R49).
private final class GlassPaneView: UIView {
    var paneLeft: CGFloat = 0 {
        didSet {
            if abs(oldValue - paneLeft) > 0.01 { setNeedsDisplay() }
        }
    }
    private var paneWidth: CGFloat = 0
    private var unit: CGFloat = 1
    private var cornerX: CGFloat = 0
    private var cornerY: CGFloat = 0
    private var openingSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(openingSize: CGSize, paneWidth: CGFloat, unit: CGFloat, rx: CGFloat, ry: CGFloat) {
        guard self.openingSize != openingSize || self.paneWidth != paneWidth || self.unit != unit ||
              self.cornerX != rx || self.cornerY != ry else { return }
        self.openingSize = openingSize
        self.paneWidth = paneWidth
        self.unit = unit
        self.cornerX = min(rx, paneWidth / 2)
        self.cornerY = min(ry, openingSize.height / 2)
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), !bounds.isEmpty, paneWidth > 0 else { return }
        let w = paneWidth / 2
        let h = bounds.height / 2
        let cx = paneLeft + w
        let cy = h
        let openingPath = CGPath(roundedRect: bounds, cornerWidth: cornerX, cornerHeight: cornerY, transform: nil)
        let windowPath = CGPath(roundedRect: CGRect(x: -w, y: -h, width: paneWidth, height: bounds.height),
                                cornerWidth: cornerX, cornerHeight: cornerY, transform: nil)

        ctx.saveGState()
        ctx.addPath(openingPath)
        ctx.clip()
        ctx.translateBy(x: cx, y: cy)

        // Side shadows outside the window (also fill outside its rounded corners).
        let reach = 8 * unit
        let colors = [
            UIColor.black.withAlphaComponent(0.55).cgColor,
            UIColor.black.withAlphaComponent(0.20).cgColor,
            UIColor.black.withAlphaComponent(0.074).cgColor,
            UIColor.black.withAlphaComponent(0).cgColor
        ] as CFArray
        let stops: [CGFloat] = [0, 2.15 / 8, 4.3 / 8, 1]
        let space = CGColorSpaceCreateDeviceRGB()
        if let grad = CGGradient(colorsSpace: space, colors: colors, locations: stops) {
            ctx.saveGState()
            let outside = CGMutablePath()
            outside.addRect(CGRect(x: -w - reach - 1, y: -h - 1, width: paneWidth + 2 * reach + 2, height: bounds.height + 2))
            outside.addPath(windowPath)
            ctx.addPath(outside)
            ctx.clip(using: .evenOdd)

            // Left shadow gradient
            ctx.saveGState()
            ctx.clip(to: CGRect(x: -w - reach, y: -h, width: reach + cornerX, height: bounds.height))
            ctx.drawLinearGradient(grad, start: CGPoint(x: -w, y: 0), end: CGPoint(x: -w - reach, y: 0),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            ctx.restoreGState()

            // Right shadow gradient
            ctx.saveGState()
            ctx.clip(to: CGRect(x: w - cornerX, y: -h, width: reach + cornerX, height: bounds.height))
            ctx.drawLinearGradient(grad, start: CGPoint(x: w, y: 0), end: CGPoint(x: w + reach, y: 0),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            ctx.restoreGState()
            ctx.restoreGState()
        }

        // Ground edge, outside in: bright line, thickness of glass, inner line.
        func drawBrightEdge(inset: CGFloat, lineWidth: CGFloat, from: CGFloat, to: CGFloat) {
            let edgeRect = CGRect(x: -w + inset, y: -h + inset, width: max(0, paneWidth - 2 * inset), height: max(0, bounds.height - 2 * inset))
            let rX = max(0, cornerX - inset), rY = max(0, cornerY - inset)
            let path = CGPath(roundedRect: edgeRect, cornerWidth: rX, cornerHeight: rY, transform: nil)
            let glassColors = [
                UIColor(red: 224 / 255, green: 240 / 255, blue: 1, alpha: from).cgColor,
                UIColor(red: 224 / 255, green: 240 / 255, blue: 1, alpha: to).cgColor
            ] as CFArray
            guard let grad = CGGradient(colorsSpace: space, colors: glassColors, locations: [0, 1]) else { return }
            ctx.saveGState()
            ctx.setLineWidth(max(1, lineWidth))
            ctx.addPath(path)
            ctx.replacePathWithStrokedPath()
            ctx.clip()
            ctx.drawLinearGradient(grad, start: CGPoint(x: -14.2 * unit, y: -27.7 * unit),
                                   end: CGPoint(x: 14.2 * unit, y: 27.7 * unit),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            ctx.restoreGState()
        }

        drawBrightEdge(inset: 0.34 * unit, lineWidth: 0.5 * unit, from: 0.90, to: 0.28)
        let midInset = 1.25 * unit
        let midRect = CGRect(x: -w + midInset, y: -h + midInset, width: max(0, paneWidth - 2 * midInset), height: max(0, bounds.height - 2 * midInset))
        let midPath = CGPath(roundedRect: midRect, cornerWidth: max(0, cornerX - midInset), cornerHeight: max(0, cornerY - midInset), transform: nil)
        ctx.saveGState()
        ctx.setLineWidth(max(1, 1.3 * unit))
        ctx.setStrokeColor(UIColor.black.withAlphaComponent(0.34).cgColor)
        ctx.addPath(midPath)
        ctx.strokePath()
        ctx.restoreGState()
        drawBrightEdge(inset: 2.15 * unit, lineWidth: 0.4 * unit, from: 0.52, to: 0.12)

        ctx.restoreGState()
    }
}
