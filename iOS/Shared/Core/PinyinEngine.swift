import CRime
import Foundation

/// 模糊音分组；rawValue 是方案名里的字母。
enum FuzzyPinyin: String, CaseIterable {
    case zcs = "z"   // z/zh、c/ch、s/sh
    case nasal = "n" // an/ang、en/eng、in/ing
    case nl = "l"    // n/l
}

/// 全拼输入：对 librime C API 的最小封装。librime 是进程级单例，只在主线程使用。
final class PinyinEngine {

    struct State: Equatable {
        var preedit = ""
        var candidates: [String] = []
        /// candidates 之后是否还有，用 loadMore() 取。
        var hasMore = false
    }

    /// 词库缺失或无法加载时为 nil，键盘退回英文。失败不缓存，下次访问再试。
    static var shared: PinyinEngine? {
        if instance == nil { instance = bundled() }
        return instance
    }
    private static var instance: PinyinEngine?

    private static func bundled() -> PinyinEngine? {
        guard let data = Bundle(for: PinyinEngine.self).url(forResource: "pinyin-data", withExtension: nil),
              let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        return PinyinEngine(dataDirectory: data, userDirectory: support.appendingPathComponent("Rime"))
    }

    private(set) var state = State()
    private(set) var learns = true
    private(set) var fuzzy: Set<FuzzyPinyin> = []
    private let api: RimeApi
    private let userDirectory: URL
    private var session: RimeSessionId = 0
    private static let batch = 50

    init?(dataDirectory: URL, userDirectory: URL) {
        guard let api = rime_get_api()?.pointee else { return nil }
        self.api = api
        self.userDirectory = userDirectory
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
        traits.distribution_name = cString("Typeball")
        traits.distribution_code_name = cString("typeball")
        traits.distribution_version = cString("1")
        traits.app_name = cString("rime.typeball")
        traits.log_dir = cString("")
        traits.min_log_level = 2
        // 失败后重试会再走到这里：关闭了日志的 librime 里 setup 只记路径，
        // initialize 跳过已加载的模块，可以重复调用。
        api.setup?(&traits)
        api.initialize?(&traits)

        session = api.create_session?() ?? 0
        guard session != 0, selectSchema() else {
            _ = api.destroy_session?(session)
            return nil
        }
    }

    /// 切换是否记词与模糊音；值有变化时放弃正在进行的组合。
    func configure(learns: Bool, fuzzy: Set<FuzzyPinyin>) {
        guard learns != self.learns || fuzzy != self.fuzzy else { return }
        self.learns = learns
        self.fuzzy = fuzzy
        reset()
        selectSchema()
    }

    /// 追加下一批候选。
    func loadMore() {
        guard state.hasMore else { return }
        state.candidates += candidates(from: state.candidates.count, limit: Self.batch)
        state.hasMore = !candidates(from: state.candidates.count, limit: 1).isEmpty
    }

    /// 删除已学词语（内置词库和其他文件不动），之后按原配置继续可用。正在进行的组合会丢弃。
    @discardableResult
    func clearLearnedWords() -> Bool {
        // 会话持有打开的 LevelDB：先销毁会话让它关闭，删完再重建。
        api.cleanup_all_sessions?()
        var removed = true
        do {
            let files = try FileManager.default.contentsOfDirectory(at: userDirectory, includingPropertiesForKeys: nil)
            for file in files where file.lastPathComponent.hasPrefix("clothtype_pinyin.userdb") {
                try FileManager.default.removeItem(at: file)
            }
        } catch { removed = false }
        session = api.create_session?() ?? 0
        let loaded = selectSchema()
        refresh()
        return removed && loaded
    }

    /// 当前配置的方案；加载不了时退回同样记词状态的无模糊音方案。都不行则停在不可用的方案上：
    /// 宁可打不了中文，也不能在 learns == false 时记词。
    @discardableResult
    private func selectSchema() -> Bool {
        let suffix = learns ? "" : "_private"
        let letters = FuzzyPinyin.allCases.filter(fuzzy.contains).map(\.rawValue).joined()
        // 方案和用户词典保留改名前的名字，与 Android 一致，学过的词才还在。
        let plain = "clothtype_pinyin" + suffix
        let wanted = letters.isEmpty ? plain : "clothtype_pinyin_" + letters + suffix
        return select(wanted) || select(plain)
    }

    private func select(_ schema: String) -> Bool {
        // 方案不存在时 select_schema 也返回成功，所以再读一遍配置确认。
        guard api.select_schema?(session, schema) != 0 else { return false }
        var config = RimeConfig()
        guard api.schema_open?(schema, &config) != 0 else { return false }
        defer { _ = api.config_close?(&config) }
        return api.config_get_cstring?(&config, "schema/schema_id") != nil
    }

    private func candidates(from index: Int, limit: Int) -> [String] {
        var iterator = RimeCandidateListIterator()
        guard api.candidate_list_from_index?(session, &iterator, Int32(index)) != 0 else { return [] }
        defer { api.candidate_list_end?(&iterator) }
        var result: [String] = []
        while result.count < limit, api.candidate_list_next?(&iterator) != 0, let text = iterator.candidate.text {
            result.append(String(cString: text))
        }
        return result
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
        let page = (0..<Int(menu.num_candidates)).compactMap { index in
            menu.candidates[index].text.map { String(cString: $0) }
        }
        state = State(
            preedit: context.composition.preedit.map { String(cString: $0) } ?? "",
            candidates: page,
            hasMore: !page.isEmpty && !candidates(from: page.count, limit: 1).isEmpty)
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
        case "^": return "……"
        case "_": return "——"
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
