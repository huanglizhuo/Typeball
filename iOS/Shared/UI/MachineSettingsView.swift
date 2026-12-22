import UIKit

/// The app supplies its navigation bar. Inside an input view the toolbar stays
/// pinned while the same preferences list scrolls, including in landscape.
final class MachineSettingsView: UIView, UITableViewDataSource, UITableViewDelegate {
    struct Appearance {
        let page, paper, ink, muted, rule, action, accent, keyFace, keyInk: UIColor
    }

    let back = UIButton(type: .system)
    let calibration = UIButton(type: .system)
    var onLanguage: ((InputLanguage) -> Void)?
    var onTheme: ((KeyboardTheme) -> Void)?
    var onAutoSpace: ((Bool) -> Void)?
    var onMode: ((Bool) -> Void)?
    var onSound: ((Bool) -> Void)?

    private let inApp: Bool
    private let appearance: Appearance?
    private let list = UITableView(frame: .zero, style: .insetGrouped)
    private let language = UISegmentedControl(items: ["中文", "英文"])
    private let mode = UISegmentedControl(items: ["直接输入", "逐键输入"])
    private let themes = UISegmentedControl(items: KeyboardTheme.allCases.map(\.title))
    private let autoSpace = UISwitch()
    private let sound = UISwitch()
    private var cells: [UITableViewCell] = []
    private var sections: [(title: String, rows: [UITableViewCell])] = []
    private var hint: String?

    var showsCalibration = false {
        didSet { if oldValue != showsCalibration { list.reloadData() } }
    }
    var bottomClearance: CGFloat = 0 {
        didSet {
            if oldValue != bottomClearance {
                list.contentInset.bottom = bottomClearance
            }
        }
    }

    init(inApp: Bool, appearance: Appearance? = nil) {
        self.inApp = inApp
        self.appearance = appearance
        super.init(frame: .zero)
        backgroundColor = inApp ? .systemGroupedBackground : .clear
        list.backgroundColor = .clear
        list.rowHeight = UITableView.automaticDimension
        list.estimatedRowHeight = 48
        list.contentInsetAdjustmentBehavior = .never
        list.dataSource = self
        if let appearance {
            backgroundColor = appearance.page
            tintColor = appearance.action
            list.delegate = self
            list.separatorColor = appearance.rule
            list.estimatedRowHeight = 62
            for toggle in [autoSpace, sound] { toggle.onTintColor = appearance.action }
            for selector in [language, mode, themes] {
                selector.backgroundColor = appearance.page
                selector.selectedSegmentTintColor = appearance.keyFace
                selector.setTitleTextAttributes([.foregroundColor: appearance.ink], for: .normal)
                selector.setTitleTextAttributes([.foregroundColor: appearance.keyInk], for: .selected)
            }
        }
        list.translatesAutoresizingMaskIntoConstraints = false
        addSubview(list)
        var listTop = safeAreaLayoutGuide.topAnchor
        if !inApp {
            let title = UILabel()
            title.font = .preferredFont(forTextStyle: .headline)
            title.adjustsFontForContentSizeCategory = true
            title.text = "键盘设置"
            title.accessibilityTraits = .header
            var config = UIButton.Configuration.plain()
            config.image = UIImage(systemName: "chevron.backward")
            back.configuration = config
            back.accessibilityLabel = "返回键盘"
            for item in [back, title] {
                addSubview(item)
                item.translatesAutoresizingMaskIntoConstraints = false
            }
            NSLayoutConstraint.activate([
                back.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 4),
                back.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
                back.widthAnchor.constraint(equalToConstant: 44),
                back.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
                title.centerXAnchor.constraint(equalTo: centerXAnchor),
                title.centerYAnchor.constraint(equalTo: back.centerYAnchor)
            ])
            listTop = back.bottomAnchor
        }
        NSLayoutConstraint.activate([
            list.topAnchor.constraint(equalTo: listTop),
            list.bottomAnchor.constraint(equalTo: inApp ? safeAreaLayoutGuide.bottomAnchor : bottomAnchor),
            list.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor)
        ])
        if !inApp { list.tableHeaderView = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1)) }

        language.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            onLanguage?(language.selectedSegmentIndex == 0 ? .chinese : .english)
        }, for: .valueChanged)
        mode.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            onMode?(mode.selectedSegmentIndex == 1)
        }, for: .valueChanged)
        themes.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            onTheme?(KeyboardTheme.allCases[themes.selectedSegmentIndex])
        }, for: .valueChanged)
        autoSpace.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            onAutoSpace?(autoSpace.isOn)
        }, for: .valueChanged)
        sound.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            onSound?(sound.isOn)
        }, for: .valueChanged)
        calibration.setTitle(inApp ? "校准系统键盘高度" : "应用本次高度校准", for: .normal)
        let input = [row("输入语言", language), row("候选词补打", mode), row("确认单词后加空格", autoSpace), row("击键音效", sound)]
        let looks = [row("外观", themes)]
        let calibrationRow = row(nil, calibration)
        cells = input + looks
        if inApp, appearance != nil {
            sections = [("外观", looks), ("输入与声音", input), ("工作台", [calibrationRow])]
        }
        cells.append(calibrationRow)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func row(_ title: String?, _ control: UIView) -> UITableViewCell {
        let cell = UITableViewCell()
        if let appearance { cell.backgroundColor = appearance.paper }
        cell.selectionStyle = .none
        let stack = UIStackView()
        stack.spacing = 8
        stack.alignment = .center
        if let title {
            let label = UILabel()
            label.text = title
            label.font = .preferredFont(forTextStyle: .body)
            if let appearance { label.textColor = appearance.ink }
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
            label.setContentHuggingPriority(.defaultLow, for: .horizontal)
            stack.addArrangedSubview(label)
            if control is UIControl { control.accessibilityLabel = title }
        }
        control.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        stack.addArrangedSubview(control)
        stack.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(stack)
        let margins = cell.contentView.layoutMarginsGuide
        let inset: CGFloat = appearance != nil ? 13 : (inApp ? 8 : 5)
        let minHeight = cell.contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        minHeight.priority = .defaultHigh
        NSLayoutConstraint.activate([
            minHeight,
            stack.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            stack.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: inset),
            stack.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -inset)
        ])
        return cell
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        if sections.isEmpty { return 1 }
        return showsCalibration ? sections.count : max(1, sections.count - 1)
    }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if !sections.isEmpty {
            return sections[section].rows.count
        }
        return showsCalibration ? cells.count : max(0, cells.count - 1)
    }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if !sections.isEmpty { return sections[indexPath.section].rows[indexPath.row] }
        // In the calibration field the action should be reachable even in the
        // short landscape input view.
        if showsCalibration && !inApp { return indexPath.row == 0 ? cells[cells.count - 1] : cells[indexPath.row - 1] }
        return cells[indexPath.row]
    }
    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        sections.isEmpty ? nil : sections[section].title
    }
    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        let last = numberOfSections(in: tableView) - 1
        return sections.isEmpty || section == last ? hint : nil
    }
    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        guard let appearance, let header = view as? UITableViewHeaderFooterView else { return }
        var content = header.contentConfiguration as? UIListContentConfiguration ?? header.defaultContentConfiguration()
        content.text = self.tableView(tableView, titleForHeaderInSection: section)
        content.textProperties.color = appearance.accent
        header.contentConfiguration = content
    }
    func tableView(_ tableView: UITableView, willDisplayFooterView view: UIView, forSection section: Int) {
        guard let appearance, let footer = view as? UITableViewHeaderFooterView else { return }
        var content = footer.contentConfiguration as? UIListContentConfiguration ?? footer.defaultContentConfiguration()
        content.text = self.tableView(tableView, titleForFooterInSection: section)
        content.textProperties.color = appearance.muted
        footer.contentConfiguration = content
    }
    func display(_ settings: KeyboardSettings) {
        backgroundColor = appearance?.page ?? .systemGroupedBackground
        language.selectedSegmentIndex = settings.language == .chinese ? 0 : 1
        mode.selectedSegmentIndex = settings.animatesCompletions ? 1 : 0
        themes.selectedSegmentIndex = KeyboardTheme.allCases.firstIndex(of: settings.theme) ?? 0
        autoSpace.isOn = settings.automaticWordSpace
        sound.isOn = settings.soundEnabled
    }
    func setHint(_ text: String?) {
        guard hint != text else { return }
        hint = text
        list.reloadData()
    }
    func resetScroll() { list.setContentOffset(.zero, animated: false) }
}
