import UIKit

private extension FuzzyPinyin {
    var title: String {
        switch self {
        case .zcs: return String(localized: "平翘舌 z/zh c/ch s/sh")
        case .nasal: return String(localized: "前后鼻音 an/ang en/eng in/ing")
        case .nl: return String(localized: "n / l 不分")
        }
    }
}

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
    var onAutoCorrect: ((Bool) -> Void)?
    var onMode: ((Bool) -> Void)?
    var onSound: ((Bool) -> Void)?
    var onHaptics: ((Bool) -> Void)?
    var onHoldForSymbols: ((Bool) -> Void)?
    var onKeyPreview: ((Bool) -> Void)?
    var onLearnsWords: ((Bool) -> Void)?
    var onFuzzy: ((Set<FuzzyPinyin>) -> Void)?
    /// 返回是否清除成功。
    var onClearWords: (() -> Bool)?
    var onClipboardHistory: ((Bool) -> Void)?
    var onOpenClipboard: (() -> Void)?
    /// 只有键盘扩展里有剪贴板列表。
    var showsClipboard = false {
        didSet { if oldValue != showsClipboard { list.reloadData() } }
    }
    let openClipboard = UIButton(type: .system)
    let clipboardHistory = UISwitch()
    private let clipboardNote = UILabel()
    private var clipboardTimer: Timer?
    private var clipboardRows: [UITableViewCell] = []
    private static var clipboardExplanation: String {
        String(localized: "开启后，用本键盘粘贴过的最近 20 条文字在本机保存 1 小时，置顶的一直保留。")
    }
    let clearWords = UIButton(type: .system)
    private static let clearTitle = String(localized: "清除已学词语")
    private var clearArmed = false
    private var clearTimer: Timer?
    private let learnsWords = UISwitch()
    private let fuzzy = FuzzyPinyin.allCases.map { _ in UISwitch() }
    private var chineseRows: [UITableViewCell] = []

    private let inApp: Bool
    private let appearance: Appearance?
    private let list = UITableView(frame: .zero, style: .insetGrouped)
    private let language = UISegmentedControl(items: [String(localized: "中文"), String(localized: "英文")])
    private let mode = UISegmentedControl(items: [String(localized: "直接输入"), String(localized: "逐键输入")])
    private let themes = UISegmentedControl(items: KeyboardTheme.allCases.map(\.title))
    private let autoSpace = UISwitch()
    private let autoCorrect = UISwitch()
    private let sound = UISwitch()
    private let haptics = UISwitch()
    private let keyPreview = UISwitch()
    private let holdForSymbols = UISwitch()
    private let soundNote = UILabel()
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
            for toggle in [autoSpace, sound, haptics, keyPreview, holdForSymbols, learnsWords] + fuzzy { toggle.onTintColor = appearance.action }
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
            title.text = String(localized: "键盘设置")
            title.maximumContentSizeCategory = .extraExtraExtraLarge
            title.accessibilityTraits = .header
            var config = UIButton.Configuration.plain()
            config.image = UIImage(systemName: "chevron.backward")
            back.configuration = config
            back.accessibilityLabel = String(localized: "返回键盘")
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
        autoCorrect.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            onAutoCorrect?(autoCorrect.isOn)
        }, for: .valueChanged)
        sound.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            onSound?(sound.isOn)
        }, for: .valueChanged)
        haptics.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            onHaptics?(haptics.isOn)
        }, for: .valueChanged)
        keyPreview.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            onKeyPreview?(keyPreview.isOn)
        }, for: .valueChanged)
        holdForSymbols.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            onHoldForSymbols?(holdForSymbols.isOn)
        }, for: .valueChanged)
        learnsWords.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            onLearnsWords?(learnsWords.isOn)
        }, for: .valueChanged)
        for toggle in fuzzy {
            toggle.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                onFuzzy?(Set(zip(FuzzyPinyin.allCases, fuzzy).filter { $0.1.isOn }.map(\.0)))
            }, for: .valueChanged)
        }
        clearWords.setTitle(Self.clearTitle, for: .normal)
        clearWords.titleLabel?.font = .preferredFont(forTextStyle: .body)
        clearWords.titleLabel?.adjustsFontForContentSizeCategory = true
        clearWords.titleLabel?.adjustsFontSizeToFitWidth = true
        clearWords.addAction(UIAction { [weak self] _ in self?.tapClearWords() }, for: .touchUpInside)
        chineseRows = [row(String(localized: "记住选过的词"), learnsWords), row(nil, clearWords)]
            + zip(FuzzyPinyin.allCases, fuzzy).map { row($0.title, $1) }
        openClipboard.setTitle(String(localized: "剪贴板"), for: .normal)
        openClipboard.titleLabel?.font = .preferredFont(forTextStyle: .body)
        openClipboard.titleLabel?.adjustsFontForContentSizeCategory = true
        openClipboard.addAction(UIAction { [weak self] _ in self?.onOpenClipboard?() }, for: .touchUpInside)
        clipboardHistory.addAction(UIAction { [weak self] _ in self?.tapClipboardHistory() }, for: .valueChanged)
        if let appearance { clipboardHistory.onTintColor = appearance.action }
        clipboardRows = [row(String(localized: "剪贴板历史"), clipboardHistory)]
        if !inApp { clipboardRows.insert(row(nil, openClipboard), at: 0) }
        calibration.setTitle(inApp ? String(localized: "校准系统键盘高度") : String(localized: "应用本次高度校准"), for: .normal)
        var input = [row(String(localized: "输入语言"), language), row(String(localized: "候选词补打"), mode), row(String(localized: "确认单词后加空格"), autoSpace), row(String(localized: "自动纠错"), autoCorrect), row(String(localized: "按键音"), sound)]
        if UIDevice.current.userInterfaceIdiom != .pad { input.append(row(String(localized: "按键震动"), haptics)) }
        input.append(row(String(localized: "按键预览"), keyPreview))
        input.append(row(String(localized: "长按输入符号"), holdForSymbols))
        let looks = [row(String(localized: "外观"), themes)]
        let calibrationRow = row(nil, calibration)
        cells = input + looks
        if inApp, appearance != nil {
            sections = [(String(localized: "外观"), looks), (String(localized: "输入与声音"), input), (String(localized: "剪贴板"), clipboardRows), (String(localized: "中文输入"), chineseRows), (String(localized: "工作台"), [calibrationRow])]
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
        // 最大几档字号下，分段控件放到标题下面，避免文字被截断。
        if control is UISegmentedControl, UITraitCollection.current.preferredContentSizeCategory.isAccessibilityCategory {
            stack.axis = .vertical
            stack.alignment = .fill
        }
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
        var content = stack
        if control === clipboardHistory {
            clipboardNote.font = .preferredFont(forTextStyle: .footnote)
            clipboardNote.adjustsFontForContentSizeCategory = true
            clipboardNote.textColor = appearance?.muted ?? .secondaryLabel
            clipboardNote.numberOfLines = 0
            clipboardNote.text = Self.clipboardExplanation
            content = UIStackView(arrangedSubviews: [stack, clipboardNote])
            content.axis = .vertical
            content.spacing = 4
        }
        if control === sound {
            soundNote.font = .preferredFont(forTextStyle: .footnote)
            soundNote.adjustsFontForContentSizeCategory = true
            soundNote.textColor = appearance?.muted ?? .secondaryLabel
            soundNote.numberOfLines = 0
            soundNote.isHidden = true
            content = UIStackView(arrangedSubviews: [stack, soundNote])
            content.axis = .vertical
            content.spacing = 4
        }
        content.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(content)
        let margins = cell.contentView.layoutMarginsGuide
        let inset: CGFloat = appearance != nil ? 13 : (inApp ? 8 : 5)
        let minHeight = cell.contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        minHeight.priority = .defaultHigh
        NSLayoutConstraint.activate([
            minHeight,
            content.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            content.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: inset),
            content.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -inset)
        ])
        return cell
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        if sections.isEmpty { return 3 }
        return showsCalibration ? sections.count : max(1, sections.count - 1)
    }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if !sections.isEmpty {
            return sections[section].rows.count
        }
        if section == 1 { return chineseRows.count }
        if section == 2 { return showsClipboard ? clipboardRows.count : 0 }
        return showsCalibration ? cells.count : max(0, cells.count - 1)
    }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if !sections.isEmpty { return sections[indexPath.section].rows[indexPath.row] }
        if indexPath.section == 1 { return chineseRows[indexPath.row] }
        if indexPath.section == 2 { return clipboardRows[indexPath.row] }
        // In the calibration field the action should be reachable even in the
        // short landscape input view.
        if showsCalibration && !inApp { return indexPath.row == 0 ? cells[cells.count - 1] : cells[indexPath.row - 1] }
        return cells[indexPath.row]
    }
    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard sections.isEmpty else { return sections[section].title }
        if section == 1 { return String(localized: "中文输入") }
        return section == 2 && showsClipboard ? String(localized: "剪贴板") : nil
    }
    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        let last = numberOfSections(in: tableView) - 1
        // 面板的说明紧跟第一组（音效开关在那里）。
        return section == (sections.isEmpty ? 0 : last) ? hint : nil
    }
    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        guard let appearance, let header = view as? UITableViewHeaderFooterView else { return }
        var content = header.contentConfiguration as? UIListContentConfiguration ?? header.defaultContentConfiguration()
        content.text = self.tableView(tableView, titleForHeaderInSection: section)
        content.textProperties.color = appearance.accent
        header.maximumContentSizeCategory = .accessibilityMedium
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
        autoCorrect.isOn = settings.autoCorrect
        sound.isOn = settings.soundEnabled
        haptics.isOn = settings.hapticsEnabled
        keyPreview.isOn = settings.keyPreviewEnabled
        holdForSymbols.isOn = settings.holdForSymbols
        learnsWords.isOn = settings.learnsWords
        cancelClipboardOff()
        clipboardHistory.isOn = settings.clipboardHistory
        for (group, toggle) in zip(FuzzyPinyin.allCases, fuzzy) { toggle.isOn = settings.fuzzyPinyin.contains(group) }
    }
    /// 关掉历史会删掉未置顶的内容，和清除一样要关两次。
    private func tapClipboardHistory() {
        if clipboardHistory.isOn { cancelClipboardOff(); onClipboardHistory?(true) }
        else if clipboardTimer != nil { cancelClipboardOff(); onClipboardHistory?(false) }
        else {
            clipboardHistory.setOn(true, animated: true)
            clipboardNote.text = String(localized: "再关一次确认：未置顶的记录会删除。")
            UIAccessibility.post(notification: .announcement, argument: clipboardNote.text)
            let timer = Timer(timeInterval: 3, repeats: false) { [weak self] _ in self?.cancelClipboardOff() }
            RunLoop.main.add(timer, forMode: .common)
            clipboardTimer = timer
            refreshRows()
        }
    }
    private func cancelClipboardOff() {
        guard clipboardTimer != nil else { return }
        clipboardTimer?.invalidate()
        clipboardTimer = nil
        clipboardNote.text = Self.clipboardExplanation
        refreshRows()
    }
    private func refreshRows() { list.beginUpdates(); list.endUpdates() }
    /// 清除要点两下：第一下只改标题，3 秒内再点才清。
    func tapClearWords() {
        if !clearArmed {
            clearArmed = true
            showClear(String(localized: "再点一次确认清除"), for: 3)
        } else {
            clearArmed = false
            showClear(onClearWords?() == true ? String(localized: "已清除") : String(localized: "清除失败，请重试"), for: 2)
        }
    }
    /// 离开页面时撤掉待确认状态。
    func cancelClear() {
        clearTimer?.invalidate()
        clearTimer = nil
        clearArmed = false
        setClearTitle(Self.clearTitle)
    }
    private func showClear(_ title: String, for seconds: TimeInterval) {
        clearTimer?.invalidate()
        setClearTitle(title)
        UIAccessibility.post(notification: .announcement, argument: title)
        let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in self?.cancelClear() }
        clearTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    private func setClearTitle(_ title: String) {
        UIView.performWithoutAnimation {
            clearWords.setTitle(title, for: .normal)
            clearWords.layoutIfNeeded()
        }
    }
    func setHint(_ text: String?) {
        guard hint != text else { return }
        hint = text
        list.reloadData()
    }
    /// 紧挨着声音开关的说明。
    func setSoundNote(_ text: String?) {
        guard soundNote.text != text else { return }
        soundNote.text = text
        soundNote.isHidden = text == nil
        list.reloadData()
    }
    func resetScroll() { list.setContentOffset(.zero, animated: false) }
}
