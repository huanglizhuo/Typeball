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

    func configure(_ keys: KeyRow) {
        let labels = keys.isEmpty ? KeyboardLayout.rows(page: .letters).flatMap { $0 } : keys
        for i in caps.indices {
            let item = labels.indices.contains(i) ? labels[i] : (id: FunctionKeyID.language, label: "英")
            caps[i].configure(id: item.id, legend: item.label, hint: hints[item.id])
            centerFullwidthLabel(on: caps[i], legend: item.label)
        }
    }

    /// 全角标点按字宽居中会让字墨偏左；把字墨视觉中心移回键心。
    private func centerFullwidthLabel(on cap: UIView, legend: String) {
        guard let label = cap.subviews.compactMap({ $0 as? UILabel })
            .first(where: { $0.accessibilityIdentifier != "key.hint" }) else { return }
        let offset: CGFloat
        if ["（", "《", "【"].contains(legend) { offset = -4 }
        else if legend.count == 1, let scalar = legend.unicodeScalars.first, scalar.value >= 0x3000 { offset = 4.2 }
        else { offset = 0 }
        label.transform = CGAffineTransform(translationX: offset, y: 0)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layout = SelectricLayout.Keybed(size: bounds.size, sideKey: sideKey)
        for (i, cap) in caps.enumerated() {
            cap.frame = layout.keys.indices.contains(i) ? layout.keys[i] : .zero
        }
        bay.frame = layout.bay
        carriage.frame = layout.carriage(at: fraction)
        support.bounds = carriage.bounds
        support.center = CGPoint(x: carriage.bounds.midX, y: carriage.bounds.midY)
        ribbon.bounds = carriage.bounds
        ribbon.center = support.center
        element.frame = layout.elementFrame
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
