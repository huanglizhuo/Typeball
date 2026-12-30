import UIKit

final class SelectricKeybedView: UIView {
    private let bay = UIView()
    private let carriage = UIView()
    private let support: UIImageView
    private let ribbon: UIImageView
    let element: SelectricElement
    private let caps: [SelectricKeycapView]
    var sideKey = SelectricSideKey.globe {
        didSet {
            guard oldValue != sideKey else { return }
            applySideKey()
            setNeedsLayout()
        }
    }
    private(set) var secondRowCount = 9
    private(set) var layout = SelectricLayout.Keybed(size: .zero)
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
                assertionFailure("Missing Selectric window pass " + part)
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
        addSubview(bay)
        bay.addSubview(carriage)
        carriage.addSubview(support)
        carriage.addSubview(ribbon)
        carriage.addSubview(element)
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
        layout = SelectricLayout.Keybed(size: bounds.size, sideKey: sideKey, secondRowCount: secondRowCount)
        caps[SelectricLayout.Keybed.extraRow1Key].isHidden = secondRowCount != 10
        for (i, cap) in caps.enumerated() {
            cap.frame = layout.keys.indices.contains(i) ? layout.keys[i] : .zero
        }
        bay.frame = layout.bay
        carriage.frame = layout.carriage(at: fraction)
        support.bounds = carriage.bounds
        support.center = CGPoint(x: carriage.bounds.midX, y: carriage.bounds.midY)
        ribbon.bounds = carriage.bounds
        ribbon.center = support.center
        // 只加宽透明两侧，给放大镜两端轴承留位置。
        let frame = layout.elementFrame
        let width = 62 * (carriage.bounds.height / 56)
        element.frame = CGRect(x: frame.midX - width / 2, y: frame.minY, width: width, height: frame.height)
    }

    /// 键区坐标系里的镜筒外沿，含回弹余量。
    var loupeBounds: CGRect {
        let c = layout.carriage(at: fraction)
        let frame = layout.elementFrame
        let cx = layout.bay.minX + c.midX
        let cy = layout.bay.minY + c.minY + frame.midY
        let radius = frame.height * 0.33 + 2
        return CGRect(x: cx - radius, y: cy - radius, width: 2 * radius, height: 2 * radius)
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
            carriage.frame = layout.carriage(at: target)
        }
    }

    private func advanceCarriage(at now: CFTimeInterval) {
        guard let motion = move else { return }
        let duration = min(0.38, 0.105 + 0.275 * abs(motion.to - motion.from))
        let t = (now - motion.start) / duration
        if t >= 0, let cue = motion.cue {
            move?.cue = nil
            if t < 1 { element.onSound?(cue) }
        }
        fraction = motion.from + (motion.to - motion.from) * SelectricMotion.carriage(t)
        if t >= 1 {
            fraction = motion.to
            move = nil
        }
        carriage.frame = layout.carriage(at: fraction)
    }

    func render(depths: [Int: CGFloat], at now: CFTimeInterval) {
        element.advance(to: now)
        advanceCarriage(at: now)
        let unit = carriage.bounds.height / 56
        ribbon.transform = CGAffineTransform(translationX: 0, y: -3.85 * unit * element.ribbonLift)
        for (index, cap) in caps.enumerated() { cap.press(depths[index] ?? 0) }
    }
}
