import UIKit

/// 依据宿主光标前上下文与自动大写类型，判断下一个字母是否应大写。
/// 纯函数：键盘扩展（textDocumentProxy）与主 App 试打页（UITextView）共用，测试共用。
public enum AutoCapitalize {

    /// - Parameters:
    ///   - contextBefore: 光标前文本。nil 表示宿主未提供上下文——此时不做自动大写
    ///     （无法判断，宁缺勿误）；空串表示文档开头。
    ///   - type: 宿主的 autocapitalizationType。
    public static func shouldCapitalize(contextBefore: String?,
                                        type: UITextAutocapitalizationType) -> Bool {
        switch type {
        case .none:
            return false
        case .allCharacters:
            return true
        case .words:
            guard let context = contextBefore else { return false }
            if context.isEmpty { return true }
            return context.last?.isWhitespace == true
        case .sentences:
            guard let context = contextBefore else { return false }
            if context.isEmpty { return true }
            // 句末标点或换行之后（只跳过空格/制表，不跳过换行）→ 新句首。
            guard let index = context.lastIndex(where: { !($0.isWhitespace && !$0.isNewline) }) else { return true }
            let ch = context[index]
            return ch.isNewline || ".!?".contains(ch)
        @unknown default:
            return false
        }
    }
}
