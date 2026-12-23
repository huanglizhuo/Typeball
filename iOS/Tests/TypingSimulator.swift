import XCTest

/// 测试用文本缓冲：同时充当 TypistTextProxy，模拟宿主文本框。
final class TextBuffer: TypistTextProxy {
    var text: String = ""
    var autocapitalizationType: UITextAutocapitalizationType = .sentences
    var keyboardType: UIKeyboardType = .default
    var returnKeyType: UIReturnKeyType = .default
    /// 模拟不给上下文的宿主。
    var withholdsContext = false
    var secure = false
    var autocorrectionType: UITextAutocorrectionType = .default
    var isSecureTextEntry: Bool { secure }

    /// 模拟迟到的宿主：插入后仍报告旧文本。
    var staleContext: String?

    var contextBefore: String? { withholdsContext ? nil : staleContext ?? text }
    var contextAfter: String?
    var documentID: UUID?
    /// 模拟宿主移动光标。
    var onMove: ((Int) -> Void)?

    func insertText(_ textToInsert: String) {
        text += textToInsert
    }

    func deleteBackward() {
        if !text.isEmpty { text.removeLast() }
    }

    func moveCursor(by steps: Int) { onMove?(steps) }

    func reset() {
        text = ""
    }
}

/// 把按键序列送入引擎并应用到缓冲，模拟“宿主 + 键盘”的完整输入通路。
/// autoCapitalize 依据缓冲当前状态计算，与 TypistKeyboardController 行为一致。
enum TypingSimulator {

    private static func sync(_ engine: KeyboardInputEngine, _ buffer: TextBuffer) {
        engine.setAutoCapitalize(
            AutoCapitalize.shouldCapitalize(contextBefore: buffer.contextBefore,
                                            type: buffer.autocapitalizationType),
            at: buffer.contextBefore)
    }

    @discardableResult
    static func type(_ keyIDs: [String],
                     into buffer: TextBuffer,
                     engine: KeyboardInputEngine,
                     time: inout TimeInterval,
                     interval: TimeInterval = 0.05) -> TimeInterval {
        for keyID in keyIDs {
            sync(engine, buffer)
            let event = engine.handleKey(keyID, at: time)
            if event.deleteCount > 0 { buffer.deleteBackward() }
            if let inserted = event.insertedText { buffer.insertText(inserted) }
            sync(engine, buffer)
            time += interval
        }
        return time
    }

    static func type(_ keyIDs: [String], autocapitalization: UITextAutocapitalizationType = .sentences) -> String {
        let buffer = TextBuffer()
        buffer.autocapitalizationType = autocapitalization
        var time: TimeInterval = 0
        TypingSimulator.type(keyIDs, into: buffer, engine: KeyboardInputEngine(), time: &time)
        return buffer.text
    }
}
