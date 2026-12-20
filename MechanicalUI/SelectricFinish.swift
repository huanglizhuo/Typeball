import UIKit

private extension UIColor {
    convenience init(_ rgb: Int) {
        self.init(red: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                  blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
}

private enum Finish {
    // Tile a small grain at constant physical density, independent of the panel aspect.
    static let grain: UIColor = {
        var seed: UInt32 = 76
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let tile = UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128), format: format).image { _ in
            for n in 0..<16384 {
                seed = seed &* 1664525 &+ 1013904223
                UIColor(white: seed >> 31 == 0 ? 0 : 1, alpha: CGFloat(seed & 255) / 255).setFill()
                UIRectFill(CGRect(x: n % 128, y: n / 128, width: 1, height: 1))
            }
        }
        return UIColor(patternImage: UIImage(cgImage: tile.cgImage!, scale: 3, orientation: .up))
    }()

    static func fill(_ rect: CGRect, _ radius: CGFloat, _ stops: [Int],
                     horizontal: Bool = false, texture: CGFloat = 0) {
        guard !rect.isEmpty, let c = UIGraphicsGetCurrentContext() else { return }
        c.saveGState()
        UIBezierPath(roundedRect: rect, cornerRadius: max(0, radius)).addClip()
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: stops.map { UIColor($0).cgColor } as CFArray, locations: nil)!
        let end = horizontal ? CGPoint(x: rect.maxX, y: rect.minY) : CGPoint(x: rect.minX, y: rect.maxY)
        c.drawLinearGradient(gradient, start: rect.origin, end: end, options: [])
        if texture > 0 {
            c.setAlpha(texture)
            grain.setFill()
            c.fill(rect)
        }
        c.restoreGState()
    }
}

final class SelectricChassisView: UIView {
    var layout: SelectricLayout? { didSet { if oldValue != layout { setNeedsDisplay() } } }

    override func draw(_ rect: CGRect) {
        guard let layout else { return }
        let r = layout.radius
        let face = bounds.insetBy(dx: 0, dy: layout.lip / 2).offsetBy(dx: 0, dy: -layout.lip / 2)
        Finish.fill(bounds, r, [0xc5bda9, 0xb4ab97, 0x9e9583], texture: 0.05)
        Finish.fill(face, r, [0xf5efdf, 0xd8d1bd, 0xc4bca8, 0xaba28f])
        Finish.fill(face.insetBy(dx: 1, dy: 1), r - 1, [0xebe5d3, 0xdad3c1, 0xcfc6b1], texture: 0.07)
        Finish.fill(face.insetBy(dx: 3, dy: 3), r - 3, [0xe3ddcd, 0xded7c6, 0xd9d1be], texture: 0.086)

        let h = layout.bar.height
        let inset = min(16, bounds.width * 0.033, h * 0.26)
        let groove = CGRect(x: inset, y: h * 0.325, width: bounds.width - 2 * inset, height: h * 0.675)
        Finish.fill(groove, groove.height / 2, [0x9d9481, 0xd4ccbb, 0xfffae9])
        let inner = groove.insetBy(dx: 1.5, dy: 1.3)
        Finish.fill(inner, inner.height / 2, [0xb5aa99, 0xe5ddd0, 0xe9e1d4, 0xe9e1d4, 0xe6ddcd], texture: 0.027)
        let slot = CGRect(x: bounds.midX - r * 0.8, y: face.maxY + layout.lip * 0.4,
                          width: r * 1.6, height: layout.lip * 0.2)
        Finish.fill(slot, slot.height / 2, [0x655d4c, 0xaca18e])
    }
}

/// Shared Cycles strips contain blank caps and a stationary socket. Native
/// legends can change page or shift state without loading another texture.
final class SelectricKeycapView: UIView {
    private enum Shape: String {
        case ivory, navy, home, shift, mode, globe, space
        case enter = "return"

        init(slot: Int) {
            switch slot {
            case 0, 9, 10, 11, 18: self = .navy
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
                // Preserve the full radius and drafted sides on wider hosts.
                return UIImage(cgImage: image, scale: 3, orientation: .up)
                    .resizableImage(withCapInsets: UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8),
                                    resizingMode: .stretch)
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

    private let frames: [UIImage]
    private let lower = UIImageView()
    private let upper = UIImageView()
    private let label = UILabel()
    private let icon = UIImageView()
    private var currentDepth: CGFloat = 0
    private var frameIndex = -1

    private init(shape: Shape, frames: [UIImage]) {
        self.frames = frames
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        for view in [lower, upper, label, icon] { addSubview(view) }
        label.textAlignment = .center
        let lightCap = shape == .ivory || shape == .home
        label.textColor = UIColor(lightCap ? 0x1b3043 : 0xf7f3eb)
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        icon.tintColor = label.textColor
        icon.contentMode = .scaleAspectFit
        layer.shadowColor = UIColor(0x30271c).cgColor
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(id: String, legend: String) {
        let symbol: String?
        switch id {
        case FunctionKeyID.shift: symbol = legend == "⇪" ? "capslock.fill" : "shift"
        case FunctionKeyID.delete: symbol = "delete.left"
        case FunctionKeyID.nextKeyboard: symbol = "globe"
        case FunctionKeyID.return: symbol = "return"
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
        let radius = min(side * 0.19, 6.5)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: radius).cgPath
        lower.frame = bounds.insetBy(dx: -0.68, dy: -0.68)
        upper.frame = lower.frame
        let multi = (label.text?.count ?? 0) > 1
        let size = min(27, side * 0.64, bounds.height * 0.53)
        label.font = .systemFont(ofSize: multi ? min(19, size * 0.78) : size, weight: .semibold)
        label.bounds.size = CGSize(width: max(1, bounds.width - 10), height: bounds.height)
        let iconSize = min(26, side * 0.48)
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
        let depth = currentDepth
        let phase = min(9, max(0, 1 + (depth < 0 ? depth / 0.065 : depth * 8)))
        let i = Int(phase)
        if frameIndex != i {
            lower.image = frames[i]
            upper.image = frames[min(9, i + 1)]
            frameIndex = i
        }
        upper.alpha = phase - CGFloat(i)
        // The fixed socket darkens in Cycles. The external penumbra collapses
        // towards the foot along the upper-left daylight direction.
        let above = max(0, 1 - depth)
        let scale = min(1.25, bounds.height / 40)
        layer.shadowOffset = CGSize(width: 1.45 * above * scale, height: 2.45 * above * scale)
        layer.shadowRadius = (0.42 + 1.8 * above) * scale
        layer.shadowOpacity = Float(0.065 + 0.28 * above)
        // The tilted top moves about 1.25 pt in the orthographic shot.
        label.center = CGPoint(x: bounds.midX, y: bounds.midY + (1.38 * depth - 0.25) * scale)
        icon.center = label.center
    }
}
