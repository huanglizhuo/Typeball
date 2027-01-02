import UIKit

/// R69.3 九宫格的左列：没有拼音时是标点，有拼音时是正在定的那个音节的读法，点了就锁定它。
/// 原生 UIScrollView，每项是一个独立的象牙键帽；读屏自己会念每一项、也会滚它。
final class ReadingStripView: UIScrollView, UIScrollViewDelegate {
    var onReading: ((Int) -> Void)?
    /// R69.5：左列键落指（帽、键 id、读法的动作；标点没有动作）。返回的闭包抬手（true）或取消（false）。
    var onPress: ((SelectricKeycapView, String, String?, (() -> Void)?) -> (Bool) -> Void)?

    /// R69.3：没有拼音时的标点，点一个等于按 26 键的同一个标点键。
    private static let punctuation = ["，", "。", "？", "！", "：", "；", "…"]
    /// R52：帽图四周的投影余量，裁剪区向外扩这么多。
    private static let shadow = UIEdgeInsets(top: 2, left: 3, bottom: 6, right: 3)
    private static let fadeHeight: CGFloat = 12

    private let makeCap: () -> SelectricKeycapView
    /// 键只增不删：按着的那个被移走就收不到抬手了。多出来的藏起来。
    private var keys: [StripKey] = []
    private var items = ReadingStripView.punctuation
    private var showingReadings = false
    private var strip = CGRect.zero
    private var item: CGFloat = 0
    private var gap: CGFloat = 0
    private var count = 0
    private var hitWidth: CGFloat = 0
    private var unit: CGFloat = 1
    private var landscape = false
    private let fade = CAGradientLayer()

    private var step: CGFloat { item + gap }
    private var maxOffset: CGFloat { CGFloat(max(0, max(items.count, count) - count)) * step }

    init(makeCap: @escaping () -> SelectricKeycapView) {
        self.makeCap = makeCap
        super.init(frame: .zero)
        delegate = self
        // 落指立即下沉，不等滚动判定；拖起来了再取消。
        delaysContentTouches = false
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        accessibilityLabel = String(localized: "标点或读法")
        // 键盘扩展里系统会给滚动内容加边缘模糊，整列都会糊掉（同 CandidateList）。
        if #available(iOS 26.0, *) {
            for edge in [topEdgeEffect, bottomEdgeEffect, leftEdgeEffect, rightEdgeEffect] { edge.isHidden = true }
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    /// 在键上停一下再拖也要能滚：UIScrollView 默认不取消 UIControl 的触摸。
    override func touchesShouldCancel(in view: UIView) -> Bool { true }

    /// 裁剪区比左列大出投影余量；点按区仍只到首尾帽外半条缝、右到与字母键之间那条缝的中间。
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        CGRect(x: Self.shadow.left, y: Self.shadow.top - gap / 2, width: hitWidth, height: strip.height + gap)
            .contains(CGPoint(x: point.x - bounds.minX, y: point.y - bounds.minY))
    }

    override var isHidden: Bool {
        didSet { if isHidden { cancelPresses() } }
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { cancelPresses() }
    }

    private func cancelPresses() {
        for key in keys { key.end(commit: false) }
    }

    /// 空的读法显示标点。内容没变就不动；变了从顶部开始。
    func setReadings(_ readings: [String]) {
        let next = readings.isEmpty ? Self.punctuation : readings
        guard next != items else { return }
        cancelPresses()
        items = next
        showingReadings = !readings.isEmpty
        rebuild()
    }

    /// strip 是左列（父视图坐标），hitWidth 从它的左缘量到缝的中间。尺寸变了就是转了屏：回到顶部。
    func place(strip: CGRect, hitWidth: CGFloat, item: CGFloat, gap: CGFloat, count: Int,
               unit: CGFloat, landscape: Bool) {
        guard strip != self.strip || hitWidth != self.hitWidth || item != self.item || gap != self.gap
            || count != self.count || unit != self.unit || landscape != self.landscape else { return }
        cancelPresses()
        self.strip = strip
        self.hitWidth = hitWidth
        self.item = item
        self.gap = gap
        self.count = count
        self.unit = unit
        self.landscape = landscape
        frame = CGRect(x: strip.minX - Self.shadow.left, y: strip.minY - Self.shadow.top,
                       width: Self.shadow.left + max(hitWidth, strip.width + Self.shadow.right),
                       height: strip.height + Self.shadow.top + Self.shadow.bottom)
        rebuild()
    }

    /// 键复用：不足一屏补空白帽。帽图由键区的帽共用，换内容只换字。
    private func rebuild() {
        guard count > 0 else { return }
        let shown = max(items.count, count)
        while keys.count < shown {
            let key = StripKey(cap: makeCap())
            let index = keys.count
            key.onPress = { [weak self] in self?.press(index) }
            key.accessibilityIdentifier = "readings.\(index)"
            keys.append(key)
            addSubview(key)
        }
        for (index, key) in keys.enumerated() {
            key.isHidden = index >= shown
            let text = index < items.count ? items[index] : ""
            key.cap.setLegendStyle(scale: unit, landscape: landscape)
            key.cap.wordSize = showingReadings
            key.cap.configure(id: "strip", legend: text)
            // R69.3：第 0 项是正在用的读法，其余稍浅。
            if showingReadings && index > 0 { key.cap.setLegendColor(KeyboardColor.hintLegend) }
            key.isAccessibilityElement = !text.isEmpty
            key.accessibilityLabel = text
            key.accessibilityTraits = showingReadings && index == 0 ? [.button, .selected] : .button
            key.frame = CGRect(x: Self.shadow.left, y: Self.shadow.top + CGFloat(index) * step - gap / 2,
                               width: hitWidth, height: step)
            key.cap.frame = CGRect(x: 0, y: gap / 2, width: strip.width, height: item)
        }
        contentSize = CGSize(width: bounds.width,
                             height: Self.shadow.top + CGFloat(shown) * step - gap + Self.shadow.bottom)
        // The list changed shape: start at the top.
        setContentOffset(.zero, animated: false)
        setNeedsLayout()
    }

    private func press(_ index: Int) -> ((Bool) -> Void)? {
        guard items.indices.contains(index) else { return nil }
        let text = items[index]
        // 落指会先提交按着的字母键，读法表可能随之换过：抬手时按字找。
        let action: (() -> Void)? = !showingReadings ? nil : { [weak self] in
            guard let self, let now = self.items.firstIndex(of: text) else { return }
            self.onReading?(now)
        }
        // 读法键出首字母的声音；有动作的键不转球也不敲。
        return onPress?(keys[index].cap, showingReadings ? "reading" : text,
                        showingReadings ? String(text.prefix(1)) : nil, action)
    }

    /// 上、下还有内容且正在滚动或未整帽对齐时，两端渐隐；静止停在整帽位置时移除遮罩，
    /// 同时隐藏可见窗口外的键帽绘制，避免第 5 颗（或上一颗）键帽探入投影余量区露出一条白边。
    override func layoutSubviews() {
        super.layoutSubviews()
        let snappedY = snapped(contentOffset.y)
        let moving = isDragging || isDecelerating || abs(contentOffset.y - snappedY) > 0.5
        let above = contentOffset.y > 0.5, below = contentOffset.y < maxOffset - 0.5
        let first = step > 0 ? Int((snappedY / step).rounded()) : 0
        let visibleRange = first..<(first + count)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, key) in keys.enumerated() where !key.isHidden {
            key.cap.isHidden = !moving && !visibleRange.contains(index)
        }
        if moving && (above || below) && bounds.height > 0 {
            let solid = UIColor.black.cgColor, clear = UIColor.clear.cgColor
            // 渐隐落在帽面上：从左列的上下缘量起，投影余量算在外面。
            let top = Self.shadow.top, bottom = top + strip.height
            fade.frame = bounds
            fade.colors = [above ? clear : solid, above ? clear : solid, solid,
                           solid, below ? clear : solid, below ? clear : solid]
            fade.locations = [0, top, top + Self.fadeHeight, bottom - Self.fadeHeight, bottom, bounds.height]
                .map { NSNumber(value: Double($0 / bounds.height)) }
            layer.mask = fade
        } else {
            layer.mask = nil
        }
        CATransaction.commit()
    }

    // MARK: - 停下时整帽对齐

    private func snapped(_ y: CGFloat) -> CGFloat {
        guard step > 0 else { return 0 }
        return min(max(0, (y / step).rounded() * step), maxOffset)
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        setNeedsLayout()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        setNeedsLayout()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        setNeedsLayout()
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        setNeedsLayout()
    }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                   targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        targetContentOffset.pointee.y = snapped(targetContentOffset.pointee.y)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { setContentOffset(CGPoint(x: 0, y: snapped(contentOffset.y)), animated: true) }
        setNeedsLayout()
    }
}

/// 左列的一项：一个键帽加上它上下各半条缝的点按区。
private final class StripKey: UIControl {
    let cap: SelectricKeycapView
    var onPress: (() -> ((Bool) -> Void)?)?
    private var release: ((Bool) -> Void)?

    init(cap: SelectricKeycapView) {
        self.cap = cap
        super.init(frame: .zero)
        addSubview(cap)
        addAction(UIAction { [weak self] _ in self?.begin() }, for: .touchDown)
        addAction(UIAction { [weak self] _ in self?.end(commit: true) }, for: .touchUpInside)
        addAction(UIAction { [weak self] _ in self?.end(commit: false) }, for: [.touchUpOutside, .touchCancel])
    }
    required init?(coder: NSCoder) { fatalError() }

    private func begin() {
        end(commit: false)
        release = onPress?()
    }

    func end(commit: Bool) {
        let release = release
        self.release = nil
        release?(commit)
    }

    /// 读屏激活一次完成整个按键。
    override func accessibilityActivate() -> Bool {
        begin()
        end(commit: true)
        return true
    }
}
