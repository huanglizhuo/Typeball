import UIKit

/// 首页与引导共用：系统记录的已启用键盘里是否有 Typeball。
enum KeyboardStatus {
    static var isEnabled: Bool {
        UserDefaults.standard.stringArray(forKey: "AppleKeyboards")?.contains("com.clothpath.typeball.keyboard") == true
    }
}

final class RootViewController: UIViewController {
    private let guide = WorkbenchRow(String(localized: "启用键盘"), detail: "", symbol: "keyboard")
    private let access = WorkbenchRow(String(localized: "开启击键声"),
        detail: String(localized: "需开启完全访问，不联网"), symbol: "speaker.wave.2", arrow: "arrow.up.right")
    private let preview = WorkbenchStyle.text("", style: .title2, size: 27)
    private let logo = UIImageView(image: UIImage(named: "LaunchIcon"))
    private weak var brandStack: UIStackView?
    private var contentStack: UIStackView!
    private var routesStack: UIStackView!
    private var guideEnabled: Bool?

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.backButtonTitle = String(localized: "返回")
        navigationItem.backButtonDisplayMode = .minimal
        view.backgroundColor = WorkbenchStyle.page
        makeNavigationHeader()

        logo.contentMode = .scaleAspectFill
        logo.layer.cornerRadius = 9
        logo.layer.cornerCurve = .continuous
        logo.clipsToBounds = true
        logo.widthAnchor.constraint(equalToConstant: 39).isActive = true
        logo.heightAnchor.constraint(equalToConstant: 39).isActive = true
        let name = WorkbenchStyle.text("Typeball", style: .title2, size: 25, weight: .bold)
        name.numberOfLines = 1
        name.maximumContentSizeCategory = .extraExtraLarge
        name.accessibilityTraits.insert(.header)
        let brand = UIStackView(arrangedSubviews: [logo, name])
        brand.spacing = 10
        brand.alignment = .center
        // 品牌放导航栏左侧；容器固定 39 高，按实测位置对齐正文左缘和导航栏纵向中心。
        brandStack = brand
        let brandSize = brand.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let brandBox = UIView(frame: CGRect(x: 0, y: 0, width: brandSize.width, height: 39))
        brand.frame = brandBox.bounds
        brandBox.addSubview(brand)
        let brandItem = UIBarButtonItem(customView: brandBox)
        if #available(iOS 26, *) { brandItem.hidesSharedBackground = true }
        navigationItem.leftBarButtonItem = brandItem

        let heading = WorkbenchStyle.title(String(localized: "试打台"))
        let language = WorkbenchStyle.text(String(localized: "中文拼音 · 英文"), style: .footnote, size: 13, weight: .semibold,
                                           color: WorkbenchStyle.muted)
        language.setContentHuggingPriority(.required, for: .horizontal)
        language.setContentCompressionResistancePriority(.required, for: .horizontal)
        let header = UIStackView(arrangedSubviews: [heading, language])
        header.spacing = 12
        // 最大几档字号下并排放不下，改为上下排。
        let large = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        header.axis = large ? .vertical : .horizontal
        header.alignment = large ? .leading : .lastBaseline

        preview.font = UIFontMetrics(forTextStyle: .title2).scaledFont(for: .monospacedSystemFont(ofSize: 27, weight: .regular))
        let caption = WorkbenchStyle.text(String(localized: "试打示例"), style: .footnote, size: 13, weight: .semibold,
                                          color: WorkbenchStyle.redInk)
        let windowImage = UIImageView(image: TypewriterSkin.artwork("home-window", extension: "png").flatMap { UIImage(contentsOfFile: $0.path) })
        windowImage.contentMode = .scaleAspectFit
        windowImage.isAccessibilityElement = false
        windowImage.heightAnchor.constraint(equalTo: windowImage.widthAnchor, multiplier: 164.0 / 1098.0).isActive = true
        let sheet = WorkbenchStyle.column([caption, preview, windowImage], spacing: 16,
                                           padding: .init(top: 23, leading: 22, bottom: 24, trailing: 22))
        sheet.backgroundColor = WorkbenchStyle.paper

        let start = WorkbenchStyle.primary(String(localized: "开始试打"))
        start.accessibilityIdentifier = "home.try"
        start.accessibilityHint = String(localized: "在 App 内体验完整键盘")
        start.addTarget(self, action: #selector(openTrial), for: .touchUpInside)
        let chassis = WorkbenchStyle.column([start], padding: .init(top: 13, leading: 13, bottom: 13, trailing: 13))
        chassis.backgroundColor = WorkbenchStyle.deck
        let machine = WorkbenchStyle.column([sheet, WorkbenchStyle.rule(WorkbenchStyle.ribbon, height: 6), chassis], spacing: 0)
        machine.layer.cornerRadius = 20
        machine.layer.cornerCurve = .continuous
        machine.clipsToBounds = true

        guide.accessibilityIdentifier = "home.guide"
        guide.addTarget(self, action: #selector(openGuide), for: .touchUpInside)
        access.accessibilityIdentifier = "home.fullAccess"
        access.accessibilityHint = String(localized: "打开系统设置")
        access.addTarget(self, action: #selector(openSystemSettings), for: .touchUpInside)
        routesStack = WorkbenchStyle.column([WorkbenchStyle.rule(), access, WorkbenchStyle.rule()], spacing: 0)
        contentStack = WorkbenchStyle.column([header, machine, routesStack], spacing: 18)
        contentStack.setCustomSpacing(27, after: machine)
        WorkbenchStyle.place(contentStack, in: view)
        refreshStatus()
        NotificationCenter.default.addObserver(self, selector: #selector(refreshStatus(_:)),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    private func makeNavigationHeader() {
        let settings = UIBarButtonItem(image: UIImage(systemName: "gearshape"), style: .plain,
                                       target: self, action: #selector(openSettings))
        settings.accessibilityLabel = String(localized: "设置")
        settings.accessibilityIdentifier = "home.settings"
        navigationItem.rightBarButtonItem = settings
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        logo.layer.borderWidth = 1 / traitCollection.displayScale
        logo.layer.borderColor = WorkbenchStyle.line.cgColor
        if let brand = brandStack {
            let targetX = contentStack.convert(contentStack.bounds, to: view).minX
            let targetY: CGFloat
            if let nav = navigationController?.navigationBar, let gear = Self.findView("home.settings", in: nav) {
                targetY = gear.convert(gear.bounds, to: view).midY
            } else {
                targetY = logo.convert(logo.bounds, to: view).midY
            }
            for _ in 0..<4 {
                brand.frame.size.height = 39
                brand.layoutIfNeeded()
                let logoRect = logo.convert(logo.bounds, to: view)
                let dx = targetX - logoRect.minX
                let dy = targetY - logoRect.midY
                if abs(dx) <= 0.05, abs(dy) <= 0.05 { break }
                brand.frame.origin.x += dx
                brand.frame.origin.y += dy
            }
            brand.layoutIfNeeded()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationItem.backBarButtonItem = nil
        // 设置页可能刚改过语言。
        preview.text = KeyboardSettings().language == .chinese
            ? "你好，世界。\n打字机装在\n口袋里。"
            : "Hello, world.\nA typewriter\nin my pocket."
        refreshStatus()
    }

    private static func findView(_ identifier: String, in root: UIView) -> UIView? {
        if root.accessibilityIdentifier == identifier { return root }
        for sub in root.subviews {
            if let found = findView(identifier, in: sub) { return found }
        }
        return nil
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if isViewLoaded { logo.layer.borderColor = WorkbenchStyle.line.cgColor }
    }

    @objc private func refreshStatus(_ notification: Notification? = nil) {
        let enabled = KeyboardStatus.isEnabled
        if guideEnabled != enabled {
            guideEnabled = enabled
            guide.setProminent(!enabled)
            guide.setDetail(enabled ? String(localized: "已启用 · 长按地球键切换") : String(localized: "未启用，点按查看步骤"))
            if enabled {
                routesStack.insertArrangedSubview(guide, at: 1)
            } else {
                contentStack.insertArrangedSubview(guide, at: 1)
            }
        }
        access.isHidden = !KeyboardSettings().suggestsFullAccess
        routesStack.isHidden = !enabled && access.isHidden
    }

    @objc private func openGuide() {
        navigationController?.pushViewController(GuideViewController(), animated: true)
    }

    @objc private func openTrial() {
        let back = UIBarButtonItem(title: "", style: .plain, target: nil, action: nil)
        back.accessibilityLabel = String(localized: "返回")
        back.tintColor = WorkbenchStyle.Trial.title
        if #available(iOS 26, *) { back.hidesSharedBackground = true }
        navigationItem.backBarButtonItem = back
        navigationController?.pushViewController(TrialViewController(), animated: true)
    }

    @objc private func openSettings() {
        navigationController?.pushViewController(SettingsViewController(), animated: true)
    }
}
