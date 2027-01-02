import UIKit

private extension FuzzyPinyin {
    var title: String {
        switch self {
        case .zcs: return String(localized: "平翘舌 z/zh c/ch s/sh")
        case .nasal: return String(localized: "前后鼻音 an/ang en/eng in/ing")
        case .nl: return String(localized: "n / l 不分")
        case .fh: return String(localized: "f / h 不分")
        case .rl: return String(localized: "r / l 不分")
        }
    }
}

private extension PinyinScheme {
    var title: String {
        switch self {
        case .full: return String(localized: "全拼")
        case .xiaohe: return String(localized: "小鹤双拼")
        case .zrm: return String(localized: "自然码双拼")
        case .ms: return String(localized: "微软双拼")
        case .sogou: return String(localized: "搜狗双拼")
        }
    }
}

/// 设置项改动的出口。键盘里由容器持有，面板直接调用。
final class SettingsActions {
    var onLanguage: ((InputLanguage) -> Void)?
    var onTheme: ((KeyboardTheme) -> Void)?
    var onAutoSpace: ((Bool) -> Void)?
    var onAutoCorrect: ((Bool) -> Void)?
    var onMode: ((Bool) -> Void)?
    var onSound: ((Bool) -> Void)?
    var onHaptics: ((Bool) -> Void)?
    var onHoldForSymbols: ((Bool) -> Void)?
    var onNumberHintsOnly: ((Bool) -> Void)?
    var onKeyPreview: ((Bool) -> Void)?
    var onLoupe: ((Bool) -> Void)?
    var onLearnsWords: ((Bool) -> Void)?
    var onFuzzy: ((Set<FuzzyPinyin>) -> Void)?
    /// R69：中文键盘改用九宫格（true）或全键盘。
    var onNineKey: ((Bool) -> Void)?
    var onPinyinScheme: ((PinyinScheme) -> Void)?
    var onEmojiSuggestions: ((Bool) -> Void)?
    /// 清除已学词语；引擎可能还在加载，是否成功经回调给出。
    var onClearWords: ((@escaping (Bool) -> Void) -> Void)?
    var onClipboardHistory: ((Bool) -> Void)?
    var onOpenClipboard: (() -> Void)?
    var onOpenGestures: (() -> Void)?
    var onOpenPrivacy: (() -> Void)?
    var onOpenAbout: (() -> Void)?
}

/// The app supplies its navigation bar. Inside an input view the toolbar stays
/// pinned while the same preferences list scrolls, including in landscape.
final class MachineSettingsView: UIView, UITableViewDataSource, UITableViewDelegate {
    private enum GroupKind { case quick, looks, input, feedback, clipboard, chinese, fuzzy, calibration, links }
    private struct Group {
        let kind: GroupKind
        let title: String?
        let rows: [UITableViewCell]
    }

    let back = UIButton(type: .system)
    let calibration = UIButton(type: .system)
    let actions: SettingsActions
    /// 只有键盘扩展里有剪贴板列表。
    var showsClipboard = false {
        didSet {
            if oldValue != showsClipboard {
                quickClipboard.isHidden = !showsClipboard
                list.reloadData()
            }
        }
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
    private let emojiSuggestions = UISwitch()
    private let fuzzy = FuzzyPinyin.allCases.map { _ in UISwitch() }
    /// R69：中文键盘全键盘或九宫格。
    private let chineseKeyboard = UISegmentedControl(items: [String(localized: "全键盘"), String(localized: "九宫格")])
    private var selectedScheme: PinyinScheme = .full
    private var schemeEnabled = true
    private var schemeHeaderRow: UITableViewCell?
    private var schemeRows: [UITableViewCell] = []

    private let inApp: Bool
    private let list = UITableView(frame: .zero, style: .insetGrouped)
    private let language = UISegmentedControl(items: [String(localized: "中文"), String(localized: "英文")])
    private let themes = UISegmentedControl(items: KeyboardTheme.allCases.map(\.title))
    private let autoSpace = UISwitch()
    private let autoCorrect = UISwitch()
    private let sound = UISwitch()
    private let haptics = UISwitch()
    private let keyPreview = UISwitch()
    private let loupe = UISwitch()
    private let holdForSymbols = UISwitch()
    private let numberHintsOnly = UISwitch()
    private let soundNote = UILabel()
    private let autoSpaceNote = UILabel()
    private lazy var gesturesRow = linkRow(String(localized: "手势与技巧"), identifier: "settings.gestures")
    private lazy var privacyRow = linkRow(String(localized: "隐私"), identifier: "settings.privacy")
    private lazy var aboutRow = linkRow(String(localized: "关于"), identifier: "settings.about")
    private lazy var calibrationCell = row(nil, calibration)
    let quickSound = UIButton(type: .system)
    let quickHaptics = UIButton(type: .system)
    let quickLayout = UIButton(type: .system)
    let quickClipboard = UIButton(type: .system)
    let quickTheme = UIButton(type: .system)
    private lazy var quickCell = makeQuickCell()
    private var soundRestricted = false
    private var currentTheme = KeyboardTheme.system
    private var groups: [Group] = []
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

    init(inApp: Bool, actions: SettingsActions = SettingsActions()) {
        self.actions = actions
        self.inApp = inApp
        super.init(frame: .zero)
        backgroundColor = .systemGroupedBackground
        list.backgroundColor = .clear
        list.separatorInset = UIEdgeInsets(top: 0, left: Self.rowInset, bottom: 0, right: 0)
        list.rowHeight = UITableView.automaticDimension
        list.estimatedRowHeight = 62
        list.contentInsetAdjustmentBehavior = .never
        list.dataSource = self
        list.delegate = self

        list.translatesAutoresizingMaskIntoConstraints = false
        addSubview(list)
        var listTop = safeAreaLayoutGuide.topAnchor
        if !inApp {
            let title = UILabel()
            title.font = .preferredFont(forTextStyle: .headline)
            title.adjustsFontForContentSizeCategory = true
            title.textColor = .label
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

        on(language) { $0.actions.onLanguage?($0.language.selectedSegmentIndex == 0 ? .chinese : .english) }
        on(themes) {
            $0.currentTheme = KeyboardTheme.allCases[$0.themes.selectedSegmentIndex]
            $0.updateQuickControls()
            $0.actions.onTheme?($0.currentTheme)
        }
        on(autoSpace) { $0.actions.onAutoSpace?($0.autoSpace.isOn) }
        on(autoCorrect) { $0.actions.onAutoCorrect?($0.autoCorrect.isOn) }
        on(sound) {
            $0.updateQuickControls()
            $0.actions.onSound?($0.sound.isOn)
        }
        on(haptics) {
            $0.updateQuickControls()
            $0.actions.onHaptics?($0.haptics.isOn)
        }
        on(keyPreview) { $0.actions.onKeyPreview?($0.keyPreview.isOn) }
        on(loupe) { $0.actions.onLoupe?($0.loupe.isOn) }
        on(holdForSymbols) {
            let enabled = $0.holdForSymbols.isOn
            $0.actions.onHoldForSymbols?(enabled)
            $0.enableNumberHints(enabled)
        }
        on(numberHintsOnly) { $0.actions.onNumberHintsOnly?($0.numberHintsOnly.isOn) }
        on(learnsWords) { $0.actions.onLearnsWords?($0.learnsWords.isOn) }
        on(emojiSuggestions) { $0.actions.onEmojiSuggestions?($0.emojiSuggestions.isOn) }
        on(chineseKeyboard) {
            let nineKey = $0.chineseKeyboard.selectedSegmentIndex == 1
            $0.enablePinyinScheme(!nineKey)
            $0.updateQuickControls()
            $0.actions.onNineKey?(nineKey)
        }
        for toggle in fuzzy {
            on(toggle) { $0.actions.onFuzzy?(Set(zip(FuzzyPinyin.allCases, $0.fuzzy).filter { $0.1.isOn }.map(\.0))) }
        }
        for button in [clearWords, openClipboard, calibration] {
            button.titleLabel?.font = .preferredFont(forTextStyle: .body)
            button.titleLabel?.adjustsFontForContentSizeCategory = true
        }
        clearWords.setTitle(Self.clearTitle, for: .normal)
        clearWords.titleLabel?.adjustsFontSizeToFitWidth = true
        clearWords.addAction(UIAction { [weak self] _ in self?.tapClearWords() }, for: .touchUpInside)
        openClipboard.setTitle(String(localized: "剪贴板"), for: .normal)
        openClipboard.addAction(UIAction { [weak self] _ in self?.actions.onOpenClipboard?() }, for: .touchUpInside)
        clipboardHistory.addAction(UIAction { [weak self] _ in self?.tapClipboardHistory() }, for: .valueChanged)
        calibration.setTitle(inApp ? String(localized: "校准系统键盘高度") : String(localized: "应用本次高度校准"), for: .normal)
        soundNote.isHidden = true
        autoSpaceNote.text = String(localized: "只用于英文")
        clipboardNote.text = Self.clipboardExplanation
        configureQuickControls()
        applyTypography()
    }
    required init?(coder: NSCoder) { fatalError() }

    /// 分段控件字体随字号放大并设上限；大字号下放到标题下面。选中项同字号半粗，其余交给系统配色。
    func applyTypography() {
        let font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: 14), maximumPointSize: 20, compatibleWith: traitCollection)
        for selector in [language, themes, chineseKeyboard] {
            selector.setTitleTextAttributes([.font: font], for: .normal)
            selector.setTitleTextAttributes([.font: UIFont.systemFont(ofSize: font.pointSize, weight: .semibold)], for: .selected)
        }
        buildGroups()
        list.reloadData()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            applyTypography()
        }
    }

    private func on(_ control: UIControl, _ send: @escaping (MachineSettingsView) -> Void) {
        control.addAction(UIAction { [weak self] _ in
            if let self { send(self) }
        }, for: .valueChanged)
    }

    /// 行文字与链接共用的水平边距，也是分隔线的起点；与组标题文字的左缘对齐，不受系统横竖屏边距变化影响。
    private static let rowInset: CGFloat = 20

    /// 系统的分组单元格底色，首尾行由表格自己圆角。
    private func paperCell() -> UITableViewCell {
        let cell = UITableViewCell()
        cell.selectionStyle = .none
        return cell
    }

    private func row(_ title: String?, _ control: UIView, note: UILabel? = nil) -> UITableViewCell {
        let cell = paperCell()
        let stack = UIStackView()
        stack.spacing = 8
        // 最大几档字号下，分段控件放到标题下面，避免文字被截断。
        let vertical = control is UISegmentedControl && traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        stack.axis = vertical ? .vertical : .horizontal
        stack.alignment = vertical ? .fill : .center
        if let title {
            let label = UILabel()
            label.text = title
            label.font = .preferredFont(forTextStyle: .body)
            label.textColor = .label
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
            label.setContentHuggingPriority(.defaultLow, for: .horizontal)
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            stack.addArrangedSubview(label)
            if control is UIControl { control.accessibilityLabel = title }
        }
        control.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        control.setContentCompressionResistancePriority(.required, for: .horizontal)
        stack.addArrangedSubview(control)
        var content = stack
        if let note {
            note.font = .preferredFont(forTextStyle: .footnote)
            note.adjustsFontForContentSizeCategory = true
            note.textColor = .secondaryLabel
            note.numberOfLines = 0
            content = UIStackView(arrangedSubviews: [stack, note])
            content.axis = .vertical
            content.spacing = 4
        }
        content.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(content)
        let inset: CGFloat = inApp ? 13 : 8
        let minHeight = cell.contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        minHeight.priority = .defaultHigh
        NSLayoutConstraint.activate([
            minHeight,
            content.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: Self.rowInset),
            content.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -Self.rowInset),
            content.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: inset),
            content.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -inset)
        ])
        return cell
    }

    private func linkRow(_ title: String, identifier: String) -> UITableViewCell {
        let cell = paperCell()
        let label = UILabel()
        label.text = title
        label.font = .preferredFont(forTextStyle: .body)
        label.textColor = .label
        label.adjustsFontForContentSizeCategory = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
        chevron.tintColor = .tertiaryLabel
        chevron.contentMode = .center
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)
        let stack = UIStackView(arrangedSubviews: [label, chevron])
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.accessibilityElementsHidden = true
        cell.contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: Self.rowInset),
            stack.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -Self.rowInset),
            stack.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 13),
            stack.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -13),
            cell.contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
        cell.isAccessibilityElement = true
        cell.accessibilityTraits = .button
        cell.accessibilityLabel = title
        cell.accessibilityIdentifier = identifier
        return cell
    }

    private func schemeHeaderCell() -> UITableViewCell {
        let cell = paperCell()
        let label = UILabel()
        label.text = String(localized: "拼音方案")
        label.font = .preferredFont(forTextStyle: .footnote)
        label.textColor = .secondaryLabel
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(label)
        let topInset: CGFloat = inApp ? 10 : 6
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: Self.rowInset),
            label.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -Self.rowInset),
            label.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: topInset),
            label.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -topInset)
        ])
        return cell
    }

    private func schemeCell(for scheme: PinyinScheme) -> UITableViewCell {
        let cell = UITableViewCell()
        cell.selectionStyle = .default
        let label = UILabel()
        label.text = scheme.title
        label.font = .preferredFont(forTextStyle: .body)
        label.textColor = .label
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(label)
        let inset: CGFloat = inApp ? 12 : 8
        let minHeight = cell.contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        minHeight.priority = .defaultHigh
        NSLayoutConstraint.activate([
            minHeight,
            label.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: Self.rowInset),
            label.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -Self.rowInset),
            label.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: inset),
            label.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -inset)
        ])
        cell.isAccessibilityElement = true
        cell.accessibilityLabel = scheme.title
        cell.accessibilityIdentifier = "settings.scheme.\(scheme.rawValue)"
        return cell
    }

    private func updateSchemeRows() {
        schemeHeaderRow?.contentView.alpha = schemeEnabled ? 1 : 0.5
        for (scheme, cell) in zip(PinyinScheme.allCases, schemeRows) {
            let selected = scheme == selectedScheme
            cell.accessoryType = selected ? .checkmark : .none
            cell.selectionStyle = schemeEnabled ? .default : .none
            cell.isUserInteractionEnabled = schemeEnabled
            cell.contentView.alpha = schemeEnabled ? 1 : 0.5
            var traits: UIAccessibilityTraits = [.button]
            if selected { traits.insert(.selected) }
            if !schemeEnabled { traits.insert(.notEnabled) }
            cell.accessibilityTraits = traits
        }
    }

    private func enablePinyinScheme(_ enabled: Bool) {
        schemeEnabled = enabled
        updateSchemeRows()
    }

    private func buildGroups() {
        clipboardRows = [row(String(localized: "剪贴板历史"), clipboardHistory, note: clipboardNote)]
        if !inApp { clipboardRows.insert(row(nil, openClipboard), at: 0) }
        var feedback = [row(String(localized: "按键音"), sound, note: soundNote)]
        if UIDevice.current.userInterfaceIdiom != .pad { feedback.append(row(String(localized: "按键震动"), haptics)) }
        feedback.append(contentsOf: [row(String(localized: "按键预览"), keyPreview),
                                     row(String(localized: "显示放大镜"), loupe)])
        let input = [row(String(localized: "输入语言"), language), row(String(localized: "确认单词后加空格"), autoSpace, note: autoSpaceNote),
                     row(String(localized: "自动纠错"), autoCorrect),
                     row(String(localized: "长按输入符号"), holdForSymbols),
                     row(String(localized: "只显示数字角标"), numberHintsOnly)]
        let looks = [row(String(localized: "外观"), themes)]
        let header = schemeHeaderCell()
        schemeHeaderRow = header
        schemeRows = PinyinScheme.allCases.map { schemeCell(for: $0) }
        updateSchemeRows()
        var chinese = [row(String(localized: "中文键盘"), chineseKeyboard), header]
        chinese.append(contentsOf: schemeRows)
        chinese.append(contentsOf: [row(String(localized: "Emoji 候选"), emojiSuggestions),
                                    row(String(localized: "记住选过的词"), learnsWords),
                                    row(nil, clearWords)])
        let fuzzyRows = zip(FuzzyPinyin.allCases, fuzzy).map { row($0.title, $1) }
        let calibrationGroup = Group(kind: .calibration, title: String(localized: "工作台"), rows: [calibrationCell])
        let links = Group(kind: .links, title: nil, rows: [gesturesRow, privacyRow, aboutRow])
        groups = [Group(kind: .looks, title: nil, rows: looks),
                  Group(kind: .input, title: String(localized: "输入"), rows: input),
                  Group(kind: .feedback, title: String(localized: "反馈"), rows: feedback),
                  Group(kind: .clipboard, title: String(localized: "剪贴板"), rows: clipboardRows),
                  Group(kind: .chinese, title: String(localized: "中文输入"), rows: chinese),
                  Group(kind: .fuzzy, title: String(localized: "模糊音"), rows: fuzzyRows),
                  calibrationGroup, links]
        if !inApp {
            groups.insert(Group(kind: .quick, title: nil, rows: [quickCell]), at: 0)
        }
    }

    private func configureQuickControls() {
        quickSound.accessibilityIdentifier = "settings.quick.sound"
        quickHaptics.accessibilityIdentifier = "settings.quick.haptics"
        quickLayout.accessibilityIdentifier = "settings.quick.layout"
        quickClipboard.accessibilityIdentifier = "settings.quick.clipboard"
        quickTheme.accessibilityIdentifier = "settings.quick.theme"

        quickSound.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.sound.setOn(!self.sound.isOn, animated: true)
            self.updateQuickControls()
            self.actions.onSound?(self.sound.isOn)
        }, for: .touchUpInside)
        quickHaptics.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.haptics.setOn(!self.haptics.isOn, animated: true)
            self.updateQuickControls()
            self.actions.onHaptics?(self.haptics.isOn)
        }, for: .touchUpInside)
        quickLayout.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            let nextNineKey = self.chineseKeyboard.selectedSegmentIndex != 1
            self.chineseKeyboard.selectedSegmentIndex = nextNineKey ? 1 : 0
            self.enablePinyinScheme(!nextNineKey)
            self.updateQuickControls()
            self.actions.onNineKey?(nextNineKey)
        }, for: .touchUpInside)
        quickClipboard.addAction(UIAction { [weak self] _ in
            self?.actions.onOpenClipboard?()
        }, for: .touchUpInside)
        quickTheme.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            let all = KeyboardTheme.allCases
            let index = all.firstIndex(of: self.currentTheme) ?? 0
            let next = all[(index + 1) % all.count]
            self.currentTheme = next
            self.themes.selectedSegmentIndex = (index + 1) % all.count
            self.updateQuickControls()
            self.actions.onTheme?(next)
        }, for: .touchUpInside)

        quickHaptics.isHidden = UIDevice.current.userInterfaceIdiom == .pad
        quickClipboard.isHidden = !showsClipboard
        updateQuickControls()
    }

    private func makeQuickCell() -> UITableViewCell {
        let cell = paperCell()
        let buttons = [quickSound, quickHaptics, quickLayout, quickClipboard, quickTheme]
        let stack = UIStackView(arrangedSubviews: buttons)
        stack.axis = .horizontal
        stack.spacing = 6
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -10),
            stack.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -10),
            stack.heightAnchor.constraint(greaterThanOrEqualToConstant: 56)
        ])
        return cell
    }

    private func styleQuickTile(_ button: UIButton, symbol: String, title: String, subtitle: String? = nil,
                                active: Bool, warning: Bool = false, accessibilityValue: String? = nil) {
        var config = UIButton.Configuration.filled()
        config.cornerStyle = .medium
        config.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold))
        config.imagePlacement = .top
        config.imagePadding = 3
        config.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 2, bottom: 7, trailing: 2)
        if warning {
            config.baseBackgroundColor = UIColor.systemOrange.withAlphaComponent(0.16)
            config.baseForegroundColor = .systemOrange
        } else if active {
            config.baseBackgroundColor = UIColor.tintColor.withAlphaComponent(0.16)
            config.baseForegroundColor = .tintColor
        } else {
            config.baseBackgroundColor = .tertiarySystemFill
            config.baseForegroundColor = .secondaryLabel
        }
        var titleAttrs = AttributeContainer()
        titleAttrs.font = .systemFont(ofSize: 11, weight: .semibold)
        config.attributedTitle = AttributedString(title, attributes: titleAttrs)
        if let subtitle {
            var subAttrs = AttributeContainer()
            subAttrs.font = .systemFont(ofSize: 9, weight: .medium)
            config.attributedSubtitle = AttributedString(subtitle, attributes: subAttrs)
            config.titleAlignment = .center
        }
        config.titleLineBreakMode = .byTruncatingTail
        button.configuration = config
        button.accessibilityLabel = title
        button.accessibilityValue = accessibilityValue ?? subtitle
        if active && !warning {
            button.accessibilityTraits.insert(.selected)
        } else {
            button.accessibilityTraits.remove(.selected)
        }
    }

    private func updateQuickControls() {
        let soundOn = sound.isOn
        let restrictedOn = soundRestricted && soundOn
        styleQuickTile(
            quickSound,
            symbol: restrictedOn ? "speaker.slash" : (soundOn ? "speaker.wave.2.fill" : "speaker.slash"),
            title: restrictedOn ? String(localized: "需完全访问") : String(localized: "按键音"),
            active: soundOn && !restrictedOn,
            warning: restrictedOn,
            accessibilityValue: restrictedOn ? String(localized: "需完全访问") : (soundOn ? String(localized: "已开启") : String(localized: "未开启"))
        )
        let hapticsOn = haptics.isOn
        styleQuickTile(
            quickHaptics,
            symbol: hapticsOn ? "iphone.radiowaves.left.and.right" : "iphone",
            title: String(localized: "震动"),
            active: hapticsOn,
            accessibilityValue: hapticsOn ? String(localized: "已开启") : String(localized: "未开启")
        )
        let nineKey = chineseKeyboard.selectedSegmentIndex == 1
        styleQuickTile(
            quickLayout,
            symbol: nineKey ? "square.grid.3x3" : "keyboard",
            title: nineKey ? String(localized: "九宫格") : String(localized: "全键盘"),
            active: nineKey,
            accessibilityValue: nineKey ? String(localized: "九宫格") : String(localized: "全键盘")
        )
        styleQuickTile(
            quickClipboard,
            symbol: "doc.on.clipboard",
            title: String(localized: "剪贴板"),
            active: false
        )
        let themeSymbol: String
        let themeTitle: String
        switch currentTheme {
        case .system:
            themeSymbol = "circle.lefthalf.filled"
            themeTitle = String(localized: "跟随系统")
        case .light:
            themeSymbol = "sun.max.fill"
            themeTitle = String(localized: "浅色")
        case .dark:
            themeSymbol = "moon.fill"
            themeTitle = String(localized: "深色")
        }
        styleQuickTile(
            quickTheme,
            symbol: themeSymbol,
            title: themeTitle,
            active: currentTheme != .system,
            accessibilityValue: currentTheme.title
        )
    }

    func setSoundRestricted(_ restricted: Bool) {
        guard soundRestricted != restricted else { return }
        soundRestricted = restricted
        updateQuickControls()
    }

    private var visibleGroups: [Group] {
        var result = groups.filter { group in
            switch group.kind {
            case .links: return inApp
            case .calibration: return inApp && showsCalibration
            case .clipboard: return inApp || showsClipboard
            default: return true
            }
        }
        // In the calibration field the action should be reachable even in the
        // short landscape input view.
        if !inApp, showsCalibration {
            result.insert(Group(kind: .calibration, title: nil, rows: [calibrationCell]), at: 0)
        }
        return result
    }

    func numberOfSections(in tableView: UITableView) -> Int { visibleGroups.count }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        visibleGroups[section].rows.count
    }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let group = visibleGroups[indexPath.section]
        return group.rows[indexPath.row]
    }
    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        visibleGroups[section].title
    }
    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        // 生效范围说明只放在输入组脚注，底部不放长段文字。
        visibleGroups[section].kind == .input ? hint : nil
    }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let cell = tableView.cellForRow(at: indexPath)
        if cell === gesturesRow { actions.onOpenGestures?() }
        else if cell === privacyRow { actions.onOpenPrivacy?() }
        else if cell === aboutRow { actions.onOpenAbout?() }
        else if schemeEnabled, let index = schemeRows.firstIndex(where: { $0 === cell }) {
            let scheme = PinyinScheme.allCases[index]
            selectedScheme = scheme
            updateSchemeRows()
            actions.onPinyinScheme?(scheme)
        }
    }
    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        guard let header = view as? UITableViewHeaderFooterView else { return }
        var content = header.contentConfiguration as? UIListContentConfiguration ?? header.defaultContentConfiguration()
        content.text = self.tableView(tableView, titleForHeaderInSection: section)
        header.maximumContentSizeCategory = .accessibilityMedium
        header.contentConfiguration = content
    }
    func tableView(_ tableView: UITableView, willDisplayFooterView view: UIView, forSection section: Int) {
        guard let footer = view as? UITableViewHeaderFooterView else { return }
        var content = footer.defaultContentConfiguration()
        content.text = self.tableView(tableView, titleForFooterInSection: section)
        // 脚注底部多留间距，与下一组标题的距离和其他组一致。
        content.directionalLayoutMargins.bottom += 19
        footer.contentConfiguration = content
    }

    private func enableNumberHints(_ enabled: Bool) {
        numberHintsOnly.isEnabled = enabled
        numberHintsOnly.superview?.alpha = enabled ? 1 : 0.5
    }

    func display(_ settings: KeyboardSettings) {
        language.selectedSegmentIndex = settings.language == .chinese ? 0 : 1
        currentTheme = settings.theme
        themes.selectedSegmentIndex = KeyboardTheme.allCases.firstIndex(of: settings.theme) ?? 0
        autoSpace.isOn = settings.automaticWordSpace
        autoCorrect.isOn = settings.autoCorrect
        sound.isOn = settings.soundEnabled
        haptics.isOn = settings.hapticsEnabled
        keyPreview.isOn = settings.keyPreviewEnabled
        loupe.isOn = settings.loupeEnabled
        holdForSymbols.isOn = settings.holdForSymbols
        numberHintsOnly.isOn = settings.numberHintsOnly
        enableNumberHints(settings.holdForSymbols)
        learnsWords.isOn = settings.learnsWords
        emojiSuggestions.isOn = settings.emojiSuggestions
        chineseKeyboard.selectedSegmentIndex = settings.nineKey ? 1 : 0
        selectedScheme = settings.pinyinScheme
        enablePinyinScheme(!settings.nineKey)
        cancelClipboardOff()
        clipboardHistory.isOn = settings.clipboardHistory
        for (group, toggle) in zip(FuzzyPinyin.allCases, fuzzy) { toggle.isOn = settings.fuzzyPinyin.contains(group) }
        updateQuickControls()
    }

    /// 关掉历史会删掉未置顶的内容，和清除一样要关两次。
    private func tapClipboardHistory() {
        if clipboardHistory.isOn { cancelClipboardOff(); actions.onClipboardHistory?(true) }
        else if clipboardTimer != nil { cancelClipboardOff(); actions.onClipboardHistory?(false) }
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
            let report: (Bool) -> Void = { [weak self] cleared in
                self?.showClear(cleared ? String(localized: "已清除") : String(localized: "清除失败，请重试"), for: 2)
            }
            if let clear = actions.onClearWords { clear(report) } else { report(false) }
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
