import UIKit

/// Scene 生命周期（iOS 26 要求显式采用，否则触发 NoSceneLifecycleAdoption 运行时崩溃）。
/// 场景配置见 Info.plist 的 UIApplicationSceneManifest。
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?

    func scene(_ scene: UIScene,
               willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        window = UIWindow(windowScene: windowScene)
        recordSystemStyle(windowScene)
        if #available(iOS 17.0, *) {
            windowScene.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (env: UITraitEnvironment, _) in
                self?.recordSystemStyle(env as? UIWindowScene)
            }
        }
        applyTheme()
        NotificationCenter.default.addObserver(self, selector: #selector(applyTheme),
            name: .keyboardAppearanceChanged, object: nil)
        let root = ProcessInfo.processInfo.arguments.contains("-ct-perf-host")
            ? PerformanceHostViewController() : RootViewController()
        let navigation = UINavigationController(rootViewController: root)
        WorkbenchStyle.style(navigation)
        window?.rootViewController = navigation
        window?.makeKeyAndVisible()
    }

    private func recordSystemStyle(_ windowScene: UIWindowScene?) {
        guard let style = windowScene?.traitCollection.userInterfaceStyle,
              style == .light || style == .dark else { return }
        KeyboardSettings().lastKnownSystemStyle = style
    }

    @objc private func applyTheme() { window?.overrideUserInterfaceStyle = KeyboardSettings().theme.style }
    func sceneDidEnterBackground(_ scene: UIScene) { TrialViewController.invalidateDockedHeight() }
    func sceneWillEnterForeground(_ scene: UIScene) {
        recordSystemStyle(window?.windowScene)
        applyTheme()
    }
}
