import UIKit

/// 特色手势指南页：介绍 4 项核心打字机手势，支持深浅外观与动态字体。
final class GestureGuideViewController: UIViewController {
    private let goTrial = WorkbenchStyle.primary(String(localized: "去试打台体验"))
    private let heading = WorkbenchStyle.title(String(localized: "手势与技巧"))

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "手势与技巧")
        navigationItem.backButtonTitle = String(localized: "返回")
        navigationItem.backButtonDisplayMode = .minimal
        view.backgroundColor = WorkbenchStyle.page

        let heading = self.heading
        heading.accessibilityIdentifier = "gestures.heading"
        let introduction = WorkbenchStyle.text(
            String(localized: "掌握这些打字机手势，输入和修改更顺手。"),
            style: .subheadline, size: 15, color: WorkbenchStyle.muted
        )

        let items: [(symbol: String, title: String, detail: String)] = [
            ("arrow.left.and.right",
             String(localized: "移动光标"),
             String(localized: "拖动字球或长按空格，左右滑动即可精确移动光标。")),
            ("delete.left.fill",
             String(localized: "双击字球擦除"),
             String(localized: "双击字球进入擦除模式：左滑删字、右滑放回、停在两端加速。")),
            ("text.badge.minus",
             String(localized: "按词删除"),
             String(localized: "在 ⌫ 上左滑按词选中并删除，右滑回退取消。")),
            ("number",
             String(localized: "长按输入数字与符号"),
             String(localized: "长按字母键，可直接输入右上角的数字或常用符号。"))
        ]
        let cards = WorkbenchStyle.column(items.map { makeCard(symbol: $0.symbol, title: $0.title, detail: $0.detail) }, spacing: 12)

        goTrial.accessibilityIdentifier = "gestures.tryTrial"
        goTrial.addTarget(self, action: #selector(openTrialOrReturn), for: .touchUpInside)
        let deck = WorkbenchStyle.column([goTrial], padding: .init(top: 13, leading: 13, bottom: 13, trailing: 13))
        deck.backgroundColor = WorkbenchStyle.deck
        deck.layer.cornerRadius = 16
        deck.layer.cornerCurve = .continuous
        deck.clipsToBounds = true

        let stack = WorkbenchStyle.column([heading, introduction, cards, deck], spacing: 13)
        stack.setCustomSpacing(20, after: introduction)
        stack.setCustomSpacing(20, after: cards)
        WorkbenchStyle.place(stack, in: view)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationItem.title = nil
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        UIAccessibility.post(notification: .screenChanged, argument: heading)
    }

    private func makeCard(symbol: String, title: String, detail: String) -> UIStackView {
        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)))
        icon.tintColor = WorkbenchStyle.action
        icon.backgroundColor = WorkbenchStyle.tile
        icon.layer.cornerRadius = 10
        icon.layer.cornerCurve = .continuous
        icon.contentMode = .center
        icon.isAccessibilityElement = false
        icon.widthAnchor.constraint(equalToConstant: 40).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 40).isActive = true

        let titleLabel = WorkbenchStyle.text(title, style: .headline, size: 16, weight: .semibold)
        titleLabel.accessibilityTraits.insert(.header)
        let detailLabel = WorkbenchStyle.text(detail, style: .subheadline, size: 14, color: WorkbenchStyle.muted)
        let copy = WorkbenchStyle.column([titleLabel, detailLabel], spacing: 4)

        let row = UIStackView(arrangedSubviews: [icon, copy])
        row.alignment = .top
        row.spacing = 12
        return WorkbenchStyle.paperCard([row], spacing: 0, padding: 16)
    }

    @objc private func openTrialOrReturn() {
        if let nav = navigationController {
            let stack = nav.viewControllers
            if stack.count >= 2, stack[stack.count - 2] is TrialViewController {
                nav.popViewController(animated: true)
                return
            }
            let back = UIBarButtonItem(title: "", style: .plain, target: nil, action: nil)
            back.accessibilityLabel = String(localized: "返回")
            back.tintColor = WorkbenchStyle.Trial.title
            if #available(iOS 26, *) { back.hidesSharedBackground = true }
            navigationItem.backBarButtonItem = back
            nav.pushViewController(TrialViewController(), animated: true)
        }
    }
}
