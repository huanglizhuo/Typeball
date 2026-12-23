import UIKit

enum KeyboardTheme: String, CaseIterable {
    case system, light, dark
    var title: String {
        switch self { case .system: return String(localized: "跟随系统"); case .light: return String(localized: "浅色"); case .dark: return String(localized: "深色") }
    }
    var style: UIUserInterfaceStyle {
        switch self { case .system: return .unspecified; case .light: return .light; case .dark: return .dark }
    }
}

/// 唯一的打字机（蓝键 IBM Selectric）。
enum TypewriterSkin {
    static let model = "IBM Selectric"

    /// `dark`：取 `dark/` 子目录里的深色版（只有机壳和键帽有，R25）。
    static func artwork(_ name: String, extension ext: String, dark: Bool = false) -> URL? {
        Bundle.keyboardResources.url(forResource: name, withExtension: ext,
                                     subdirectory: dark ? "selectric/dark" : "selectric")
    }
}

extension Notification.Name {
    static let keyboardAppearanceChanged = Notification.Name("Typeball.keyboardAppearanceChanged")
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat(rgb >> 16)/255, green: CGFloat((rgb >> 8) & 255)/255,
                  blue: CGFloat(rgb & 255)/255, alpha: 1)
    }
}
