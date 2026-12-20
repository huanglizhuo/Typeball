import UIKit

/// A single camera pass carries the scale, platen and shaft. On a wide host
/// extend only bare metal between the end stops and the printed scale.
private final class SelectricTrack: UIView {
    private let plate: UIImage

    init(plate: UIImage) {
        self.plate = plate
        super.init(frame: .zero)
        contentMode = .redraw
        isOpaque = false
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        guard bounds.height > 0 else { return }
        let scale = bounds.height / 53
        let width = bounds.width / scale
        guard width > 414, let cg = plate.cgImage else {
            plate.draw(in: bounds)
            return
        }
        // Each of the 81 ticks is four design points apart. Keep labels
        // at their native aspect ratio, distributing only the empty gaps.
        let rulerHeight = 14
        let step = (width - 48) / 80
        func strip(x: Int, size: Int, to left: CGFloat, end: CGFloat, ruler: Bool) {
            let y = ruler ? 0 : rulerHeight
            let bottom = ruler ? rulerHeight : 53
            let region = CGRect(x: x * 4, y: y * 4, width: size * 4, height: (bottom - y) * 4)
            guard let slice = cg.cropping(to: region) else { return }
            func pixel(_ x: CGFloat) -> CGFloat {
                (x * scale * contentScaleFactor).rounded() / contentScaleFactor
            }
            let target = CGRect(x: pixel(left), y: pixel(CGFloat(y)),
                                width: pixel(end) - pixel(left),
                                height: pixel(CGFloat(bottom)) - pixel(CGFloat(y)))
            UIImage(cgImage: slice).draw(in: target)
        }
        strip(x: 0, size: 21, to: 0, end: 21, ruler: true)
        strip(x: 30, size: 1, to: 21, end: width - 21, ruler: true)
        for i in 0...80 {
            let tick = 24 + 4 * i
            let at = 24 + CGFloat(i) * step
            let half = i.isMultiple(of: 5) ? 3 : 1
            strip(x: tick - half, size: 2 * half, to: at - CGFloat(half), end: at + CGFloat(half), ruler: true)
        }
        strip(x: 347, size: 21, to: width - 21, end: width, ruler: true)
        strip(x: 0, size: 85, to: 0, end: 85, ruler: false)
        strip(x: 85, size: 198, to: 85, end: width - 85, ruler: false)
        strip(x: 283, size: 85, to: width - 85, end: width, ruler: false)
    }
}

final class SelectricKeybedView: UIView {
    private let bay = UIView()
    private let carriage = UIView()
    private let rails: SelectricTrack
    private let cast: UIImageView
    private let support: UIImageView
    private let contact: UIImageView
    private let ribbon: UIImageView
    private let fork: UIImageView
    let element: SelectricElement
    private let caps: [SelectricKeycapView]
    private(set) var layout = SelectricLayout.Keybed(size: .zero)
    private var fraction: CGFloat = 0.5
    private var move: (from: CGFloat, to: CGFloat, start: CFTimeInterval)?
    var isAnimating: Bool { move != nil || element.isAnimating }

    init(skin: TypewriterSkin) {
        func plate(_ part: String) -> UIImage {
            guard let url = skin.artwork("window-" + part, extension: "png"),
                  let image = UIImage(contentsOfFile: url.path) else {
                assertionFailure("Missing Selectric window pass " + part)
                return UIImage()
            }
            return image
        }
        rails = SelectricTrack(plate: plate("track"))
        cast = UIImageView(image: plate("cast"))
        support = UIImageView(image: plate("carrier"))
        contact = UIImageView(image: plate("contact"))
        ribbon = UIImageView(image: plate("ribbon"))
        fork = UIImageView(image: plate("fork"))
        caps = SelectricKeycapView.keybed(skin: skin)
        element = SelectricElement(skin: skin)
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        bay.clipsToBounds = true
        bay.backgroundColor = UIColor(white: 0.09, alpha: 1)
        addSubview(bay)
        bay.addSubview(rails)
        bay.addSubview(carriage)
        // The shaft receives the assembly shadow. The socket receives only
        // the ball shadow. Both fork arms occlude the real-time die edges.
        [cast, support, contact, ribbon, element, fork].forEach(carriage.addSubview)
        caps.forEach(addSubview)
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(_ keys: KeyRow) {
        let labels = keys.isEmpty ? KeyboardLayout.rows(page: .letters).flatMap { $0 } : keys
        for (key, cap) in zip(labels, caps) {
            cap.configure(id: key.id, legend: key.label)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layout = SelectricLayout.Keybed(size: bounds.size)
        for (cap, rect) in zip(caps, layout.keys) { cap.frame = rect }
        bay.frame = layout.bay
        bay.layer.cornerRadius = bay.bounds.height * 9.5 / 53
        rails.frame = bay.bounds
        carriage.frame = layout.carriage(at: fraction)
        for layer in [cast, support, contact, ribbon, fork] {
            layer.bounds = carriage.bounds
            layer.center = CGPoint(x: carriage.bounds.midX, y: carriage.bounds.midY)
        }
        element.frame = layout.elementFrame
        updateShadows()
    }

    func followCaret(_ value: CGFloat, animated: Bool) {
        let target = min(1, max(0, value))
        if animated && !UIAccessibility.isReduceMotionEnabled && window != nil {
            guard target != (move?.to ?? fraction) else { return }
            move = (fraction, target, CACurrentMediaTime())
        } else {
            move = nil
            fraction = target
            carriage.frame = layout.carriage(at: target)
        }
    }

    private func advanceCarriage(at now: CFTimeInterval) {
        guard let motion = move else { return }
        let t = (now - motion.start) / 0.108
        fraction = motion.from + (motion.to - motion.from) * SelectricMotion.carriage(t)
        if t >= 1 {
            fraction = motion.to
            move = nil
        }
        carriage.frame = layout.carriage(at: fraction)
    }

    private func updateShadows() {
        let seat = 1 - min(1, CGFloat(element.dropDepth) * 1.8)
        let impulse = element.strikeDepth
        let unit = bay.bounds.height / 53
        ribbon.transform = CGAffineTransform(translationX: 0, y: -2.6 * unit * max(0, impulse))
        contact.alpha = seat * (1 - 0.16 * impulse)
        contact.transform = CGAffineTransform(translationX: 0.34 * unit * impulse,
                                              y: -1.1 * unit * impulse)
        cast.alpha = 0.83 + 0.17 * seat
    }

    func render(depths: [Int: CGFloat], at now: CFTimeInterval) {
        advanceCarriage(at: now)
        element.advance(to: now)
        updateShadows()
        for (index, cap) in caps.enumerated() { cap.press(depths[index] ?? 0) }
    }
}
