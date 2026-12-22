import CRime
import Foundation

/// 全拼输入：对 librime C API 的最小封装。librime 是进程级单例，只在主线程使用。
final class PinyinEngine {

    struct State: Equatable {
        var preedit = ""
        var candidates: [String] = []
    }

    /// 词库缺失或无法加载时为 nil，键盘退回英文。
    static let shared: PinyinEngine? = {
        guard let data = Bundle(for: PinyinEngine.self).url(forResource: "pinyin-data", withExtension: nil),
              let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        return PinyinEngine(dataDirectory: data, userDirectory: support.appendingPathComponent("Rime"))
    }()

    private(set) var state = State()
    private let api: RimeApi
    private var session: RimeSessionId = 0

    init?(dataDirectory: URL, userDirectory: URL) {
        guard let api = rime_get_api()?.pointee else { return nil }
        self.api = api
        do {
            try FileManager.default.createDirectory(at: userDirectory, withIntermediateDirectories: true)
        } catch { return nil }

        // librime 会复制这些字符串，调用结束后即可释放。
        var allocated: [UnsafeMutablePointer<CChar>] = []
        defer { allocated.forEach { free($0) } }
        func cString(_ text: String) -> UnsafePointer<CChar>? {
            guard let copy = strdup(text) else { return nil }
            allocated.append(copy)
            return UnsafePointer(copy)
        }
        var traits = RimeTraits()
        traits.data_size = Int32(MemoryLayout<RimeTraits>.size - MemoryLayout<Int32>.size)
        traits.shared_data_dir = cString(dataDirectory.path)
        traits.prebuilt_data_dir = cString(dataDirectory.appendingPathComponent("build").path)
        traits.user_data_dir = cString(userDirectory.path)
        traits.staging_dir = cString(userDirectory.appendingPathComponent("build").path)
        traits.distribution_name = cString("ClothType")
        traits.distribution_code_name = cString("clothtype")
        traits.distribution_version = cString("1")
        traits.app_name = cString("rime.clothtype")
        traits.log_dir = cString("")
        traits.min_log_level = 2
        api.setup?(&traits)
        api.initialize?(&traits)

        session = api.create_session?() ?? 0
        guard session != 0, api.select_schema?(session, "clothtype_pinyin") != 0 else { return nil }
    }

    var isComposing: Bool { !rawInput.isEmpty }

    var rawInput: String {
        api.get_input?(session).map { String(cString: $0) } ?? ""
    }

    /// 接收 a–z 与隔音符；引擎不受理时返回 false。
    @discardableResult
    func type(_ character: Character) -> Bool {
        guard let code = character.asciiValue, api.process_key?(session, Int32(code), 0) != 0 else { return false }
        refresh()
        return true
    }

    func deleteBackward() {
        _ = api.set_input?(session, String(rawInput.dropLast()))
        refresh()
    }

    /// 选择候选；整串拼音都转换完时返回要上屏的文字，否则继续选剩余部分。
    func select(_ index: Int) -> String? {
        guard state.candidates.indices.contains(index),
              api.select_candidate?(session, index) != 0 else { return nil }
        let text = takeCommit()
        refresh()
        return text
    }

    /// 用首选转换剩余拼音；无候选的部分按原文上屏。
    func commitFirst() -> String {
        // 每次选择至少消耗一个字母，因此循环次数以输入长度为界。
        for _ in rawInput where !state.candidates.isEmpty {
            if let text = select(0) { return text }
        }
        let raw = rawInput
        _ = api.commit_composition?(session)
        let text = takeCommit() ?? raw
        reset()
        return text
    }

    func reset() {
        api.clear_composition?(session)
        refresh()
    }

    private func takeCommit() -> String? {
        var commit = RimeCommit()
        commit.data_size = Int32(MemoryLayout<RimeCommit>.size - MemoryLayout<Int32>.size)
        guard api.get_commit?(session, &commit) != 0 else { return nil }
        defer { _ = api.free_commit?(&commit) }
        return commit.text.map { String(cString: $0) }
    }

    private func refresh() {
        var context = RimeContext()
        context.data_size = Int32(MemoryLayout<RimeContext>.size - MemoryLayout<Int32>.size)
        guard api.get_context?(session, &context) != 0 else { state = State(); return }
        defer { _ = api.free_context?(&context) }
        let menu = context.menu
        state = State(
            preedit: context.composition.preedit.map { String(cString: $0) } ?? "",
            candidates: (0..<Int(menu.num_candidates)).compactMap { index in
                menu.candidates[index].text.map { String(cString: $0) }
            })
    }
}

/// 中文模式下的标点：半角键位输出全角标点。
enum ChinesePunctuation {
    static func convert(_ text: String, after context: String?) -> String {
        // 3.14、10:30、1,000 中的符号保持半角。
        if [".", ",", ":"].contains(text), let last = context?.last, last.isASCII, last.isNumber { return text }
        switch text {
        case ",": return "，"
        case ".": return "。"
        case "?": return "？"
        case "!": return "！"
        case ":": return "："
        case ";": return "；"
        case "(": return "（"
        case ")": return "）"
        case "<": return "《"
        case ">": return "》"
        case "[": return "【"
        case "]": return "】"
        case "\\": return "、"
        case "\"": return opens("“", "”", context) ? "“" : "”"
        case "'", "’": return opens("‘", "’", context) ? "‘" : "’"
        default: return text
        }
    }

    /// 上下文里最近的一个引号若是左引号，则这次闭合。
    private static func opens(_ left: Character, _ right: Character, _ context: String?) -> Bool {
        context?.last(where: { $0 == left || $0 == right }) != left
    }
}
