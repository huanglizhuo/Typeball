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

struct TypewriterSkin: Decodable, Equatable {
    let id, name, artDirectory, soundDirectory: String
    let referenceWidth, referenceHeight: CGFloat
    let railInset: CGFloat?
    let model, barInk, caseColor: String?

    /// `dark`：取 `dark/` 子目录里的深色版（只有机壳和键帽有，R25）。
    func artwork(_ name: String, extension ext: String, dark: Bool = false) -> URL? {
        Bundle(for: BundleMarker.self).url(forResource: name, withExtension: ext,
                                           subdirectory: dark ? artDirectory + "/dark" : artDirectory)
    }

    private final class BundleMarker {}
    static let available: [Self] = {
        guard let url = Bundle(for: BundleMarker.self).url(forResource: "skins", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let skins = try? JSONDecoder().decode([Self].self, from: data), !skins.isEmpty else {
            preconditionFailure("Missing bundled typewriter skins")
        }
        return skins
    }()

    static var selectric: Self { available[0] }

    static func resolve(_ id: String?) -> Self {
        available.first { $0.id == id } ?? available[0]
    }
}

extension Notification.Name {
    static let keyboardAppearanceChanged = Notification.Name("ClothType.keyboardAppearanceChanged")
}

extension UIColor {
    convenience init?(skinHex string: String) {
        guard let rgb = UInt32(string, radix: 16), string.count == 6 else { return nil }
        self.init(red: CGFloat(rgb >> 16)/255, green: CGFloat((rgb >> 8) & 255)/255,
                  blue: CGFloat(rgb & 255)/255, alpha: 1)
    }
}
