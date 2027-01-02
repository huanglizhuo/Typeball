import Foundation
import UIKit

/// 键盘输入语言。
public enum InputLanguage: String, CaseIterable {
    case english = "en", chinese = "zh-Hans"

    /// 没选过语言时的默认值，只看系统首选语言：简体中文 → 中文，其他 → 英文（词库只有简体）。
    static func preferred(for tags: [String]) -> InputLanguage {
        let parts = (tags.first ?? "").lowercased().split { $0 == "-" || $0 == "_" }
        guard parts.first == "zh" else { return .english }
        if parts.contains("hans") { return .chinese }
        return parts.contains { ["hant", "tw", "hk", "mo"].contains($0) } ? .english : .chinese
    }
}

/// 音效等键盘偏好。
///
/// 每次写入把值和修改时间同时存到本进程的 `UserDefaults.standard` 与 App Group
/// 共享 suite（可用时）；读取取两份中修改时间较新的一份（无时间视为最旧，平局取本地）。
/// 没有「完全访问」的键盘扩展只能读共享容器、不能写，因此它自己的改动仍保存在本地，
/// 而任一侧较新的改动在可共享时生效。
public struct KeyboardSettings {

    public static let appGroupID = "group.com.clothpath.typeball"
    // 存储键保留改名前的 `clothtype.` 前缀，与 Android 一致；Android 改了键会丢掉用户的设置。
    public static let soundEnabledKey = "clothtype.soundEnabled"
    public static let hapticsEnabledKey = "clothtype.hapticsEnabled"
    public static let keyPreviewEnabledKey = "clothtype.keyPreviewEnabled"
    public static let loupeEnabledKey = "clothtype.loupeEnabled"
    public static let holdForSymbolsKey = "clothtype.holdForSymbols"
    static let hadFullAccessKey = "clothtype.keyboardHadFullAccess"
    static let lastKeyboardUsedAtKey = "clothtype.keyboardLastUsedAt"

    /// 实际使用的 suite；nil 表示本地模式（standard）。
    public let suiteName: String?
    private let local: UserDefaults
    private let shared: UserDefaults?

    var automaticWordSpace: Bool {
        get { flag("clothtype.automaticWordSpace") ?? true }
        nonmutating set { write(newValue, "clothtype.automaticWordSpace") }
    }

    /// R30 空格时自动纠错，默认开启。
    var autoCorrect: Bool {
        get { flag("clothtype.autoCorrect") ?? true }
        nonmutating set { write(newValue, "clothtype.autoCorrect") }
    }

    /// R32.2 剪贴板历史，默认关闭。关掉时记下时间：键盘据此删掉在那之前的未置顶内容。
    var clipboardHistory: Bool {
        get { flag("clothtype.clipboardHistory") ?? false }
        nonmutating set {
            write(newValue, "clothtype.clipboardHistory")
            if !newValue { write(Date().timeIntervalSince1970, "clothtype.clipboardHistoryOffAt") }
        }
    }
    var clipboardHistoryOffAt: TimeInterval? { read("clothtype.clipboardHistoryOffAt") as? TimeInterval }

    var animatesCompletions: Bool {
        get { flag("clothtype.animateCompletions") ?? false }
        nonmutating set { write(newValue, "clothtype.animateCompletions") }
    }

    var learnsWords: Bool {
        get { flag("clothtype.learnsWords") ?? true }
        nonmutating set { write(newValue, "clothtype.learnsWords") }
    }

    /// 按键震动开关，默认开启；与 `soundEnabled` 一样经共享存储同步。
    public var hapticsEnabled: Bool {
        get { flag(Self.hapticsEnabledKey) ?? true }
        nonmutating set { write(newValue, Self.hapticsEnabledKey) }
    }

    /// 按键预览开关（R20），默认开启；同步方式与震动相同。
    public var holdForSymbols: Bool {
        get { flag(Self.holdForSymbolsKey) ?? true }
        nonmutating set { write(newValue, Self.holdForSymbolsKey) }
    }

    public var keyPreviewEnabled: Bool {
        get { flag(Self.keyPreviewEnabledKey) ?? true }
        nonmutating set { write(newValue, Self.keyPreviewEnabledKey) }
    }

    /// 滑动玻璃窗与放大镜开关（R48.6），默认开启；同时控制玻璃窗和透镜。
    public var loupeEnabled: Bool {
        get { flag(Self.loupeEnabledKey) ?? true }
        nonmutating set { write(newValue, Self.loupeEnabledKey) }
    }

    /// 只显示数字角标，依赖 `holdForSymbols`，默认关闭。
    public var numberHintsOnly: Bool {
        get { flag("clothtype.numberHintsOnly") ?? false }
        nonmutating set { write(newValue, "clothtype.numberHintsOnly") }
    }

    /// 试打页首次输入后提示一次“左右拖动字球，也能移动光标”。
    public var ballHintSeen: Bool {
        get { flag("clothtype.ballHintSeen") ?? false }
        nonmutating set { write(newValue, "clothtype.ballHintSeen") }
    }

    /// 连续退格删除正文时提示一次“在 ⌫ 上左滑可按词删除”。
    var wordDeleteHintSeen: Bool {
        get { flag("clothtype.wordDeleteHintSeen") ?? false }
        nonmutating set { write(newValue, "clothtype.wordDeleteHintSeen") }
    }

    /// 没存过时只开启默认三组（z/zh、前后鼻音、n/l）；存了空串是用户全关了，不能当成没设置。
    var fuzzyPinyin: Set<FuzzyPinyin> {
        get {
            guard let stored = read("clothtype.fuzzyPinyin") as? String else { return FuzzyPinyin.defaultSet }
            return Set(stored.compactMap { FuzzyPinyin(rawValue: String($0)) })
        }
        nonmutating set {
            write(FuzzyPinyin.allCases.filter(newValue.contains).map(\.rawValue).joined(), "clothtype.fuzzyPinyin")
        }
    }

    /// 拼音方案（全拼或四种双拼），默认全拼。
    var pinyinScheme: PinyinScheme {
        get { PinyinScheme(rawValue: read("clothtype.pinyinScheme") as? String ?? "") ?? .full }
        nonmutating set { write(newValue.rawValue, "clothtype.pinyinScheme") }
    }

    /// 是否展示 Emoji 候选，默认开启。
    var emojiSuggestions: Bool {
        get { flag("clothtype.emojiSuggestions") ?? true }
        nonmutating set { write(newValue, "clothtype.emojiSuggestions") }
    }

    /// R69 中文键盘用九宫格，默认全键盘。
    var nineKey: Bool {
        get { flag("clothtype.nineKey") ?? false }
        nonmutating set { write(newValue, "clothtype.nineKey") }
    }

    /// 最近一次清除已学词语的时间；没清除过为 nil。
    var learnedWordsClearedAt: TimeInterval? { read("clothtype.learnedWordsClearedAt") as? TimeInterval }
    /// 本进程的词典清到了哪一次。只存本地，不共享。
    private static let clearedMarkKey = "clothtype.learnedWordsClearedMark"
    private static let keptClearedMarkKey = "clothtype.keptWordsClearedMark"

    private static let oldKeptKey = "clothtype.keptWords"
    /// 同一进程的多个实例共用一份内存副本：每次刷新候选都要读。只在主线程使用。
    private static var keptCache: [URL: [String]] = [:]
    /// R40.3 撤销过的词放在不备份的文件里。
    private let keptFile: URL

    static func keptFile(_ suiteName: String?) -> URL {
        URL.applicationSupportDirectory.appendingPathComponent("kept-words\(suiteName.map { "-" + $0 } ?? "").json")
    }

    /// R37 撤销过纠正的词（小写，最近的在后）。和词典一样各进程一份，不进 App Group。
    var keptWords: [String] {
        if let words = Self.keptCache[keptFile] { return words }
        let words: [String]
        do { words = try JSONDecoder().decode([String].self, from: Data(contentsOf: keptFile)) }
        catch CocoaError.fileReadNoSuchFile { words = [] }
        catch { return [] }  // 读不到（首次解锁前的文件保护）：不缓存。
        Self.keptCache[keptFile] = words
        return words
    }

    @discardableResult
    private func storeKeptWords(_ words: [String]) -> Bool {
        do {
            if words.isEmpty {
                do { try FileManager.default.removeItem(at: keptFile) }
                catch CocoaError.fileNoSuchFile {}
            } else {
                try FileManager.default.createDirectory(at: keptFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(words).write(to: keptFile, options: .atomic)
                keptFile.excludeFromBackup()  // 原子写换了新文件，每次重标。
            }
        } catch { return false }
        Self.keptCache[keptFile] = words
        return true
    }

    /// R40.3 升级前就有的已学词目录和草稿：引擎、试打页没再打开过也要标上。
    static func excludeTypedContent(in directory: URL) {
        for name in ["Rime", "trial-draft.sqlite", "trial-draft.sqlite-wal", "trial-draft.sqlite-shm"] {
            directory.appendingPathComponent(name).excludeFromBackup()
        }
    }
    private static let excludeExisting: Void = excludeTypedContent(in: .applicationSupportDirectory)

    func keepWord(_ word: String) {
        let word = word.lowercased()
        storeKeptWords(Array((keptWords.filter { $0 != word } + [word]).suffix(500)))
    }

    func forgetKeptWords() {
        local.removeObject(forKey: Self.oldKeptKey)
        storeKeptWords([])
    }

    /// R39 换输入法提示已出现的次数；长按过就记满 3。
    var switchHintCount: Int {
        get { local.integer(forKey: "clothtype.switchHintCount") }
        set { local.set(newValue, forKey: "clothtype.switchHintCount") }
    }

    /// 未开启完全访问时的击键声温和提示次数（最多 2 次，仅存本地）。
    var fullAccessHintCount: Int {
        get { local.integer(forKey: "clothtype.fullAccessHintCount") }
        set { local.set(newValue, forKey: "clothtype.fullAccessHintCount") }
    }

    /// 本进程刚清除了自己的词典。`writable` 表示能否写共享存储；能写才记下时间通知另一侧。
    func recordLearnedWordsClear(writable: Bool) {
        if writable { write(Date().timeIntervalSince1970, "clothtype.learnedWordsClearedAt") }
        guard let at = learnedWordsClearedAt else { return }
        local.set(at, forKey: Self.clearedMarkKey)
        local.set(at, forKey: Self.keptClearedMarkKey)
    }

    /// App 里清除过而本进程还没清时执行 `clear`；成功才记下，否则下次再试。
    func applyPendingClear(_ clear: () -> Bool) {
        guard let at = learnedWordsClearedAt else { return }
        // 撤销过的词不靠拼音引擎，单独记账：引擎清除失败重试时不再删一遍。
        if at != local.double(forKey: Self.keptClearedMarkKey) {
            forgetKeptWords()
            local.set(at, forKey: Self.keptClearedMarkKey)
        }
        guard at != local.double(forKey: Self.clearedMarkKey), clear() else { return }
        local.set(at, forKey: Self.clearedMarkKey)
    }

    var theme: KeyboardTheme {
        get { KeyboardTheme(rawValue: read("clothtype.theme") as? String ?? "") ?? .system }
        nonmutating set { write(newValue.rawValue, "clothtype.theme") }
    }

    private static let lastKnownSystemStyleKey = "clothtype.lastKnownSystemStyle"

    /// 最近一次确认的系统外观（light / dark）及写入时间，供键盘扩展在 Spotlight 等强制深色宿主下判断系统外观。
    var lastKnownSystemStyleRecord: (style: UIUserInterfaceStyle, changedAt: TimeInterval)? {
        let localRaw = local.object(forKey: Self.lastKnownSystemStyleKey) as? Int
        let localTime = local.double(forKey: Self.lastKnownSystemStyleKey + ".changedAt")
        let sharedRaw = shared?.object(forKey: Self.lastKnownSystemStyleKey) as? Int
        let sharedTime = shared?.double(forKey: Self.lastKnownSystemStyleKey + ".changedAt") ?? 0
        let chosen: (raw: Int?, time: TimeInterval)
        if sharedRaw != nil, localRaw == nil || sharedTime > localTime {
            chosen = (sharedRaw, sharedTime)
        } else {
            chosen = (localRaw, localTime)
        }
        guard let raw = chosen.raw, let style = UIUserInterfaceStyle(rawValue: raw),
              style == .light || style == .dark else { return nil }
        return (style, chosen.time)
    }

    var lastKnownSystemStyle: UIUserInterfaceStyle {
        get { lastKnownSystemStyleRecord?.style ?? .unspecified }
        nonmutating set {
            guard newValue == .light || newValue == .dark else { return }
            write(newValue.rawValue, Self.lastKnownSystemStyleKey)
        }
    }
    var language: InputLanguage {
        get {
            InputLanguage(rawValue: read("clothtype.language") as? String ?? "")
                ?? .preferred(for: Locale.preferredLanguages)
        }
        nonmutating set { write(newValue.rawValue, "clothtype.language") }
    }

    /// 音效开关。默认开启；实际是否发声还要求扩展有完全访问权限。
    public private(set) var soundEnabled: Bool

    /// 默认构造：本地 standard，外加可访问时的 App Group。
    public init() {
        let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupID) == nil
            ? nil : UserDefaults(suiteName: Self.appGroupID)
        _ = Self.excludeExisting
        self.init(local: .standard, shared: group)
    }

    /// 指定单一 suite，不碰 standard；传 nil 强制本地模式（测试用）。suite 创建失败时回退本地。
    public init(suiteName: String?) {
        let suite = suiteName.flatMap { UserDefaults(suiteName: $0) }
        self.init(local: suite ?? .standard, shared: suite, suiteName: suiteName,
                  keptFile: Self.keptFile(suiteName))
    }

    /// 分别注入两份存储。
    init(local: UserDefaults, shared: UserDefaults?, suiteName: String? = KeyboardSettings.appGroupID,
         keptFile: URL = KeyboardSettings.keptFile(nil)) {
        self.keptFile = keptFile
        self.local = local
        self.shared = shared
        self.suiteName = shared == nil ? nil : suiteName
        soundEnabled = true
        reload()
        // 旧版存在 UserDefaults 里：写进文件后才删。
        if let old = local.stringArray(forKey: Self.oldKeptKey), storeKeptWords(old) {
            local.removeObject(forKey: Self.oldKeptKey)
        }
    }

    /// 扩展是否带「完全访问」出现过。没有完全访问写不进 App Group，所以 App 只能知道"开过"。
    public var keyboardHadFullAccess: Bool { shared?.bool(forKey: Self.hadFullAccessKey) ?? false }

    /// 扩展最近一次被使用的时间戳（仅在可写共享容器时更新）。
    public var lastKeyboardUsedAt: TimeInterval? {
        shared?.object(forKey: Self.lastKeyboardUsedAtKey) as? TimeInterval
    }

    /// 只在值变化时写。
    public func recordFullAccess() {
        if !keyboardHadFullAccess { shared?.set(true, forKey: Self.hadFullAccessKey) }
    }

    /// 节流记录扩展使用时间（仅共享容器可写时生效）。
    public func recordKeyboardUsed(now: TimeInterval = Date().timeIntervalSince1970, minInterval: TimeInterval = 5) {
        guard let shared else { return }
        if let previous = shared.object(forKey: Self.lastKeyboardUsedAtKey) as? TimeInterval,
           now - previous < minInterval {
            return
        }
        shared.set(now, forKey: Self.lastKeyboardUsedAtKey)
    }

    /// 首页是否提示开启「完全访问」。没有共享存储时提示永远消不掉，所以不显示。
    public var suggestsFullAccess: Bool { isShared && soundEnabled && !keyboardHadFullAccess }

    /// 是否可访问共享存储（App Group）；不代表一定可写。
    public var isShared: Bool { suiteName != nil }

    /// 写入并持久化；本地副本总能写入。
    @discardableResult
    public mutating func setSoundEnabled(_ enabled: Bool) -> Bool {
        soundEnabled = enabled
        write(enabled, Self.soundEnabledKey)
        return true
    }

    /// 重新读取（键盘唤起时刷新另一侧的改动）。
    public mutating func reload() {
        soundEnabled = flag(Self.soundEnabledKey) ?? true
    }

    private func read(_ key: String) -> Any? {
        let mine = local.object(forKey: key)
        guard let shared, let theirs = shared.object(forKey: key) else { return mine }
        let newer = shared.double(forKey: key + ".changedAt") > local.double(forKey: key + ".changedAt")
        return mine == nil || newer ? theirs : mine
    }

    /// 启动参数（UI 测试的 "-key NO"）是字符串，需按 `bool(forKey:)` 的规则解析。
    private func flag(_ key: String) -> Bool? {
        let value = read(key)
        return (value as? NSString)?.boolValue ?? value as? Bool
    }

    private func write(_ value: Any, _ key: String) {
        let now = Date().timeIntervalSince1970
        for store in [local, shared].compactMap({ $0 }) {
            store.set(value, forKey: key)
            store.set(now, forKey: key + ".changedAt")
        }
    }
}

extension URL {
    /// R40 标为不进系统备份；目录连同里面的文件。不存在时什么也不做。
    func excludeFromBackup() {
        var url = self, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}
