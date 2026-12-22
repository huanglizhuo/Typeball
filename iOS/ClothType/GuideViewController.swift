import UIKit

final class GuideViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "启用指南"
        view.backgroundColor = WorkbenchStyle.page

        let heading = WorkbenchStyle.title("启用键盘")
        let introduction = WorkbenchStyle.text("让 ClothType 出现在其他 App 的输入法列表中。",
                                                style: .subheadline, size: 15, color: WorkbenchStyle.muted)
        let steps = [
            ("添加 ClothType", "前往系统设置 → 通用 → 键盘 → 键盘 → 添加新键盘，选择 ClothType。"),
            ("允许完全访问（可选）", "如果需要击键音效，前往系统设置 → ClothType → 键盘，打开「允许完全访问」。"),
            ("切换到 ClothType", "在备忘录等 App 打开键盘，长按地球键，选择 ClothType。"),
            ("试打一行英文", "确认键帽和候选栏已切换，再开始输入。")
        ]
        var instructions: [UIView] = []
        for (index, step) in steps.enumerated() {
            if index > 0 { instructions.append(WorkbenchStyle.rule()) }
            instructions.append(stepRow(index + 1, title: step.0, description: step.1))
        }

        let open = WorkbenchStyle.primary("打开系统设置", icon: "arrow.up.right")
        open.accessibilityIdentifier = "guide.openSettings"
        open.addTarget(self, action: #selector(openSystemSettings), for: .touchUpInside)
        let deck = WorkbenchStyle.column([open], padding: .init(top: 13, leading: 13, bottom: 13, trailing: 13))
        deck.backgroundColor = WorkbenchStyle.deck
        let sheet = WorkbenchStyle.column([WorkbenchStyle.paperCard(instructions, spacing: 14),
                                           WorkbenchStyle.rule(WorkbenchStyle.ribbon, height: 5), deck], spacing: 0)
        sheet.backgroundColor = WorkbenchStyle.paper
        sheet.layer.cornerRadius = 18
        sheet.layer.cornerCurve = .continuous
        sheet.clipsToBounds = true

        let privacy = WorkbenchStyle.text("键盘不记录或上传输入内容，英文候选在设备上完成。",
                                           style: .footnote, size: 13, color: WorkbenchStyle.muted)
        let stack = WorkbenchStyle.column([heading, introduction, sheet, privacy], spacing: 13)
        stack.setCustomSpacing(22, after: introduction)
        WorkbenchStyle.place(stack, in: view)
    }

    private func stepRow(_ number: Int, title: String, description: String) -> UIStackView {
        let badge = WorkbenchStyle.text(String(number), style: .footnote, size: 14, weight: .semibold, color: WorkbenchStyle.action)
        badge.textAlignment = .center
        badge.backgroundColor = WorkbenchStyle.tile
        badge.layer.cornerRadius = 8
        badge.clipsToBounds = true
        badge.widthAnchor.constraint(equalToConstant: 31).isActive = true
        badge.heightAnchor.constraint(greaterThanOrEqualToConstant: 31).isActive = true
        let heading = WorkbenchStyle.text(title, style: .headline, size: 16, weight: .semibold)
        heading.accessibilityTraits.insert(.header)
        let detail = WorkbenchStyle.text(description, style: .subheadline, size: 14, color: WorkbenchStyle.muted)
        let copy = WorkbenchStyle.column([heading, detail], spacing: 5)
        let row = UIStackView(arrangedSubviews: [badge, copy])
        row.alignment = .top
        row.spacing = 12
        return row
    }

    @objc private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
