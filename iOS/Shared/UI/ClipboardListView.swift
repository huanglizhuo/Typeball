import UIKit

/// R32.2 剪贴板列表，开在候选网格的位置。内容只进标签，不进日志和无障碍标识。
final class ClipboardListView: UIView, UITableViewDataSource, UITableViewDelegate {
    var onPaste: ((String) -> Void)?
    var onPin: ((Bool, String) -> Void)?
    var onDelete: ((String) -> Void)?
    var onClearAll: (() -> Void)?
    var onEnableHistory: (() -> Void)?
    let close = UIButton(type: .system)
    let clearAll = UIButton(type: .system)
    let enableHistory = UIButton(type: .system)
    private let title = UILabel()
    private let empty = UILabel()
    private var showsEnableHistory = false
    private let list = UITableView(frame: .zero, style: .plain)
    private(set) var items: [ClipboardHistory.Item] = []
    private var clearTimer: Timer?

    private static let clearTitle = String(localized: "全部清除")

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = KeyboardColor.paper
        layer.cornerRadius = 8
        clipsToBounds = true
        accessibilityIdentifier = "clipboard.list"
        tintColor = KeyboardColor.ink
        title.text = String(localized: "剪贴板")
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        title.textColor = KeyboardColor.ink
        title.accessibilityTraits = .header
        close.setImage(UIImage(systemName: "xmark"), for: .normal)
        close.accessibilityLabel = String(localized: "返回键盘")
        clearAll.setTitle(Self.clearTitle, for: .normal)
        clearAll.titleLabel?.font = .systemFont(ofSize: 15)
        clearAll.addAction(UIAction { [weak self] _ in self?.tapClearAll() }, for: .touchUpInside)
        empty.textColor = KeyboardColor.ink
        empty.font = .systemFont(ofSize: 15)
        empty.textAlignment = .center
        empty.numberOfLines = 0
        var enableConfig = UIButton.Configuration.filled()
        enableConfig.title = String(localized: "开启剪贴板历史")
        enableConfig.baseBackgroundColor = KeyboardColor.pasteKey
        enableConfig.baseForegroundColor = KeyboardColor.functionLegend
        enableConfig.cornerStyle = .medium
        enableConfig.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16)
        enableConfig.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var updated = attributes
            updated.font = .systemFont(ofSize: 15, weight: .semibold)
            return updated
        }
        enableHistory.configuration = enableConfig
        enableHistory.accessibilityIdentifier = "clipboard.enableHistory"
        enableHistory.isHidden = true
        enableHistory.addAction(UIAction { [weak self] _ in self?.onEnableHistory?() }, for: .touchUpInside)
        list.backgroundColor = .clear
        list.dataSource = self
        list.delegate = self
        list.rowHeight = 48
        for view in [list, empty, enableHistory, title, close, clearAll] { addSubview(view) }
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ items: [ClipboardHistory.Item], history: Bool) {
        self.items = items
        empty.text = history ? String(localized: "还没有内容。用本键盘粘贴过的文字会出现在这里。")
            : String(localized: "剪贴板历史已关闭。可在键盘设置中开启。")
        empty.isHidden = !items.isEmpty
        showsEnableHistory = items.isEmpty && !history
        enableHistory.isHidden = !showsEnableHistory
        clearAll.isHidden = items.isEmpty
        cancelClear()
        list.reloadData()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let bar: CGFloat = 40
        close.frame = CGRect(x: 0, y: 0, width: 44, height: bar)
        title.frame = CGRect(x: 48, y: 0, width: bounds.width / 2 - 48, height: bar)
        let width = min(bounds.width / 2, ceil(clearAll.intrinsicContentSize.width) + 24)
        clearAll.frame = CGRect(x: bounds.width - width, y: 0, width: width, height: bar)
        list.frame = CGRect(x: 0, y: bar, width: bounds.width, height: max(0, bounds.height - bar))
        let content = list.frame.insetBy(dx: 16, dy: 8)
        if showsEnableHistory {
            let textSize = empty.sizeThatFits(CGSize(width: content.width, height: .greatestFiniteMagnitude))
            let buttonSize = enableHistory.sizeThatFits(CGSize(width: content.width, height: 44))
            let buttonHeight = max(44, buttonSize.height)
            let buttonWidth = min(content.width, max(120, buttonSize.width))
            let spacing: CGFloat = 12
            let totalHeight = textSize.height + spacing + buttonHeight
            let startY = content.midY - totalHeight / 2
            empty.frame = CGRect(x: content.minX, y: max(content.minY, startY), width: content.width, height: textSize.height)
            enableHistory.frame = CGRect(x: content.midX - buttonWidth / 2,
                                         y: empty.frame.maxY + spacing,
                                         width: buttonWidth, height: buttonHeight)
        } else {
            empty.frame = content
            enableHistory.frame = .zero
        }
    }

    /// 与清除已学词语一样点两下。
    private func tapClearAll() {
        guard clearTimer != nil else {
            setClearTitle(String(localized: "再点一次确认清除"))
            let timer = Timer(timeInterval: 3, repeats: false) { [weak self] _ in self?.cancelClear() }
            RunLoop.main.add(timer, forMode: .common)
            clearTimer = timer
            return
        }
        cancelClear()
        onClearAll?()
    }
    func cancelClear() {
        clearTimer?.invalidate()
        clearTimer = nil
        setClearTitle(Self.clearTitle)
    }
    private func setClearTitle(_ text: String) {
        clearAll.setTitle(text, for: .normal)
        UIAccessibility.post(notification: .announcement, argument: text)
        setNeedsLayout()
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = items[indexPath.row]
        let cell = UITableViewCell()
        cell.backgroundColor = .clear
        var content = cell.defaultContentConfiguration()
        content.text = String(item.text.prefix(200)).replacingOccurrences(of: "\n", with: "⏎")
        content.textProperties.numberOfLines = 2
        content.textProperties.font = .systemFont(ofSize: 15)
        content.textProperties.color = KeyboardColor.ink
        cell.contentConfiguration = content
        let pin = button(item.pinned ? "pin.fill" : "pin",
                         item.pinned ? String(localized: "取消置顶") : String(localized: "置顶")) { [weak self] in
            self?.onPin?(!item.pinned, item.text)
        }
        let delete = button("trash", String(localized: "删除")) { [weak self] in self?.onDelete?(item.text) }
        let buttons = UIStackView(arrangedSubviews: [pin, delete])
        buttons.frame = CGRect(x: 0, y: 0, width: 88, height: 44)
        buttons.distribution = .fillEqually
        cell.accessoryView = buttons
        return cell
    }
    private func button(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system, primaryAction: UIAction { _ in action() })
        button.setImage(UIImage(systemName: symbol), for: .normal)
        button.accessibilityLabel = label
        return button
    }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        onPaste?(items[indexPath.row].text)
    }
}
