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
    /// 是否支持系统原生的二维浮点光标拖动（进程内 UITextView，如主 App 试打页）。
    var supportsFloatingCursor: Bool { get }
    func beginFloatingCursor()
    func updateFloatingCursor(by delta: CGVector)
    func endFloatingCursor()
}

extension TypistTextProxy {
    public var documentID: UUID? { nil }
    public var contextAfter: String? { nil }
    public var hasSelection: Bool { false }
    public var keyboardType: UIKeyboardType { .default }
    public var returnKeyType: UIReturnKeyType { .default }
    public var isSecureTextEntry: Bool { false }
    public var autocorrectionType: UITextAutocorrectionType { .default }
    public var supportsFloatingCursor: Bool { false }
    public func beginFloatingCursor() {}
    public func updateFloatingCursor(by delta: CGVector) {}
    public func endFloatingCursor() {}
}

/// UITextView 适配（主 App 试打页）。
public final class TextViewProxy: NSObject, TypistTextProxy {

    private let textView: UITextView
    private var floatingPoint: CGPoint?
    private var floatingMinY: CGFloat = 0
    private var floatingMaxY: CGFloat = 0
    private var lastFloatingTime: CFTimeInterval = 0
    public private(set) var isFloatingCursorActive = false
    /// 浮点光标起止与实时坐标（位于 UITextView 内容坐标系），供试打纸面同步滚动。
    public var onFloatingCursorChanged: ((Bool) -> Void)?
    public var onFloatingCursorPoint: ((CGPoint) -> Void)?

    public init(textView: UITextView) {
        self.textView = textView
        super.init()
    }

    public var supportsFloatingCursor: Bool { true }

    public func beginFloatingCursor() {
        guard !isFloatingCursorActive else { return }
        textView.layoutManager.ensureLayout(for: textView.textContainer)
        let inset = textView.textContainerInset
        let used = textView.layoutManager.usedRect(for: textView.textContainer)
        let extra = textView.layoutManager.extraLineFragmentRect
        let contentBottom = max(used.maxY, extra.maxY)
        floatingMinY = inset.top
        floatingMaxY = max(inset.top + 18, inset.top + contentBottom)
        let start: CGPoint
        if let range = textView.selectedTextRange {
            let rect = textView.caretRect(for: range.end)
            if rect.midX.isFinite && rect.midY.isFinite {
                start = CGPoint(x: rect.midX, y: rect.midY)
            } else {
                start = CGPoint(x: inset.left, y: inset.top + 18)
            }
        } else {
            start = CGPoint(x: inset.left, y: inset.top + 18)
        }
        isFloatingCursorActive = true
        floatingPoint = start
        lastFloatingTime = CACurrentMediaTime()
        onFloatingCursorChanged?(true)
        textView.beginFloatingCursor(at: start)
    }

    public func updateFloatingCursor(by delta: CGVector) {
        if !isFloatingCursorActive { beginFloatingCursor() }
        guard var pt = floatingPoint else { return }
        let now = CACurrentMediaTime()
        let dt = now - lastFloatingTime
        lastFloatingTime = now
        let speedBoost: CGFloat
        if dt > 0.002 && dt < 0.15 {
            let speed = hypot(delta.dx, delta.dy) / CGFloat(dt)
            let ramp = min(1, max(0, (speed - 200) / 700))
            speedBoost = 1 + 0.8 * ramp
        } else {
            speedBoost = 1
        }
        let inset = textView.textContainerInset
        let minX = inset.left
        let maxX = max(minX, textView.bounds.width - inset.right)
        pt.x = min(maxX, max(minX, pt.x + delta.dx * 1.35 * speedBoost))
        pt.y = min(floatingMaxY, max(floatingMinY, pt.y + delta.dy * 1.2 * speedBoost))
        floatingPoint = pt
        onFloatingCursorPoint?(pt)
        if let pos = textView.closestPosition(to: pt),
           let range = textView.textRange(from: pos, to: pos),
           range != textView.selectedTextRange {
            textView.selectedTextRange = range
        }
        textView.updateFloatingCursor(at: pt)
    }

    public func endFloatingCursor() {
        guard isFloatingCursorActive else { return }
        if let pt = floatingPoint,
           let pos = textView.closestPosition(to: pt),
           let range = textView.textRange(from: pos, to: pos),
           range != textView.selectedTextRange {
            textView.selectedTextRange = range
        }
        isFloatingCursorActive = false
        floatingPoint = nil
        textView.endFloatingCursor()
        onFloatingCursorChanged?(false)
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
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        textView.insertText(text)
        textView.layoutManager.ensureLayout(for: textView.textContainer)
        textView.layoutIfNeeded()
        CATransaction.commit()
    }

    public func deleteBackward() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        textView.deleteBackward()
        textView.layoutManager.ensureLayout(for: textView.textContainer)
        textView.layoutIfNeeded()
        CATransaction.commit()
    }

    public var autocapitalizationType: UITextAutocapitalizationType {
        textView.autocapitalizationType
    }
}
