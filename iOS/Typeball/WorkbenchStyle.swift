import UIKit

/// Visual treatment for the containing app. Keyboard views get their styling independently.
enum WorkbenchStyle {
    static let page = color(0xEFEBE2, dark: 0x171F23)
    static let paper = color(0xF8F5EE, dark: 0x222B30)
    static let ink = color(0x211D2E, dark: 0xFAF0DF)
    static let muted = color(0x52473D, dark: 0xC9BCAB)
    static let line = color(0xD5CEC0, dark: 0x3A454B)
    static let deck = color(0x103B40, dark: 0x123C41)
    static let action = color(0x07565D, dark: 0xAEE5DF)
    static let keyFace = color(0xC1E1DD, dark: 0xAEE5DF)
    static let keyInk = UIColor(rgb: 0x103B40)
    private static let inactiveKey = UIColor(rgb: 0x285154)
    private static let inactiveInk = UIColor(rgb: 0xC6DADC)
    static let tile = color(0xEAE5FA, dark: 0x39364B)
    static let ribbon = UIColor(rgb: 0xE44734)
    static let redInk = color(0xAC3324, dark: 0xFF9A89)
    static let paperInk = color(0x29221D, dark: 0xFAF0DF)

    enum Trial {
        static let undoBackground = UIColor(rgb: 0x14242D)
        static let title = color(0x172832, dark: 0xF8F4EE)
        static let model = color(0x52473D, dark: 0xC8D3D7)
        static let paper = UIColor(rgb: 0xE9E6DF)
        static let hint = UIColor(rgb: 0x62625D)
        static let caret = UIColor(rgb: 0xCB4829)
    }

    private static func color(_ light: UInt32, dark: UInt32) -> UIColor {
        UIColor { UIColor(rgb: $0.userInterfaceStyle == .dark ? dark : light) }
    }

    static func title(_ text: String) -> UILabel {
        let label = self.text(text, style: .largeTitle, size: 39, weight: .bold)
        label.accessibilityTraits.insert(.header)
        return label
    }

    static func text(_ string: String, style: UIFont.TextStyle, size: CGFloat, weight: UIFont.Weight = .regular,
                     color: UIColor = ink) -> UILabel {
        let label = UILabel()
        label.text = string
        label.font = UIFontMetrics(forTextStyle: style).scaledFont(for: .systemFont(ofSize: size, weight: weight))
        label.adjustsFontForContentSizeCategory = true
        label.textColor = color
        label.numberOfLines = 0
        return label
    }

    static func column(_ views: [UIView], spacing: CGFloat = 12, padding: NSDirectionalEdgeInsets? = nil) -> UIStackView {
        let stack = UIStackView(arrangedSubviews: views)
        stack.axis = .vertical
        stack.spacing = spacing
        if let padding {
            stack.isLayoutMarginsRelativeArrangement = true
            stack.directionalLayoutMargins = padding
        }
        return stack
    }

    static func paperCard(_ content: [UIView], spacing: CGFloat = 10, padding: CGFloat = 18,
                          color: UIColor = paper) -> UIStackView {
        let card = column(content, spacing: spacing,
                          padding: .init(top: padding, leading: padding, bottom: padding, trailing: padding))
        card.backgroundColor = color
        card.layer.cornerRadius = 17
        card.layer.cornerCurve = .continuous
        return card
    }

    static func rule(_ color: UIColor = line, height: CGFloat = 1) -> UIView {
        let rule = UIView()
        rule.backgroundColor = color
        rule.heightAnchor.constraint(equalToConstant: height).isActive = true
        return rule
    }

    static func place(_ content: UIView, in view: UIView, above bottom: NSLayoutYAxisAnchor? = nil) {
        let scroll = UIScrollView()
        scroll.alwaysBounceVertical = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(content)
        let width = content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -48)
        width.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottom ?? view.safeAreaLayoutGuide.bottomAnchor),
            scroll.contentLayoutGuide.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            content.centerXAnchor.constraint(equalTo: scroll.contentLayoutGuide.centerXAnchor),
            content.widthAnchor.constraint(lessThanOrEqualToConstant: 560),
            content.widthAnchor.constraint(lessThanOrEqualTo: scroll.frameLayoutGuide.widthAnchor, constant: -48),
            width,
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 20),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24)
        ])
    }

    static func primary(_ title: String, icon: String = "arrow.right") -> UIButton {
        let button = UIButton(type: .system)
        button.configuration = .plain()
        button.accessibilityLabel = title
        button.configurationUpdateHandler = { button in
            var config = UIButton.Configuration.plain()
            config.cornerStyle = .large
            config.background.cornerRadius = 13
            config.background.backgroundColor = button.isEnabled
                ? keyFace.withAlphaComponent(button.isHighlighted ? 0.83 : 1) : inactiveKey
            let foreground = button.isEnabled ? keyInk : inactiveInk
            config.baseForegroundColor = foreground
            config.title = button.accessibilityLabel
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var updated = attributes
                updated.font = UIFontMetrics(forTextStyle: .headline).scaledFont(for: .systemFont(ofSize: 17, weight: .semibold))
                updated.foregroundColor = foreground
                return updated
            }
            config.image = UIImage(systemName: icon)
            config.imageColorTransformer = UIConfigurationColorTransformer { _ in foreground }
            config.imagePlacement = .trailing
            config.imagePadding = 12
            config.contentInsets = .init(top: 14, leading: 17, bottom: 14, trailing: 17)
            button.configuration = config
        }
        button.contentHorizontalAlignment = .fill
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 54).isActive = true
        return button
    }

    static func style(_ navigation: UINavigationController) {
        let appearance = barAppearance(background: page, title: ink)
        navigation.navigationBar.standardAppearance = appearance
        navigation.navigationBar.scrollEdgeAppearance = appearance
        navigation.navigationBar.compactAppearance = appearance
        navigation.navigationBar.compactScrollEdgeAppearance = appearance
        navigation.navigationBar.tintColor = action
    }

    /// 设置页与它的子页用系统色：导航栏与分组底色同色，只挂在各自的 navigationItem 上，首页仍是米色。
    static func styleSystemBar(_ item: UINavigationItem) {
        let appearance = barAppearance(background: .systemGroupedBackground, title: .label)
        item.standardAppearance = appearance
        item.scrollEdgeAppearance = appearance
        item.compactAppearance = appearance
        item.compactScrollEdgeAppearance = appearance
    }

    private static func barAppearance(background: UIColor, title: UIColor) -> UINavigationBarAppearance {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = background
        appearance.shadowColor = .clear
        appearance.titleTextAttributes = [.foregroundColor: title]
        appearance.largeTitleTextAttributes = [.foregroundColor: title]
        return appearance
    }
}

final class WorkbenchRow: UIButton {
    let detailLabel: UILabel
    private let cardBackground = UIView()
    private let copyTitleLabel: UILabel
    private let tile: UIImageView
    private let arrowView: UIImageView

    init(_ title: String, detail: String, symbol: String, arrow: String = "chevron.right") {
        detailLabel = WorkbenchStyle.text(detail, style: .footnote, size: 13, color: WorkbenchStyle.muted)
        copyTitleLabel = WorkbenchStyle.text(title, style: .body, size: 16, weight: .semibold)
        tile = UIImageView(image: UIImage(systemName: symbol))
        arrowView = UIImageView(image: UIImage(systemName: arrow, withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
        super.init(frame: .zero)
        cardBackground.layer.cornerCurve = .continuous
        cardBackground.isUserInteractionEnabled = false
        cardBackground.translatesAutoresizingMaskIntoConstraints = false
        insertSubview(cardBackground, at: 0)
        NSLayoutConstraint.activate([
            cardBackground.leadingAnchor.constraint(equalTo: leadingAnchor),
            cardBackground.trailingAnchor.constraint(equalTo: trailingAnchor),
            cardBackground.topAnchor.constraint(equalTo: topAnchor),
            cardBackground.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        accessibilityLabel = title
        accessibilityValue = detail
        let copy = WorkbenchStyle.column([copyTitleLabel, detailLabel], spacing: 4)
        tile.tintColor = WorkbenchStyle.action
        tile.backgroundColor = WorkbenchStyle.tile
        tile.layer.cornerRadius = 10
        tile.layer.cornerCurve = .continuous
        tile.contentMode = .center
        tile.widthAnchor.constraint(equalToConstant: 40).isActive = true
        tile.heightAnchor.constraint(equalToConstant: 40).isActive = true
        arrowView.tintColor = WorkbenchStyle.action
        arrowView.setContentHuggingPriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [tile, copy, arrowView])
        row.alignment = .center
        row.spacing = 12
        row.isUserInteractionEnabled = false
        row.accessibilityElementsHidden = true
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        directionalLayoutMargins = .init(top: 12, leading: 0, bottom: 12, trailing: 0)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: layoutMarginsGuide.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: layoutMarginsGuide.trailingAnchor),
            row.topAnchor.constraint(equalTo: layoutMarginsGuide.topAnchor),
            row.bottomAnchor.constraint(equalTo: layoutMarginsGuide.bottomAnchor)
        ])
        configurationUpdateHandler = { button in row.alpha = button.isHighlighted ? 0.62 : 1 }
    }

    required init?(coder: NSCoder) { fatalError() }

    func setDetail(_ detail: String) {
        detailLabel.text = detail
        accessibilityValue = detail
    }

    /// 未启用时的突出卡片样式；已启用后恢复普通行。
    func setProminent(_ prominent: Bool) {
        cardBackground.backgroundColor = prominent ? WorkbenchStyle.keyFace : .clear
        cardBackground.layer.cornerRadius = prominent ? 16 : 0
        copyTitleLabel.textColor = prominent ? WorkbenchStyle.keyInk : WorkbenchStyle.ink
        detailLabel.textColor = prominent ? WorkbenchStyle.keyInk : WorkbenchStyle.muted
        tile.tintColor = prominent ? WorkbenchStyle.keyInk : WorkbenchStyle.action
        tile.backgroundColor = prominent ? .clear : WorkbenchStyle.tile
        arrowView.tintColor = prominent ? WorkbenchStyle.keyInk : WorkbenchStyle.action
        // 突出卡上下各 16 pt 内边距，加 40 pt 图标位高度至少 72。
        directionalLayoutMargins = prominent ? .init(top: 16, leading: 18, bottom: 16, trailing: 18)
                                               : .init(top: 12, leading: 0, bottom: 12, trailing: 0)
    }
}
