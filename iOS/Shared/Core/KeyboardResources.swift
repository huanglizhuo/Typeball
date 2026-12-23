import Foundation

extension Bundle {
    /// 词库、英文模型、贴图和音效只随键盘扩展打包一份，App 从内嵌的 .appex 里读。
    /// 扩展和单元测试读自己的 bundle。
    public static let keyboardResources: Bundle = {
        final class Marker {}
        let own = Bundle(for: Marker.self)
        guard own.bundleURL.pathExtension == "app" else { return own }
        guard let url = own.builtInPlugInsURL?.appendingPathComponent("TypeballKeyboard.appex"),
              let keyboard = Bundle(url: url) else { preconditionFailure("Missing TypeballKeyboard.appex") }
        return keyboard
    }()
}
