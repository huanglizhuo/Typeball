import UIKit

final class SettingsViewController: UIViewController {
    private let controls: MachineSettingsView
    private var settings = KeyboardSettings()

    init() {
        controls = MachineSettingsView(inApp: true)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() { view = controls }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "设置")
        WorkbenchStyle.styleSystemBar(navigationItem)
        navigationItem.backButtonTitle = String(localized: "返回")
        navigationItem.backButtonDisplayMode = .minimal
        controls.actions.onLanguage = { [weak self] in self?.settings.language = $0 }
        controls.actions.onTheme = { [weak self] in
            self?.settings.theme = $0
            NotificationCenter.default.post(name: .keyboardAppearanceChanged, object: nil)
            self?.refresh()
        }
        controls.actions.onAutoSpace = { [weak self] in self?.settings.automaticWordSpace = $0 }
        controls.actions.onAutoCorrect = { [weak self] in self?.settings.autoCorrect = $0 }
        // 历史存在键盘自己的目录里；关掉的时间记在共享设置，键盘下次出现时删。
        controls.actions.onClipboardHistory = { [weak self] in self?.settings.clipboardHistory = $0 }
        controls.actions.onMode = { [weak self] in self?.settings.animatesCompletions = $0 }
        controls.actions.onSound = { [weak self] in self?.settings.setSoundEnabled($0) }
        controls.actions.onHaptics = { [weak self] in self?.settings.hapticsEnabled = $0 }
        controls.actions.onHoldForSymbols = { [weak self] in self?.settings.holdForSymbols = $0 }
        controls.actions.onNumberHintsOnly = { [weak self] in self?.settings.numberHintsOnly = $0 }
        controls.actions.onKeyPreview = { [weak self] in self?.settings.keyPreviewEnabled = $0 }
        controls.actions.onLoupe = { [weak self] in self?.settings.loupeEnabled = $0 }
        // 试打页每次出现都重读设置并配置引擎，这里只需写入。
        controls.actions.onLearnsWords = { [weak self] in self?.settings.learnsWords = $0 }
        controls.actions.onFuzzy = { [weak self] in self?.settings.fuzzyPinyin = $0 }
        controls.actions.onNineKey = { [weak self] in self?.settings.nineKey = $0 }
        controls.actions.onPinyinScheme = { [weak self] in self?.settings.pinyinScheme = $0 }
        controls.actions.onEmojiSuggestions = { [weak self] in self?.settings.emojiSuggestions = $0 }
        controls.actions.onOpenGestures = { [weak self] in self?.navigationController?.pushViewController(GestureGuideViewController(), animated: true) }
        controls.actions.onOpenPrivacy = { [weak self] in self?.navigationController?.pushViewController(SettingsDetailViewController(kind: .privacy), animated: true) }
        controls.actions.onOpenAbout = { [weak self] in self?.navigationController?.pushViewController(SettingsDetailViewController(kind: .about), animated: true) }
        controls.actions.onClearWords = { [weak self] done in
            guard let self else { return done(false) }
            settings.forgetKeptWords()
            // 九宫格方案只打中文时用，同会话的算法，免得试打页一连上就再换一次方案。
            let nineKey = settings.nineKey && settings.language == .chinese
            PinyinLoader.shared.load(learns: settings.learnsWords, fuzzy: settings.fuzzyPinyin,
                                     nineKey: nineKey, scheme: settings.pinyinScheme,
                                     emoji: settings.emojiSuggestions) { [settings] engine in
                let cleared = engine?.clearLearnedWords() == true
                // 引擎清除失败也记时间：键盘据此清它自己那份撤销过的词和词典。
                settings.recordLearnedWordsClear(writable: true)
                done(cleared)
            }
        }
#if DEBUG
        controls.showsCalibration = traitCollection.userInterfaceIdiom == .phone
#endif
        controls.calibration.addTarget(self, action: #selector(openCalibration), for: .touchUpInside)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        settings.reload()
        refresh()
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        controls.cancelClear()
    }
    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if isViewLoaded, previous?.userInterfaceStyle != traitCollection.userInterfaceStyle { refresh() }
    }
    private func refresh() {
        controls.display(settings)
        let scope = settings.isShared ? String(localized: "这些偏好与键盘扩展共享；键盘内的改动需开启完全访问才会同步回来。") : String(localized: "键盘扩展中的偏好可在键盘左上角单独设置。")
        controls.setHint(scope)
    }
    @objc private func openCalibration() { navigationController?.pushViewController(KeyboardCalibrationViewController(), animated: true) }
}

/// 隐私与关于子页：普通滚动文字页。
final class SettingsDetailViewController: UIViewController {
    enum Kind { case privacy, about }

    private let kind: Kind

    init(kind: Kind) {
        self.kind = kind
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        let titleText = kind == .privacy ? String(localized: "隐私") : String(localized: "关于")
        title = titleText
        WorkbenchStyle.styleSystemBar(navigationItem)
        navigationItem.backButtonTitle = String(localized: "返回")
        navigationItem.backButtonDisplayMode = .minimal
        view.backgroundColor = .systemGroupedBackground
        if kind == .privacy {
            let body = WorkbenchStyle.text(String(localized: "在其他 App 里听击键声需要开启「完全访问」，它用于播放声音、同步设置和显示粘贴按钮，不联网；手机静音时没有声音。输入内容不会上传。本机会记住你选过的词和撤销过纠正的词，可在设置中关闭或清除。这些词和试打草稿不进系统云备份。剪贴板内容只在你点「粘贴」时读取；开启剪贴板历史后才在本机保存。"),
                                           style: .body, size: 16, color: .label)
            body.accessibilityIdentifier = "settings.privacy.body"
            WorkbenchStyle.place(WorkbenchStyle.column([WorkbenchStyle.paperCard([body], color: .secondarySystemGroupedBackground)], spacing: 14), in: view)
        } else {
            let versionLabel = WorkbenchStyle.text(String(localized: "版本"), style: .footnote, size: 13, weight: .semibold, color: .secondaryLabel)
            let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
            let versionValue = WorkbenchStyle.text("\(short) (\(build))", style: .body, size: 17, color: .label)
            versionValue.accessibilityIdentifier = "about.version"

            let licenseTitle = WorkbenchStyle.text(String(localized: "开源许可"), style: .headline, size: 17, weight: .semibold, color: .label)
            let summary = WorkbenchStyle.text(String(localized: "拼音引擎 librime（BSD-3-Clause）；词库取自万象拼音 rime_wanxiang（amzxyz，CC BY 4.0），有删减。"),
                                             style: .body, size: 15, color: .label)
            let links = WorkbenchStyle.column([
                linkButton(String(localized: "librime 源码与许可"), url: "https://github.com/rime/librime", id: "about.link.librime"),
                linkButton(String(localized: "万象拼音 rime_wanxiang 源码"), url: "https://github.com/amzxyz/rime_wanxiang", id: "about.link.wanxiang"),
                linkButton(String(localized: "CC BY 4.0 许可全文"), url: "https://creativecommons.org/licenses/by/4.0/", id: "about.link.license")
            ], spacing: 6)
            var cards: [UIView] = [
                WorkbenchStyle.paperCard([versionLabel, versionValue], color: .secondarySystemGroupedBackground),
                WorkbenchStyle.paperCard([licenseTitle, summary, links], spacing: 12, color: .secondarySystemGroupedBackground)
            ]
            for notice in [("librime", String(localized: "librime 许可文本")), ("wanxiang", String(localized: "万象拼音许可文本")),
                           ("zillaslab", "Zilla Slab · SIL OFL 1.1")] {
                guard let text = noticeText(notice.0) else { continue }
                let label = WorkbenchStyle.text(text, style: .caption1, size: 11, color: .secondaryLabel)
                label.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .monospacedSystemFont(ofSize: 11, weight: .regular), maximumPointSize: 15)
                cards.append(WorkbenchStyle.paperCard([WorkbenchStyle.text(notice.1, style: .headline, size: 15, weight: .semibold, color: .label), label],
                                                      spacing: 10, color: .secondarySystemGroupedBackground))
            }
            WorkbenchStyle.place(WorkbenchStyle.column(cards, spacing: 14), in: view)
        }
    }

    private func noticeText(_ name: String) -> String? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "txt", subdirectory: "NOTICES") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    private func linkButton(_ title: String, url: String, id: String) -> UIButton {
        let button = UIButton(type: .system)
        var config = UIButton.Configuration.plain()
        config.title = title
        config.image = UIImage(systemName: "arrow.up.right")
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 11.5, weight: .medium)
        config.imagePlacement = .trailing
        config.imagePadding = 5
        config.baseForegroundColor = .tintColor
        config.contentInsets = .init(top: 8, leading: 0, bottom: 8, trailing: 0)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var updated = attributes
            updated.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: 15))
            return updated
        }
        button.configuration = config
        button.contentHorizontalAlignment = .leading
        button.accessibilityIdentifier = id
        button.addAction(UIAction { _ in
            if let target = URL(string: url) { UIApplication.shared.open(target) }
        }, for: .touchUpInside)
        return button
    }
}
