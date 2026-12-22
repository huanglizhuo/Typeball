import Foundation

/// 键盘输入语言。
enum InputLanguage: String {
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

    public static let appGroupID = "group.com.clothtype.shared"
    public static let soundEnabledKey = "clothtype.soundEnabled"

    /// 实际使用的 suite；nil 表示本地模式（standard）。
    public let suiteName: String?
    private let local: UserDefaults
    private let shared: UserDefaults?

    var automaticWordSpace: Bool {
        get { flag("clothtype.automaticWordSpace") ?? true }
        nonmutating set { write(newValue, "clothtype.automaticWordSpace") }
    }

    var animatesCompletions: Bool {
        get { flag("clothtype.animateCompletions") ?? true }
        nonmutating set { write(newValue, "clothtype.animateCompletions") }
    }

    var theme: KeyboardTheme {
        get { KeyboardTheme(rawValue: read("clothtype.theme") as? String ?? "") ?? .system }
        nonmutating set { write(newValue.rawValue, "clothtype.theme") }
    }
    var language: InputLanguage {
        get {
            InputLanguage(rawValue: read("clothtype.language") as? String ?? "")
                ?? .preferred(for: Locale.preferredLanguages)
        }
        nonmutating set { write(newValue.rawValue, "clothtype.language") }
    }
    var skin: TypewriterSkin { .selectric }

    /// 音效开关。默认开启；实际是否发声还要求扩展有完全访问权限。
    public private(set) var soundEnabled: Bool

    /// 默认构造：本地 standard，外加可访问时的 App Group。
    public init() {
        let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupID) == nil
            ? nil : UserDefaults(suiteName: Self.appGroupID)
        self.init(local: .standard, shared: group)
    }

    /// 指定单一 suite，不碰 standard；传 nil 强制本地模式（测试用）。suite 创建失败时回退本地。
    public init(suiteName: String?) {
        let suite = suiteName.flatMap { UserDefaults(suiteName: $0) }
        self.init(local: suite ?? .standard, shared: suite, suiteName: suiteName)
    }

    /// 分别注入两份存储。
    init(local: UserDefaults, shared: UserDefaults?, suiteName: String? = KeyboardSettings.appGroupID) {
        self.local = local
        self.shared = shared
        self.suiteName = shared == nil ? nil : suiteName
        soundEnabled = true
        reload()
    }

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
