import XCTest

/// 测试用文本缓冲：同时充当 TypistTextProxy，模拟宿主文本框。
final class TextBuffer: TypistTextProxy {
    var text: String = ""
    var autocapitalizationType: UITextAutocapitalizationType = .sentences

    var contextBefore: String? { text }

    func insertText(_ textToInsert: String) {
        text += textToInsert
    }

    func deleteBackward() {
        if !text.isEmpty { text.removeLast() }
    }

    func moveCursor(by steps: Int) {}

    func reset() {
        text = ""
    }
}

/// 把按键序列送入引擎并应用到缓冲，模拟“宿主 + 键盘”的完整输入通路。
/// autoCapitalize 依据缓冲当前状态计算，与 TypistKeyboardController 行为一致。
enum TypingSimulator {

    @discardableResult
    static func type(_ keyIDs: [String],
                     into buffer: TextBuffer,
                     engine: KeyboardInputEngine,
                     time: inout TimeInterval,
                     interval: TimeInterval = 0.05) -> TimeInterval {
        for keyID in keyIDs {
            let autoCap = AutoCapitalize.shouldCapitalize(
                contextBefore: buffer.contextBefore,
                type: buffer.autocapitalizationType)
            let event = engine.handleKey(keyID, at: time, autoCapitalize: autoCap)
            if event.deleteCount > 0 { buffer.deleteBackward() }
            if let inserted = event.insertedText { buffer.insertText(inserted) }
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
