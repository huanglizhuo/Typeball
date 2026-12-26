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

/// 04a/01a 脚本化模拟宿主：真实维护光标前后两段文字，可模拟部分上下文、发送、切框与只读代理计数。
final class ScriptedHostProxy: TypistTextProxy {
    var text: String // 光标前全文（宿主真实文档前段）
    var after: String // 光标后全文
    var documentID: UUID? = UUID()
    var keyboardType: UIKeyboardType = .default
    var autocapitalizationType: UITextAutocapitalizationType = .sentences
    var returnKeyType: UIReturnKeyType = .default
    var secure = false
    var isSecureTextEntry: Bool { secure }
    var withholdsContext = false
    var partialWindow: Int?
    var inserts = 0
    var deletes = 0
    var insertedPayloads: [String] = []

    var fullDocument: String { text + after }

    init(text: String = "", after: String = "") {
        self.text = text
        self.after = after
    }

    var contextBefore: String? {
        if withholdsContext { return nil }
        return partialWindow.map { String(text.suffix($0)) } ?? text
    }
    var contextAfter: String? { after }

    func insertText(_ newText: String) {
        text += newText
        inserts += 1
        insertedPayloads.append(newText)
    }

    func deleteBackward() {
        if !text.isEmpty { text.removeLast() }
        deletes += 1
    }

    func moveCursor(by steps: Int) {
        if steps < 0 {
            for _ in 0..<min(-steps, text.count) { after = String(text.removeLast()) + after }
        } else {
            for _ in 0..<min(steps, after.count) { text.append(after.removeFirst()) }
        }
    }
}

/// 可控时钟下的重复定时器工厂：只由 advance(to:) 推进，用于确定性验证 0/50/115 ms。
final class ManualTicker {
    private struct Entry {
        let id: UUID
        let interval: TimeInterval
        var next: TimeInterval
        var cancelled: Bool
        let action: () -> Void
    }
    private(set) var now: TimeInterval = 0
    private(set) var createdTimers = 0
    private var entries: [Entry] = []

    func factory(_ interval: TimeInterval, _ action: @escaping () -> Void) -> () -> Void {
        createdTimers += 1
        let id = UUID()
        entries.append(Entry(id: id, interval: interval, next: now + interval, cancelled: false, action: action))
        return { [weak self] in
            guard let self, let index = self.entries.firstIndex(where: { $0.id == id }) else { return }
            self.entries[index].cancelled = true
        }
    }

    func advance(to target: TimeInterval) {
        while let index = entries.indices
            .filter({ !entries[$0].cancelled && entries[$0].next <= target })
            .min(by: { entries[$0].next < entries[$1].next }) {
            now = entries[index].next
            entries[index].next += entries[index].interval
            let action = entries[index].action
            action()
        }
        now = target
    }
}
