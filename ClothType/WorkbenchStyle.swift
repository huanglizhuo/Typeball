import UIKit

/// Visual treatment for the containing app. Keyboard views get their styling independently.
enum WorkbenchStyle {
    static let page = color(0xFFF9EB, dark: 0x171F23)
    static let paper = color(0xF7EFDC, dark: 0x302C28)
    static let ink = color(0x211D2E, dark: 0xFAF0DF)
    static let muted = color(0x52473D, dark: 0xC9BCAB)
    static let line = color(0xDCCCA8, dark: 0x51493F)
    static let deck = color(0x103B40, dark: 0x123C41)
    static let action = color(0x07565D, dark: 0xAEE5DF)
    static let keyFace = color(0xC1E1DD, dark: 0xAEE5DF)
    static let keyInk = UIColor(skinHex: "103B40")!
    private static let inactiveKey = UIColor(skinHex: "285154")!
    private static let inactiveInk = UIColor(skinHex: "C6DADC")!
    static let tile = color(0xEAE5FA, dark: 0x39364B)
    static let ribbon = UIColor(skinHex: "E44734")!
    static let redInk = color(0xAC3324, dark: 0xFF9A89)
    static let paperInk = color(0x29221D, dark: 0xFAF0DF)

    enum Trial {
        static let stageTop = color(0xF2ECFA, dark: 0x292136)
        static let stageBottom = color(0xDCCDEC, dark: 0x17121F)
        static let title = color(0x242030, dark: 0xF4EDFC)
        static let model = color(0x5E526F, dark: 0xC7B8D8)
        static let paper = color(0xFAF0DC, dark: 0x342C30)
        static let hint = color(0x74634F, dark: 0xC1AA9B)
        static let caret = color(0xAD4937, dark: 0xFA917E)
    }

    private static func color(_ light: UInt32, dark: UInt32) -> UIColor {
        UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(value >> 16) / 255,
                           green: CGFloat((value >> 8) & 255) / 255,
                           blue: CGFloat(value & 255) / 255, alpha: 1)
        }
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

    static func paperCard(_ content: [UIView], spacing: CGFloat = 10, padding: CGFloat = 18) -> UIStackView {
        let card = column(content, spacing: spacing,
                          padding: .init(top: padding, leading: padding, bottom: padding, trailing: padding))
        card.backgroundColor = paper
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
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = page
        appearance.shadowColor = .clear
        appearance.titleTextAttributes = [.foregroundColor: ink]
        appearance.largeTitleTextAttributes = [.foregroundColor: ink]
        navigation.navigationBar.standardAppearance = appearance
        navigation.navigationBar.scrollEdgeAppearance = appearance
        navigation.navigationBar.compactAppearance = appearance
        navigation.navigationBar.compactScrollEdgeAppearance = appearance
        navigation.navigationBar.tintColor = action
    }
}

final class WorkbenchRow: UIButton {
    let detailLabel: UILabel

    init(_ title: String, detail: String, symbol: String) {
        detailLabel = WorkbenchStyle.text(detail, style: .footnote, size: 13, color: WorkbenchStyle.muted)
        super.init(frame: .zero)
        accessibilityLabel = title
        accessibilityValue = detail
        let titleLabel = WorkbenchStyle.text(title, style: .body, size: 16, weight: .semibold)
        let copy = WorkbenchStyle.column([titleLabel, detailLabel], spacing: 4)
        let tile = UIImageView(image: UIImage(systemName: symbol))
        tile.tintColor = WorkbenchStyle.action
        tile.backgroundColor = WorkbenchStyle.tile
        tile.layer.cornerRadius = 10
        tile.layer.cornerCurve = .continuous
        tile.contentMode = .center
        tile.widthAnchor.constraint(equalToConstant: 40).isActive = true
        tile.heightAnchor.constraint(equalToConstant: 40).isActive = true
        let arrow = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
        arrow.tintColor = WorkbenchStyle.action
        arrow.setContentHuggingPriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [tile, copy, arrow])
        row.alignment = .center
        row.spacing = 12
        row.isUserInteractionEnabled = false
        row.accessibilityElementsHidden = true
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12)
        ])
        configurationUpdateHandler = { button in row.alpha = button.isHighlighted ? 0.62 : 1 }
    }

    required init?(coder: NSCoder) { fatalError() }

    func setDetail(_ detail: String) {
        detailLabel.text = detail
        accessibilityValue = detail
    }
}
