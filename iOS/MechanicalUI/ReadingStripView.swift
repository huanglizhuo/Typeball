import UIKit

/// R69.3 九宫格的左列：没有拼音时是标点，有拼音时是正在定的那个音节的读法，点了就锁定它。
/// 原生 UIScrollView，读屏自己会念每一项、也会滚它；标签复用，不存别的东西（扩展的内存上限 77 MB）。
final class ReadingStripView: UIScrollView {
    var onReading: ((Int) -> Void)?
    /// 点了一个标点，如同按了 26 键的同一个标点键。
    var onPunctuation: ((String) -> Void)?
    /// 铭文随键盘宽缩放（R53），同键帽。
    var unit: CGFloat = 1 {
        didSet {
            guard unit != oldValue else { return }
            for row in rows { fit(row.titleLabel) }
        }
    }
    /// 右侧留给它与首列键之间那条缝的一半：缝里的点归近的一侧。
    var rightInset: CGFloat = 0 {
        didSet { if rightInset != oldValue { setNeedsLayout() } }
    }

    private var rows: [UIButton] = []
    private var items = ReadingStripView.punctuation
    private var showingReadings = false
    private var itemHeight: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        accessibilityLabel = String(localized: "标点或读法")
        // 键盘扩展里系统会给滚动内容加边缘模糊，整列都会糊掉（同 CandidateList）。
        if #available(iOS 26.0, *) {
            for edge in [topEdgeEffect, bottomEdgeEffect, leftEdgeEffect, rightEdgeEffect] { edge.isHidden = true }
        }
        rebuild()
    }
    required init?(coder: NSCoder) { fatalError() }

    /// 在按钮上停一下再拖也要能滚：UIScrollView 默认不取消 UIControl 的触摸。
    override func touchesShouldCancel(in view: UIView) -> Bool { true }

    /// 空的读法显示标点。内容没变就不动；变了从顶部开始。
    func setReadings(_ readings: [String]) {
        let next = readings.isEmpty ? Self.punctuation : readings
        guard next != items else { return }
        items = next
        showingReadings = !readings.isEmpty
        rebuild()
    }

    /// R69.11：每项的高度随左列的框给出（横屏是一行键）。换了就是转了屏：各项跟着变，左列回到顶部。
    func setItemHeight(_ height: CGFloat) {
        guard height > 0, height != itemHeight else { return }
        itemHeight = height
        setContentOffset(.zero, animated: false)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // 两侧各留 2，字不贴着帽边。
        let width = max(0, bounds.width - rightInset - 4)
        for (index, row) in rows.enumerated() {
            row.frame = CGRect(x: 2, y: CGFloat(index) * itemHeight, width: width, height: itemHeight)
        }
        contentSize = CGSize(width: bounds.width, height: CGFloat(rows.count) * itemHeight)
    }

    /// 行复用：只换字就只重画，数目变了才重排。
    private func rebuild() {
        while rows.count < items.count {
            let index = rows.count
            // .system 换字时会淡一下，左列每按一个键都换；.custom 立刻换，按下靠高亮色看得出。
            let row = UIButton(type: .custom)
            row.setTitleColor(KeyboardColor.letterLegend, for: .normal)
            row.setTitleColor(KeyboardColor.readingHighlight, for: .highlighted)
            row.accessibilityIdentifier = "readings.\(index)"
            row.addAction(UIAction { [weak self] _ in self?.tapped(index) }, for: .touchUpInside)
            rows.append(row)
            addSubview(row)
        }
        while rows.count > items.count { rows.removeLast().removeFromSuperview() }
        for (index, row) in rows.enumerated() {
            row.setTitle(items[index], for: .normal)
            row.accessibilityLabel = items[index]
            fit(row.titleLabel)
        }
        // The list changed shape: start at the top.
        setContentOffset(.zero, animated: false)
        setNeedsLayout()
    }

    /// 长读法（zhuang、shuang）在窄手机上放不下就缩字号，只一行，不截中间。
    private func fit(_ label: UILabel?) {
        label?.font = .systemFont(ofSize: 17 * unit, weight: .medium)
        label?.adjustsFontSizeToFitWidth = true
        label?.minimumScaleFactor = 0.6
        label?.numberOfLines = 1
        label?.lineBreakMode = .byClipping
    }

    private func tapped(_ index: Int) {
        guard items.indices.contains(index) else { return }
        if showingReadings { onReading?(index) } else { onPunctuation?(items[index]) }
    }

    /// R69.3：没有拼音时的标点，点一个等于按 26 键的同一个标点键。
    private static let punctuation = ["，", "。", "？", "！", "、", "：", "；", "…"]
}
