import UIKit

final class GuideViewController: UIViewController {
    private let addedBadge = GuideViewController.badge(1)
    private let addedStatus = WorkbenchStyle.text("", style: .footnote, size: 13, weight: .semibold)
    private let open = WorkbenchStyle.primary(String(localized: "打开系统设置"), icon: "arrow.up.right")
    private let practice = WorkbenchStyle.primary(String(localized: "去试一试"), icon: "arrow.down")
    private let field = UITextField()
    private let success = WorkbenchStyle.text("", style: .subheadline, size: 15, weight: .semibold,
                                              color: WorkbenchStyle.action)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "启用指南")
        view.backgroundColor = WorkbenchStyle.page

        let heading = WorkbenchStyle.title(String(localized: "启用键盘"))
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

        let instructions: [UIView] = [
            stepRow(addedBadge, title: String(localized: "添加 Typeball"),
                    description: String(localized: "点「打开系统设置」，在打开的页面点「键盘」，打开 Typeball 开关。\n没有「键盘」项时，前往系统设置 → 通用 → 键盘 → 键盘 → 添加新键盘。"),
                    extra: [addedStatus]),
            WorkbenchStyle.rule(),
            stepRow(Self.badge(2), title: String(localized: "允许完全访问（可选）"),
                    description: String(localized: "想在其他 App 里听到击键声时，在同一页面打开「允许完全访问」。它用于播放声音、同步设置和显示粘贴按钮，不联网。手机静音时没有声音。")),
            WorkbenchStyle.rule(),
            stepRow(Self.badge(3), title: String(localized: "切换到 Typeball"),
                    description: String(localized: "打开键盘后长按地球键，选择 Typeball。")),
            WorkbenchStyle.rule(),
            stepRow(Self.badge(4), title: String(localized: "试一试"), description: String(localized: "在下面的输入框里试打。"), extra: [field, success])
        ]

        open.accessibilityIdentifier = "guide.openSettings"
        open.addTarget(self, action: #selector(openSystemSettings), for: .touchUpInside)
        practice.accessibilityIdentifier = "guide.practice"
        practice.addTarget(self, action: #selector(startPractice), for: .touchUpInside)
        let deck = WorkbenchStyle.column([open, practice], padding: .init(top: 13, leading: 13, bottom: 13, trailing: 13))
        deck.backgroundColor = WorkbenchStyle.deck
        let sheet = WorkbenchStyle.column([WorkbenchStyle.paperCard(instructions, spacing: 14),
                                           WorkbenchStyle.rule(WorkbenchStyle.ribbon, height: 5), deck], spacing: 0)
        sheet.backgroundColor = WorkbenchStyle.paper
        sheet.layer.cornerRadius = 18
        sheet.layer.cornerCurve = .continuous
        sheet.clipsToBounds = true

        let privacy = WorkbenchStyle.text(String(localized: "输入内容不会上传。本机会记住你选过的词和撤销过纠正的词，可在设置中关闭或清除。这些词和试打草稿不进系统云备份。剪贴板内容只在你点「粘贴」时读取；开启剪贴板历史后才在本机保存。"),
                                           style: .footnote, size: 13, color: WorkbenchStyle.muted)
        let stack = WorkbenchStyle.column([heading, introduction, sheet, privacy], spacing: 13)
        stack.setCustomSpacing(22, after: introduction)
        WorkbenchStyle.place(stack, in: view, above: view.keyboardLayoutGuide.topAnchor)

        NotificationCenter.default.addObserver(self, selector: #selector(refresh(_:)),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(revealField(_:)),
                                               name: UIResponder.keyboardDidShowNotification, object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refresh()
    }

    /// 从系统设置返回后刷新：第一步的完成状态和主按钮指向的下一步。
    @objc private func refresh(_ notification: Notification? = nil) {
        let enabled = KeyboardStatus.isEnabled
        addedBadge.text = enabled ? "✓" : "1"
        addedBadge.accessibilityLabel = "1"
        addedStatus.text = enabled ? String(localized: "已完成") : String(localized: "未完成")
        addedStatus.textColor = enabled ? WorkbenchStyle.action : WorkbenchStyle.redInk
        open.isHidden = enabled
        practice.isHidden = !enabled
        field.placeholder = KeyboardSettings().language == .chinese ? String(localized: "输入 nihao，选「你好」") : String(localized: "输入 hello 试试")
        field.accessibilityLabel = field.placeholder
    }

    /// App 不知道用的是哪把键盘，这里只看打出了什么。
    @objc private func textChanged() {
        let text = field.text ?? ""
        let word = text.contains("你好") ? "你好"
            : KeyboardSettings().language == .english && text.localizedCaseInsensitiveContains("hello") ? "hello" : nil
        let wasHidden = success.isHidden
        success.isHidden = word == nil
        guard let word else { return }
        success.text = String(localized: "✓ 收到「\(word)」，输入成功。")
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

    private static func badge(_ number: Int) -> UILabel {
        let badge = WorkbenchStyle.text(String(number), style: .footnote, size: 14, weight: .semibold, color: WorkbenchStyle.action)
        badge.textAlignment = .center
        badge.backgroundColor = WorkbenchStyle.tile
        badge.layer.cornerRadius = 8
        badge.clipsToBounds = true
        badge.widthAnchor.constraint(equalToConstant: 31).isActive = true
        badge.heightAnchor.constraint(greaterThanOrEqualToConstant: 31).isActive = true
        return badge
    }

    private func stepRow(_ badge: UILabel, title: String, description: String, extra: [UIView] = []) -> UIStackView {
        let heading = WorkbenchStyle.text(title, style: .headline, size: 16, weight: .semibold)
        heading.accessibilityTraits.insert(.header)
        let detail = WorkbenchStyle.text(description, style: .subheadline, size: 14, color: WorkbenchStyle.muted)
        let copy = WorkbenchStyle.column([heading, detail] + extra, spacing: 5)
        let row = UIStackView(arrangedSubviews: [badge, copy])
        row.alignment = .top
        row.spacing = 12
        return row
    }
}

extension UIViewController {
    /// 首页和指南共用。
    @objc func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
