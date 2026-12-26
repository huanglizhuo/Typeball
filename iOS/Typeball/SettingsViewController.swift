import UIKit

final class SettingsViewController: UIViewController {
    private let controls: MachineSettingsView
    private var settings = KeyboardSettings()

    init() {
        controls = MachineSettingsView(inApp: true, appearance: .init(
            page: WorkbenchStyle.page, paper: WorkbenchStyle.paper, ink: WorkbenchStyle.ink,
            muted: WorkbenchStyle.muted, rule: WorkbenchStyle.line, action: WorkbenchStyle.action,
            accent: WorkbenchStyle.redInk, keyFace: WorkbenchStyle.keyFace, keyInk: WorkbenchStyle.keyInk))
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() { view = controls }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "设置")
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
        controls.actions.onKeyPreview = { [weak self] in self?.settings.keyPreviewEnabled = $0 }
        // 试打页每次出现都重读设置并配置引擎，这里只需写入。
        controls.actions.onLearnsWords = { [weak self] in self?.settings.learnsWords = $0 }
        controls.actions.onFuzzy = { [weak self] in self?.settings.fuzzyPinyin = $0 }
        controls.actions.onClearWords = { [weak self] done in
            guard let self else { return done(false) }
            settings.forgetKeptWords()
            PinyinLoader.shared.load(learns: settings.learnsWords, fuzzy: settings.fuzzyPinyin) { [settings] engine in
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
        let scope = settings.isShared ? String(localized: "这些偏好与键盘扩展共享；键盘内的改动需开启完全访问才会同步回来。") : String(localized: "键盘扩展中的偏好可在键盘左上角单独设置。")
        controls.setHint([scope,
                          String(localized: "在其他 App 里听击键声需要开启「完全访问」，它用于播放声音、同步设置和显示粘贴按钮，不联网；手机静音时没有声音。输入内容不会上传。本机会记住你选过的词和撤销过纠正的词，可在设置中关闭或清除。这些词和试打草稿不进系统云备份。剪贴板内容只在你点「粘贴」时读取；开启剪贴板历史后才在本机保存。"),
                          String(localized: "拼音引擎 librime（BSD-3-Clause）；词库取自万象拼音 rime_wanxiang（amzxyz，CC BY 4.0），有删减。")].joined(separator: "\n\n"))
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
    }
    @objc private func openCalibration() { navigationController?.pushViewController(KeyboardCalibrationViewController(), animated: true) }
}
