import UIKit

/// 输入目标的最小接口：键盘扩展的 textDocumentProxy 与主 App 试打页的 UITextView
/// 都适配到这里，使 TypistKeyboardController 可以在两种宿主下复用。
public protocol TypistTextProxy: AnyObject {
    /// 光标前上下文；宿主不给上下文时为 nil。
    var contextBefore: String? { get }
    var contextAfter: String? { get }
    /// 有选区时退格删的是选区，删字记录不能算它（R63.5）。
    var hasSelection: Bool { get }
    var documentID: UUID? { get }
    var keyboardType: UIKeyboardType { get }
    var returnKeyType: UIReturnKeyType { get }
    /// 密码框：不出按键预览。
    var isSecureTextEntry: Bool { get }
    func moveCursor(by steps: Int)
    func insertText(_ text: String)
    func deleteBackward()
    var autocapitalizationType: UITextAutocapitalizationType { get }
    /// .no 时不自动纠错。试打页沿用默认值：它的纸面关掉的只是系统自带的纠错。
    var autocorrectionType: UITextAutocorrectionType { get }
}

extension TypistTextProxy {
    public var documentID: UUID? { nil }
    public var contextAfter: String? { nil }
    public var hasSelection: Bool { false }
    public var keyboardType: UIKeyboardType { .default }
    public var returnKeyType: UIReturnKeyType { .default }
    public var isSecureTextEntry: Bool { false }
    public var autocorrectionType: UITextAutocorrectionType { .default }
}

/// UITextView 适配（主 App 试打页）。
public final class TextViewProxy: NSObject, TypistTextProxy {

    private let textView: UITextView

    public init(textView: UITextView) {
        self.textView = textView
        super.init()
    }

    public var contextBefore: String? {
        let storage = textView.text as NSString
        let location = textView.selectedRange.location
        guard textView.selectedRange.length == 0, location <= storage.length else { return nil }
        return storage.substring(to: location)
    }

    public var contextAfter: String? {
        let text = textView.text as NSString
        let end = NSMaxRange(textView.selectedRange)
        return end <= text.length ? text.substring(from: end) : nil
    }
    public var hasSelection: Bool { textView.selectedRange.length > 0 }
    public var keyboardType: UIKeyboardType { textView.keyboardType }
    public var returnKeyType: UIReturnKeyType { textView.returnKeyType }
    public var isSecureTextEntry: Bool { textView.isSecureTextEntry }

    public func moveCursor(by steps: Int) {
        guard steps != 0, let range = textView.selectedTextRange else { return }
        var position = steps < 0 ? range.start : range.end
        let direction: UITextLayoutDirection = steps < 0 ? .left : .right
        for _ in 0..<abs(steps) {
            guard let next = textView.position(from: position, in: direction, offset: 1) else { break }
            position = next
        }
        textView.selectedTextRange = textView.textRange(from: position, to: position)
    }

    public func insertText(_ text: String) {
        textView.insertText(text)
    }

    public func deleteBackward() {
        textView.deleteBackward()
    }

    public var autocapitalizationType: UITextAutocapitalizationType {
        textView.autocapitalizationType
    }
}
