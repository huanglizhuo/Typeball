import UIKit

private extension UIColor {
    convenience init(_ rgb: Int) {
        self.init(red: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                  blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
}

/// The fixed sockets, cast shadows and formed badge share one Cycles pass.
final class SelectricChassisView: UIImageView {
    static let enamel = UIColor(0xc0b8ac)
    static let edge = UIColor(0xd9cdbf)
    static let dockRadius: CGFloat = 27
    static let topCorners: CACornerMask = [.layerMinXMinYCorner, .layerMaxXMinYCorner]

    // Feather the ends of the metal into the lighter ivory rim, outside the
    // switch openings and candidate strip. The app has a continuous lower deck.
    func finishEdges(at height: CGFloat, extendsBelowKeys: Bool) {
        guard height > 0 else { return }
        let edge = Self.edge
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

    private let rim = CAGradientLayer()
    private let well = SelectricCandidateWell()
    var coversDividers: Bool {
        get { well.coversDividers }
        set { well.coversDividers = newValue }
    }

    func setHousing(_ sideKey: SelectricSideKey) {
        let name: String
        switch sideKey {
        case .both: name = "housing-both"
        case .hidden: name = "housing-wide"
        default: name = "housing"
        }
        image = TypewriterSkin.selectric.artwork(name, extension: "png")
            .flatMap { UIImage(contentsOfFile: $0.path) }
        assert(image != nil, "Missing Selectric housing " + name)
    }

    init() {
        super.init(image: nil)
        setHousing(.globe)
        isOpaque = true
        backgroundColor = Self.enamel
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
        if coversDividers {
            // Paint the strip's paper over its two printed slot dividers, under the shade.
            UIColor(red: 225 / 255, green: 220 / 255, blue: 210 / 255, alpha: 1).setFill()
            for x in [154, 257] as [CGFloat] { context.fill(CGRect(x: x - 2, y: 9, width: 4, height: 20)) }
        }
        let aperture = CGRect(x: 12.7, y: 4.5, width: 364.6, height: 29)
        let edge = UIBezierPath(roundedRect: aperture, cornerRadius: 6)
        let outside = UIBezierPath(rect: aperture.insetBy(dx: -12, dy: -12))
        outside.append(edge)
        outside.usesEvenOddFillRule = true

        // A narrow illuminated lower lip and an occluded upper wall.
        let ivory = UIColor(red: 1, green: 0.98, blue: 0.91, alpha: 0.62)
        ivory.setStroke()
        context.saveGState()
        context.translateBy(x: 0, y: 0.52)
        edge.lineWidth = 0.72
        edge.stroke()
        context.restoreGState()
        edge.addClip()
        let shade = UIColor(red: 0.23, green: 0.16, blue: 0.09, alpha: 1)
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

        func frames(skin: TypewriterSkin) -> [UIImage] {
            guard let url = skin.artwork("key-" + rawValue, extension: "png"),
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

    static func keybed(skin: TypewriterSkin) -> [SelectricKeycapView] {
        var cache: [Shape: [UIImage]] = [:]
        return (0..<32).map { index in
            let shape = Shape(slot: index)
            if cache[shape] == nil { cache[shape] = shape.frames(skin: skin) }
            return SelectricKeycapView(shape: shape, frames: cache[shape] ?? [])
        }
    }

    static func languageCap(skin: TypewriterSkin) -> SelectricKeycapView {
        SelectricKeycapView(shape: .mode, frames: Shape.mode.frames(skin: skin))
    }

    private var frames: [UIImage]

    func setSpaceWidth(wide: Bool, skin: TypewriterSkin) {
        frames = (wide ? Shape.wideSpace : .space).frames(skin: skin)
        frameIndex = -1
        setNeedsLayout()
        updateTravel()
    }
    private let lower = UIImageView()
    private let upper = UIImageView()
    private let label = UILabel()
    private let icon = UIImageView()
    private let latch = CALayer()
    private var latched = false

    func setLatch(_ active: Bool) {
        latched = active
        latch.backgroundColor = UIColor(active ? 0xff833d : 0x172832).cgColor
        updateTravel()
    }
    private var currentDepth: CGFloat = 0
    private var frameIndex = -1

    private init(shape: Shape, frames: [UIImage]) {
        self.frames = frames
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        for view in [lower, upper, label, icon] { addSubview(view) }
        label.textAlignment = .center
        let lightCap = shape == .ivory || shape == .home
        label.textColor = UIColor(lightCap ? 0x19292e : 0xf7f3eb)
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        icon.tintColor = label.textColor
        icon.contentMode = .scaleAspectFit
        latch.isHidden = true
        latch.cornerRadius = 1.6
        latch.bounds.size = CGSize(width: 3.2, height: 3.2)
        layer.addSublayer(latch)
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(id: String, legend: String) {
        latch.isHidden = id != FunctionKeyID.shift
        let symbol: String?
        switch id {
        case FunctionKeyID.shift: symbol = legend == "⇪" ? "capslock.fill" : "shift"
        case FunctionKeyID.delete: symbol = "delete.left"
        case FunctionKeyID.nextKeyboard: symbol = "globe"
        case FunctionKeyID.return: symbol = legend == "⏎" ? "return" : nil
        default: symbol = nil
        }
        icon.image = symbol.flatMap { UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(weight: .medium)) }
        label.text = symbol == nil && id != FunctionKeyID.space ? legend : nil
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
        label.font = multi ? .systemFont(ofSize: min(19, size * 1.17), weight: .bold)
                           : UIFont(name: "HelveticaNeue-Medium", size: size) ?? .systemFont(ofSize: size, weight: .medium)
        label.bounds.size = CGSize(width: max(1, bounds.width * 0.8), height: bounds.height)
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
        icon.center = label.center
        if !latch.isHidden {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            latch.position = CGPoint(x: 0.214 * bounds.width, y: bounds.height * 0.25 + travel)
            CATransaction.commit()
        }
    }
}
