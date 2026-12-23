import UIKit

/// 首页与引导共用：系统记录的已启用键盘里是否有 ClothType。
enum KeyboardStatus {
    static var isEnabled: Bool {
        UserDefaults.standard.stringArray(forKey: "AppleKeyboards")?.contains("com.clothtype.app.keyboard") == true
    }
}

final class RootViewController: UIViewController {
    private let guide = WorkbenchRow(String(localized: "启用键盘"), detail: "", symbol: "keyboard")
    private let access = WorkbenchRow(String(localized: "开启击键声"),
        detail: String(localized: "想在其他 App 里听到击键声，需要开启「完全访问」。它用于播放声音、同步设置和显示粘贴按钮，不联网。手机静音时没有声音。"),
        symbol: "speaker.wave.2")
    private let preview = WorkbenchStyle.text("", style: .title2, size: 27)

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.backButtonTitle = String(localized: "返回")
        view.backgroundColor = WorkbenchStyle.page
        makeNavigationHeader()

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
        let sheet = WorkbenchStyle.column([caption, preview, UIView()], spacing: 16,
                                           padding: .init(top: 23, leading: 22, bottom: 24, trailing: 22))
        sheet.backgroundColor = WorkbenchStyle.paper
        sheet.heightAnchor.constraint(greaterThanOrEqualToConstant: 223).isActive = true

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
        let routes = WorkbenchStyle.column([WorkbenchStyle.rule(), guide, access, WorkbenchStyle.rule()], spacing: 0)
        let stack = WorkbenchStyle.column([header, machine, routes], spacing: 18)
        stack.setCustomSpacing(27, after: machine)
        WorkbenchStyle.place(stack, in: view)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshStatus(_:)),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    private func makeNavigationHeader() {
        let logo = UIImageView(image: UIImage(named: "WorkbenchBrand"))
        logo.contentMode = .scaleAspectFit
        logo.layer.cornerRadius = 10
        logo.clipsToBounds = true
        logo.widthAnchor.constraint(equalToConstant: 39).isActive = true
        logo.heightAnchor.constraint(equalToConstant: 39).isActive = true
        let name = WorkbenchStyle.text("ClothType", style: .title2, size: 25, weight: .bold)
        name.numberOfLines = 1
        name.accessibilityTraits.insert(.header)
        let brand = UIStackView(arrangedSubviews: [logo, name])
        brand.spacing = 9
        brand.alignment = .center
        let brandItem = UIBarButtonItem(customView: brand)
        if #available(iOS 26, *) { brandItem.hidesSharedBackground = true }
        navigationItem.leftBarButtonItem = brandItem

        let settings = UIBarButtonItem(image: UIImage(systemName: "gearshape"), style: .plain,
                                       target: self, action: #selector(openSettings))
        settings.accessibilityLabel = String(localized: "设置")
        settings.accessibilityIdentifier = "home.settings"
        navigationItem.rightBarButtonItem = settings
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        navigationItem.backBarButtonItem = nil
        navigationItem.backButtonDisplayMode = .default
        refreshStatus()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // 设置页可能刚改过语言。
        preview.text = KeyboardSettings().language == .chinese
            ? "你好，世界。\n打字机装在\n口袋里。"
            : "Hello, world.\nA typewriter\nin my pocket."
        refreshStatus()
    }

    @objc private func refreshStatus(_ notification: Notification? = nil) {
        guide.setDetail(KeyboardStatus.isEnabled
                        ? String(localized: "已启用 · 长按地球键切换")
                        : String(localized: "尚未启用 · 在其他 App 使用"))
        access.isHidden = !KeyboardSettings().suggestsFullAccess
    }

    @objc private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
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
        navigationItem.backButtonDisplayMode = .minimal
        navigationController?.pushViewController(TrialViewController(), animated: true)
    }

    @objc private func openSettings() {
        navigationController?.pushViewController(SettingsViewController(), animated: true)
    }
}
