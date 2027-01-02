import UIKit

final class GuideViewController: UIViewController {
    private enum StepState { case done, current, upcoming }

    private struct Step {
        let card: UIStackView
        let badge: UILabel
        let title: UILabel
        let status: UILabel
        let headerRow: UIStackView
    }

    private var steps: [Step] = []
    private let open = WorkbenchStyle.primary(String(localized: "打开系统设置"), icon: "arrow.up.right")
    private let step2OpenSettings: UIButton = {
        var config = UIButton.Configuration.tinted()
        config.title = String(localized: "打开系统设置")
        config.image = UIImage(systemName: "arrow.up.right")
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        config.imagePlacement = .trailing
        config.imagePadding = 6
        config.cornerStyle = .medium
        config.baseBackgroundColor = WorkbenchStyle.keyFace
        config.baseForegroundColor = WorkbenchStyle.keyInk
        config.contentInsets = .init(top: 10, leading: 14, bottom: 10, trailing: 14)
        let button = UIButton(configuration: config)
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        button.accessibilityIdentifier = "guide.step2.openSettings"
        return button
    }()
    private let practice: UIButton = {
        var config = UIButton.Configuration.tinted()
        config.title = String(localized: "试一试")
        config.image = UIImage(systemName: "arrow.up")
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        config.imagePlacement = .trailing
        config.imagePadding = 6
        config.cornerStyle = .medium
        config.baseBackgroundColor = WorkbenchStyle.keyFace
        config.baseForegroundColor = WorkbenchStyle.keyInk
        config.contentInsets = .init(top: 10, leading: 16, bottom: 10, trailing: 16)
        let button = UIButton(configuration: config)
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        button.accessibilityLabel = String(localized: "试一试")
        return button
    }()
    private var practiceVerified = false
    private let field = UITextField()
    private let success = WorkbenchStyle.text("", style: .subheadline, size: 15, weight: .semibold,
                                              color: WorkbenchStyle.action)
    private let heading = WorkbenchStyle.title(String(localized: "启用键盘"))

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = nil
        navigationItem.backButtonTitle = String(localized: "返回")
        navigationItem.backButtonDisplayMode = .minimal
        view.backgroundColor = WorkbenchStyle.page

        heading.accessibilityIdentifier = "guide.heading"
        let introduction = WorkbenchStyle.text(String(localized: "让 Typeball 出现在其他 App 的输入法列表中。"),
                                                style: .subheadline, size: 15, color: WorkbenchStyle.muted)

        field.borderStyle = .roundedRect
        field.backgroundColor = WorkbenchStyle.page
        field.textColor = WorkbenchStyle.ink
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.returnKeyType = .done
        field.accessibilityIdentifier = "guide.practice.field"
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        field.addTarget(self, action: #selector(textChanged), for: .editingChanged)
        // 有这个事件的处理者时，按「完成」会收起键盘。
        field.addTarget(self, action: #selector(textChanged), for: .editingDidEndOnExit)
        success.accessibilityIdentifier = "guide.success"
        success.isHidden = true

        open.accessibilityIdentifier = "guide.openSettings"
        open.addTarget(self, action: #selector(openSystemSettings), for: .touchUpInside)
        step2OpenSettings.addTarget(self, action: #selector(openSystemSettings), for: .touchUpInside)
        practice.accessibilityIdentifier = "guide.practice"
        practice.addTarget(self, action: #selector(startPractice), for: .touchUpInside)

        steps = [
            makeStep(1, title: String(localized: "添加 Typeball"),
                     description: String(localized: "点「打开系统设置」，在打开的页面点「键盘」，打开 Typeball 开关。\n没有「键盘」项时，前往系统设置 → 通用 → 键盘 → 键盘 → 添加新键盘。"),
                     extra: [open]),
            makeStep(2, title: String(localized: "允许完全访问（可选）"),
                     description: String(localized: "想在其他 App 里听到击键声时，在同一页面打开「允许完全访问」。它用于播放声音、同步设置和显示粘贴按钮，不联网。手机静音时没有声音。"),
                     extra: [step2OpenSettings]),
            makeStep(3, title: String(localized: "切换到 Typeball"),
                     description: String(localized: "打开键盘后长按地球键，选择 Typeball。")),
            makeStep(4, title: String(localized: "试一试"), description: String(localized: "在下面的输入框里试打。"),
                     extra: [field, success, practice])
        ]
        updateStepHeaders()
        let stepsColumn = WorkbenchStyle.column(steps.map(\.card), spacing: 12)

        let privacy = WorkbenchStyle.text(String(localized: "输入内容不会上传。本机会记住你选过的词和撤销过纠正的词，可在设置中关闭或清除。这些词和试打草稿不进系统云备份。剪贴板内容只在你点「粘贴」时读取；开启剪贴板历史后才在本机保存。"),
                                           style: .footnote, size: 13, color: WorkbenchStyle.muted)
        let stack = WorkbenchStyle.column([heading, introduction, stepsColumn, privacy], spacing: 13)
        stack.setCustomSpacing(22, after: introduction)
        stack.setCustomSpacing(20, after: stepsColumn)
        WorkbenchStyle.place(stack, in: view, above: view.keyboardLayoutGuide.topAnchor)

        NotificationCenter.default.addObserver(self, selector: #selector(refresh(_:)),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(revealField(_:)),
                                               name: UIResponder.keyboardDidShowNotification, object: nil)
        refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refresh()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        UIAccessibility.post(notification: .screenChanged, argument: heading)
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if isViewLoaded, previous?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            updateStepHeaders()
            refresh()
        } else if isViewLoaded, traitCollection.hasDifferentColorAppearance(comparedTo: previous) {
            refresh()
        }
    }

    private func updateStepHeaders() {
        let vertical = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        for step in steps {
            step.headerRow.axis = vertical ? .vertical : .horizontal
            step.headerRow.alignment = vertical ? .leading : .firstBaseline
        }
    }

    /// 状态按真实情况联动：未启用 → 第 1 步当前；已启用无完全访问 → 第 2 步当前；有完全访问未验证 → 第 3 步当前；已验证 → 全部完成。
    @objc private func refresh(_ notification: Notification? = nil) {
        let enabled = KeyboardStatus.isEnabled
        if !enabled { practiceVerified = false }
        let hadFullAccess = KeyboardSettings().keyboardHadFullAccess
        let states: [StepState]
        if !enabled {
            states = [.current, .upcoming, .upcoming, .upcoming]
        } else if practiceVerified {
            states = [.done, .done, .done, .done]
        } else if !hadFullAccess {
            states = [.done, .current, .upcoming, .upcoming]
        } else {
            states = [.done, .done, .current, .upcoming]
        }
        step2OpenSettings.isHidden = !(enabled && !hadFullAccess)
        for (index, state) in states.enumerated() {
            apply(state, to: steps[index], number: index + 1)
        }
        let placeholder = KeyboardSettings().language == .chinese ? String(localized: "输入 nihao，选「你好」") : String(localized: "输入 hello 试试")
        field.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [.foregroundColor: WorkbenchStyle.muted])
        field.accessibilityLabel = placeholder
    }

    private func apply(_ state: StepState, to step: Step, number: Int) {
        let badgeInk = UIColor { $0.userInterfaceStyle == .dark ? UIColor(rgb: 0x103B40) : UIColor.white }
        switch state {
        case .done, .current:
            step.badge.text = state == .done ? "✓" : String(number)
            step.badge.backgroundColor = WorkbenchStyle.action
            step.badge.textColor = badgeInk
            step.badge.layer.borderWidth = 0
        case .upcoming:
            step.badge.text = String(number)
            step.badge.backgroundColor = .clear
            step.badge.textColor = WorkbenchStyle.muted
            step.badge.layer.borderWidth = 1.5
            step.badge.layer.borderColor = WorkbenchStyle.muted.cgColor
        }
        step.title.textColor = state == .current ? WorkbenchStyle.ink : WorkbenchStyle.muted
        let weight: UIFont.Weight = state == .current ? .bold : .semibold
        step.title.font = UIFontMetrics(forTextStyle: .headline).scaledFont(for: .systemFont(ofSize: 16, weight: weight))
        step.status.text = state == .done ? String(localized: "已完成")
            : state == .current ? String(localized: "当前步骤") : String(localized: "未完成")
        step.status.textColor = state == .current ? WorkbenchStyle.action : WorkbenchStyle.muted
        step.card.layer.borderWidth = state == .current ? 1.5 : 0
        step.card.layer.borderColor = WorkbenchStyle.action.cgColor
    }

    /// App 不知道用的是哪把键盘，未启用时诚实提示而不标完成。
    @objc private func textChanged() {
        let text = field.text ?? ""
        let word = text.contains("你好") ? "你好"
            : KeyboardSettings().language == .english && text.localizedCaseInsensitiveContains("hello") ? "hello" : nil
        let wasHidden = success.isHidden
        success.isHidden = word == nil
        guard let word else {
            if practiceVerified {
                practiceVerified = false
                refresh()
            }
            return
        }
        if KeyboardStatus.isEnabled {
            practiceVerified = true
            success.textColor = WorkbenchStyle.action
            success.text = String(localized: "✓ 收到「\(word)」，输入成功。")
        } else {
            practiceVerified = false
            success.textColor = WorkbenchStyle.redInk
            success.text = String(localized: "已收到「\(word)」，但尚未启用 Typeball，请先完成第 1 步。")
        }
        refresh()
        if wasHidden {
            UIAccessibility.post(notification: .announcement, argument: success.text)
            view.layoutIfNeeded()
            revealField()
        }
    }

    @objc private func startPractice() {
        field.becomeFirstResponder()
    }

    @objc private func revealField(_ notification: Notification? = nil) {
        guard field.isFirstResponder, let scroll = view.subviews.first as? UIScrollView else { return }
        var rect = field.convert(field.bounds, to: scroll)
        if !success.isHidden { rect = rect.union(success.convert(success.bounds, to: scroll)) }
        scroll.scrollRectToVisible(rect.insetBy(dx: 0, dy: -16), animated: true)
    }

    private func makeStep(_ number: Int, title: String, description: String, extra: [UIView] = []) -> Step {
        let badge = WorkbenchStyle.text(String(number), style: .footnote, size: 14, weight: .semibold, color: WorkbenchStyle.action)
        badge.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .systemFont(ofSize: 14, weight: .semibold), maximumPointSize: 16)
        badge.textAlignment = .center
        badge.layer.cornerRadius = 15.5
        badge.clipsToBounds = true
        badge.isAccessibilityElement = false
        badge.maximumContentSizeCategory = .large
        badge.widthAnchor.constraint(equalToConstant: 31).isActive = true
        badge.heightAnchor.constraint(equalToConstant: 31).isActive = true

        let titleLabel = WorkbenchStyle.text(title, style: .headline, size: 16, weight: .semibold)
        titleLabel.accessibilityTraits.insert(.header)
        let status = WorkbenchStyle.text("", style: .footnote, size: 13, weight: .semibold, color: WorkbenchStyle.muted)
        status.setContentHuggingPriority(.required, for: .horizontal)
        status.setContentCompressionResistancePriority(.required, for: .horizontal)
        let headerRow = UIStackView(arrangedSubviews: [titleLabel, status])
        headerRow.alignment = .firstBaseline
        headerRow.spacing = 8
        let detail = WorkbenchStyle.text(description, style: .subheadline, size: 14, color: WorkbenchStyle.muted)
        let copy = WorkbenchStyle.column([headerRow, detail] + extra, spacing: 6)
        let row = UIStackView(arrangedSubviews: [badge, copy])
        row.alignment = .top
        row.spacing = 12
        let card = WorkbenchStyle.paperCard([row], spacing: 0, padding: 16)
        card.layer.cornerRadius = 16
        return Step(card: card, badge: badge, title: titleLabel, status: status, headerRow: headerRow)
    }
}

extension UIViewController {
    /// 首页和指南共用。
    @objc func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
