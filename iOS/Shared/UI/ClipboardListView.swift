import UIKit

/// R32.2 剪贴板列表，开在候选网格的位置。内容只进标签，不进日志和无障碍标识。
final class ClipboardListView: UIView, UITableViewDataSource, UITableViewDelegate {
    var onPaste: ((String) -> Void)?
    var onPin: ((Bool, String) -> Void)?
    var onDelete: ((String) -> Void)?
    var onClearAll: (() -> Void)?
    let close = UIButton(type: .system)
    let clearAll = UIButton(type: .system)
    private let title = UILabel()
    private let empty = UILabel()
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
        list.backgroundColor = .clear
        list.dataSource = self
        list.delegate = self
        list.rowHeight = 48
        for view in [list, empty, title, close, clearAll] { addSubview(view) }
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ items: [ClipboardHistory.Item], history: Bool) {
        self.items = items
        empty.text = history ? String(localized: "还没有内容。用本键盘粘贴过的文字会出现在这里。")
            : String(localized: "剪贴板历史已关闭。可在键盘设置中开启。")
        empty.isHidden = !items.isEmpty
        clearAll.isHidden = items.isEmpty
        cancelClear()
        list.reloadData()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let bar: CGFloat = 40
        close.frame = CGRect(x: 0, y: 0, width: 44, height: bar)
        title.frame = CGRect(x: 48, y: 0, width: bounds.width / 2 - 48, height: bar)
        let width = min(bounds.width / 2, ceil(clearAll.intrinsicContentSize.width) + 24)
        clearAll.frame = CGRect(x: bounds.width - width, y: 0, width: width, height: bar)
        list.frame = CGRect(x: 0, y: bar, width: bounds.width, height: max(0, bounds.height - bar))
        empty.frame = list.frame.insetBy(dx: 16, dy: 0)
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
