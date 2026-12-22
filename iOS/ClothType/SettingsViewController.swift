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
        title = "设置"
        controls.onLanguage = { [weak self] in self?.settings.language = $0 }
        controls.onTheme = { [weak self] in
            self?.settings.theme = $0
            NotificationCenter.default.post(name: .keyboardAppearanceChanged, object: nil)
            self?.refresh()
        }
        controls.onAutoSpace = { [weak self] in self?.settings.automaticWordSpace = $0 }
        controls.onMode = { [weak self] in self?.settings.animatesCompletions = $0 }
        controls.onSound = { [weak self] in self?.settings.setSoundEnabled($0) }
        controls.showsCalibration = traitCollection.userInterfaceIdiom == .phone
        controls.calibration.addTarget(self, action: #selector(openCalibration), for: .touchUpInside)
        let scope = settings.isShared ? "这些偏好与键盘扩展共享；键盘内的改动需开启完全访问才会同步回来。" : "键盘扩展中的偏好可在键盘左上角单独设置。"
        controls.setHint(scope + "\n\n扩展播放音效需要完全访问。输入内容不会上传。中文输入会在本机记住你选过的词，可在设置中关闭或清除。\n\n拼音引擎 librime（BSD-3-Clause）；词库取自万象拼音 rime_wanxiang（amzxyz，CC BY 4.0），有删减。")
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        settings.reload()
        refresh()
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
