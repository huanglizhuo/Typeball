import UIKit

/// Scene 生命周期（iOS 26 要求显式采用，否则触发 NoSceneLifecycleAdoption 运行时崩溃）。
/// 场景配置见 Info.plist 的 UIApplicationSceneManifest。
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    private static var hasStartedLaunchAnimation = false
    var window: UIWindow?

    func scene(_ scene: UIScene,
               willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        window = UIWindow(windowScene: windowScene)
        applyTheme()
        NotificationCenter.default.addObserver(self, selector: #selector(applyTheme),
            name: .keyboardAppearanceChanged, object: nil)
        if !Self.hasStartedLaunchAnimation,
           let videoURL = Bundle.main.url(forResource: "LaunchAnimation", withExtension: "mp4") {
            Self.hasStartedLaunchAnimation = true
            window?.rootViewController = LaunchAnimationViewController(videoURL: videoURL) { [weak self] in
                self?.showMainInterface()
            }
        } else {
            showMainInterface()
        }
        window?.makeKeyAndVisible()
    }

    private func showMainInterface() {
        let navigation = UINavigationController(rootViewController: RootViewController())
        WorkbenchStyle.style(navigation)
        window?.rootViewController = navigation
    }

    @objc private func applyTheme() { window?.overrideUserInterfaceStyle = KeyboardSettings().theme.style }
    func sceneDidEnterBackground(_ scene: UIScene) {
        (window?.rootViewController as? LaunchAnimationViewController)?.finish()
        TrialViewController.invalidateDockedHeight()
    }
    func sceneWillEnterForeground(_ scene: UIScene) { applyTheme() }
}
