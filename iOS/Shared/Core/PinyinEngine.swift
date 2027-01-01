import CRime
import Foundation

/// 模糊音分组；rawValue 是方案名里的字母。
enum FuzzyPinyin: String, CaseIterable {
    case zcs = "z"   // z/zh、c/ch、s/sh
    case nasal = "n" // an/ang、en/eng、in/ing
    case nl = "l"    // n/l
}

/// 全拼输入：对 librime C API 的最小封装。librime 是进程级单例：在哪个线程创建都行（见 PinyinLoader），之后只在主线程使用。
final class PinyinEngine {

    struct State: Equatable {
        var preedit = ""
        var candidates: [String] = []
        /// candidates 之后是否还有，用 loadMore() 取。
        var hasMore = false
    }

    /// R21 邻键纠错的一项：换过一个字母的拼音，以及它的第 index 个候选（能转换整串）。
    struct Correction: Equatable {
        let word: String
        let letters: String
        let index: Int
    }

    /// items 排在原有候选的下标 at 之前。
    struct Corrections: Equatable {
        let items: [Correction]
        let at: Int
    }

    /// 原拼音和换过字母的拼音都只看前这么多个候选。
    private static let scanned = 10

    /// 随应用打包的词库；缺失或无法加载时为 nil。只经 PinyinLoader 调用。
    fileprivate static func bundled(learns: Bool, fuzzy: Set<FuzzyPinyin>) -> PinyinEngine? {
        guard let data = Bundle.keyboardResources.url(forResource: "pinyin-data", withExtension: nil),
              let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        return PinyinEngine(dataDirectory: data, userDirectory: support.appendingPathComponent("Rime"),
                            learns: learns, fuzzy: fuzzy)
    }

    private(set) var state = State()
    /// R44 后续词表，随引擎在后台打开；缺了就不联想。
    var nextTable: EnglishLanguageModel?
    private(set) var learns = true
    private(set) var fuzzy: Set<FuzzyPinyin> = []
    private let api: RimeApi
    private let userDirectory: URL
    /// 0 表示已关闭。记词方案的会话开着时持有 userdb/LOCK 的文件锁，带着它被挂起会被系统杀掉
    /// （0xDEAD10CC），所以只在用到时打开，收起、退后台、断言到期时 close()。
    private var session: RimeSessionId = 0
    /// close() 时留下的原拼音，下次打开时打回去。
    private var suspended = ""
    private var released: DispatchSemaphore?
    /// 系统要挂起进程前以 true 再调一次闭包；测试可替换。
    var expiringActivity: (@escaping (Bool) -> Void) -> Void = {
        ProcessInfo.processInfo.performExpiringActivity(withReason: "rime userdb", using: $0)
    }
    private static let batch = 50

    /// 一开始就按 learns 与 fuzzy 选方案：不记词时从不加载记词方案，也不必加载两次。
    init?(dataDirectory: URL, userDirectory: URL, learns: Bool = true, fuzzy: Set<FuzzyPinyin> = []) {
        self.learns = learns
        self.fuzzy = fuzzy
        guard let api = rime_get_api()?.pointee else { return nil }
        self.api = api
        self.userDirectory = userDirectory
        nextTable = EnglishLanguageModel(url: dataDirectory.appendingPathComponent("next.sqlite"))
        do {
            try FileManager.default.createDirectory(at: userDirectory, withIntermediateDirectories: true)
        } catch { return nil }
        userDirectory.excludeFromBackup()  // R40.3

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

        // 这里在后台线程：只检查方案能读，不建会话，所以加载完成时不持锁。
        guard readable(plainSchema) else { return nil }
    }

    deinit { close() }

    /// 释放会话与用户词典的文件锁；组合与 state 保留，下次用到时自动重开。
    func close() {
        guard session != 0 else { return }
        suspended = rawInput
        _ = api.destroy_session?(session)
        session = 0
        released?.signal()
        released = nil
    }

    // ponytail: 重开约 30 ms、进程内首次约 90 ms（模拟器实测），都落在按键上；若能感觉到，改在 keyboardWillAppear 里预开。
    private func open() {
        guard session == 0 else { return }
        session = api.create_session?() ?? 0
        guard session != 0 else { return }
        holdAssertion()
        selectSchema()
        guard !suspended.isEmpty else { return }
        let shown = state.candidates.count
        retype(suspended)
        suspended = ""
        refresh()
        while state.candidates.count < shown, state.hasMore { loadMore() }
    }

    /// 兜底：不经过任何生命周期回调的挂起。会话开着时占一个后台活动，到期就关。
    private func holdAssertion() {
        let released = DispatchSemaphore(value: 0)
        self.released = released
        expiringActivity { [weak self] expired in
            guard expired else { return released.wait() }
            DispatchQueue.main.sync { self?.close() }
        }
    }

    /// 切换是否记词与模糊音；值有变化时放弃正在进行的组合。
    func configure(learns: Bool, fuzzy: Set<FuzzyPinyin>) {
        guard learns != self.learns || fuzzy != self.fuzzy else { return }
        self.learns = learns
        self.fuzzy = fuzzy
        reset()
        if session != 0 { selectSchema() }
    }

    /// 追加下一批候选。
    func loadMore() {
        guard state.hasMore else { return }
        open()
        state.candidates += candidates(from: state.candidates.count, limit: Self.batch)
        state.hasMore = !candidates(from: state.candidates.count, limit: 1).isEmpty
    }

    /// 删除已学词语（内置词库和其他文件不动），之后按原配置继续可用。正在进行的组合会丢弃。
    @discardableResult
    func clearLearnedWords() -> Bool {
        // 会话持有打开的 LevelDB：先销毁会话让它关闭；下次用到时重建。
        reset()
        close()
        var removed = true
        do {
            let files = try FileManager.default.contentsOfDirectory(at: userDirectory, includingPropertiesForKeys: nil)
            for file in files where file.lastPathComponent.hasPrefix("clothtype_pinyin.userdb") {
                try FileManager.default.removeItem(at: file)
            }
        } catch { removed = false }
        return removed
    }

    /// 当前配置的方案；加载不了时退回同样记词状态的无模糊音方案。都不行则停在不可用的方案上：
    /// 宁可打不了中文，也不能在 learns == false 时记词。
    @discardableResult
    private func selectSchema() -> Bool {
        let suffix = learns ? "" : "_private"
        let letters = FuzzyPinyin.allCases.filter(fuzzy.contains).map(\.rawValue).joined()
        let wanted = letters.isEmpty ? plainSchema : "clothtype_pinyin_" + letters + suffix
        return select(wanted) || select(plainSchema)
    }

    /// 方案和用户词典保留改名前的名字，与 Android 一致，学过的词才还在。
    private var plainSchema: String { "clothtype_pinyin" + (learns ? "" : "_private") }

    private func select(_ schema: String) -> Bool {
        // 方案不存在时 select_schema 也返回成功，所以再读一遍配置确认。
        guard api.select_schema?(session, schema) != 0 else { return false }
        return readable(schema)
    }

    private func readable(_ schema: String) -> Bool {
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
        session == 0 ? suspended : api.get_input?(session).map { String(cString: $0) } ?? ""
    }

    /// 接收 a–z 与隔音符；引擎不受理时返回 false。
    @discardableResult
    func type(_ character: Character) -> Bool {
        open()
        guard let code = character.asciiValue, api.process_key?(session, Int32(code), 0) != 0 else { return false }
        refresh()
        return true
    }

    func deleteBackward() {
        open()
        _ = api.set_input?(session, String(rawInput.dropLast()))
        refresh()
    }

    /// 选择候选；整串拼音都转换完时返回要上屏的文字，否则继续选剩余部分。
    func select(_ index: Int) -> String? {
        let shown = state.candidates
        open()
        // 重开后丢了逐词选择，列表可能不同：不能按旧下标选。
        guard state.candidates == shown, shown.indices.contains(index),
              api.select_candidate?(session, index) != 0 else { return nil }
        let text = takeCommit()
        refresh()
        return text
    }

    /// R21：neighbors 按 rawInput 的字母给出落点偏向的邻键。只在拼音不完整、还没选过词时查询；
    /// 借用当前会话，查完把原拼音打回去，组合与候选不变。
    func corrections(neighbors: [Character?]) -> Corrections? {
        let typed = rawInput
        // 关着时不为查纠错重开：退后台后的界面刷新也会走到这里。
        guard session != 0, untouched, neighbors.count == typed.count, !typed.contains("'"), !EnglishMix.isFullPinyin(typed) else { return nil }
        let swaps = neighbors.enumerated().compactMap { at, neighbor -> (syllables: Int, at: Int, letters: String)? in
            guard let neighbor else { return nil }
            var letters = Array(typed)
            letters[at] = neighbor
            return EnglishMix.syllableCount(String(letters)).map { ($0, at, String(letters)) }
        }.sorted { ($0.syllables, -$0.at) < ($1.syllables, -$1.at) }  // 音节少的优先，其次靠后的字母
        guard !swaps.isEmpty else { return nil }
        defer { retype(typed) }
        retype(typed)
        let originals = whole(typed, skipping: [], limit: Self.scanned)?.map(\.word) ?? []
        guard originals.count < Self.scanned else { return nil }
        var lists: [[Correction]] = []
        for swap in swaps where lists.count < 2 {
            retype(swap.letters)
            if let found = whole(swap.letters, skipping: originals, limit: 2) { lists.append(found) }
        }
        // 每个拼音的第一个在前，然后才是第二个。
        var items: [Correction] = []
        for depth in 0..<2 {
            for list in lists where depth < list.count && items.count < 2 && !items.contains(where: { $0.word == list[depth].word }) {
                items.append(list[depth])
            }
        }
        // 纠错从不排第一：R21.2 不自动替换。
        return items.isEmpty ? nil : Corrections(items: items, at: max(1, originals.count))
    }

    /// 按纠正后的拼音上屏，学不学跟当前方案走。
    func select(_ correction: Correction) -> String? {
        open()
        guard untouched else { return nil }
        let typed = rawInput
        retype(correction.letters)
        let text = api.select_candidate?(session, correction.index) != 0 ? takeCommit() : nil
        if text == nil { retype(typed) }
        refresh()
        return text
    }

    /// 有拼音、还没选过词（预编辑里没有汉字）。
    private var untouched: Bool {
        !state.preedit.isEmpty && state.preedit.allSatisfy(\.isASCII)
    }

    /// 只 set_input 会保留之前的选择，所以先清掉。
    private func retype(_ letters: String) {
        api.clear_composition?(session)
        _ = api.set_input?(session, letters)
    }

    /// 当前组合开头能转换整串的候选（跳过 skipping，最多 limit 个）；第一个就不是时为 nil。
    private func whole(_ letters: String, skipping: [String], limit: Int) -> [Correction]? {
        var found: [Correction]?
        for (index, word) in candidates(from: 0, limit: Self.scanned).enumerated() {
            guard commitPreview(index) == word else { break }
            if found == nil { found = [] }
            if !skipping.contains(word) { found?.append(Correction(word: word, letters: letters, index: index)) }
            if found?.count == limit { break }
        }
        return found
    }

    /// 高亮第 index 个候选时按回车会上屏的文字：没转换完的拼音会跟在候选后面。
    private func commitPreview(_ index: Int) -> String? {
        _ = api.highlight_candidate?(session, index)  // 已经高亮时返回 false
        var context = RimeContext()
        context.data_size = Int32(MemoryLayout<RimeContext>.size - MemoryLayout<Int32>.size)
        guard api.get_context?(session, &context) != 0 else { return nil }
        defer { _ = api.free_context?(&context) }
        return context.commit_text_preview.map { String(cString: $0) }
    }

    /// 用首选转换剩余拼音；无候选的部分按原文上屏。
    func commitFirst() -> String {
        open()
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

    /// R43.2：组合为空时 librime 收到退格，撤回约 3 秒内刚记住的那次。组合中的退格是删字母，不走这里。
    func revertLearning() {
        guard !isComposing else { return }
        _ = api.process_key?(session, 0xff08, 0)
    }

    /// R43.1：把上屏前的整串拼音打回去，之前的逐词选择不保留。
    func restore(_ letters: String) {
        suspended = ""
        open()
        retype(letters)
        refresh()
    }

    func reset() {
        suspended = ""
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

/// R42：引擎在后台线程创建，回主线程交付，之后只在主线程使用。已经建好就当场回调；
/// 同时到来的请求并入正在进行的一次；失败不缓存。load 只在主线程调用。
final class PinyinLoader {
    typealias Load = (_ learns: Bool, _ fuzzy: Set<FuzzyPinyin>, _ completion: @escaping (PinyinEngine?) -> Void) -> Void

    static let shared = PinyinLoader { PinyinEngine.bundled(learns: $0, fuzzy: $1) }

    private let make: (Bool, Set<FuzzyPinyin>) -> PinyinEngine?
    private var engine: PinyinEngine?
    private var waiting: [(PinyinEngine?) -> Void] = []

    init(make: @escaping (Bool, Set<FuzzyPinyin>) -> PinyinEngine?) { self.make = make }

    /// 交付的引擎可能是按别人的配置建的：用之前先 configure。
    func load(learns: Bool, fuzzy: Set<FuzzyPinyin>, completion: @escaping (PinyinEngine?) -> Void) {
        if let engine { return completion(engine) }
        waiting.append(completion)
        guard waiting.count == 1 else { return }
        DispatchQueue.global(qos: .userInitiated).async { [make] in
            let made = make(learns, fuzzy)
            DispatchQueue.main.async {
                self.engine = made
                let callbacks = self.waiting
                self.waiting = []
                callbacks.forEach { $0(made) }
            }
        }
    }
}

/// R44 查后续词的规则。
enum NextWords {
    /// 光标前连续汉字的末 1 到 3 个字（按整字算）；最后一个不是汉字就没有。
    static func contexts(_ before: String) -> [String] {
        var tail = "", found: [String] = []
        for scalar in before.unicodeScalars.reversed().prefix(3) {
            guard scalar.properties.isIdeographic else { break }
            tail = String(scalar) + tail
            found.append(tail)
        }
        return found
    }

    /// 空行切出来是没有词，不是一个空词。
    static func split(_ row: String) -> [String] { row.split(separator: " ").map(String.init) }
}

/// 中文标点：键 id 已是上屏字符，只处理数字后 R41 半角与省略号/破折号双写。
enum ChinesePunctuation {
    static func convert(_ text: String, after context: String?) -> String {
        // 3.14、10:30、1,000 中的符号先上半角（R41）。
        if ["，", "。", "："].contains(text), let last = context?.last, last.isASCII, last.isNumber {
            switch text {
            case "，": return ","
            case "。": return "."
            default: return ":"
            }
        }
        switch text {
        case "…": return "……"
        case "—": return "——"
        default: return text
        }
    }

    /// R41：紧邻 ASCII 数字后写进的半角标点（逗号、句号、冒号）还可能改全角；行首纯数字编号点号除外。
    static func isRevisable(_ mark: String, after context: String) -> Bool {
        guard [",", ".", ":"].contains(mark), let previous = context.last, previous.isASCII, previous.isNumber else { return false }
        // R41.3 行首只有数字的 "." 是编号。
        let line = context.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).last ?? ""
        return mark != "." || !line.allSatisfy { $0.isASCII && $0.isNumber }
    }
}
