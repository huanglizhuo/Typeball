import Foundation

/// 音效等键盘偏好。
///
/// 两种模式：
/// - **本地模式（默认可用）**：App 与扩展各自使用 `UserDefaults.standard`，
///   无需任何 entitlement 即可持久化；两侧默认值一致（音效默认开）。
/// - **共享模式（可选）**：进程具备 App Group 权限
///   （`containerURL(forSecurityApplicationGroupIdentifier:)` 可用）时，
///   主 App 写入的偏好可被键盘扩展读到；未配置 entitlement 时自动回退本地模式，
///   不会因为拿不到共享容器而丢设置或误报可共享。
public struct KeyboardSettings {

    public static let appGroupID = "group.com.clothtype.shared"
    public static let soundEnabledKey = "clothtype.soundEnabled"

    /// 实际使用的 suite；nil 表示本地模式（standard）。
    public let suiteName: String?
    private let defaults: UserDefaults

    var automaticWordSpace: Bool {
        get { defaults.object(forKey: "clothtype.automaticWordSpace") == nil || defaults.bool(forKey: "clothtype.automaticWordSpace") }
        nonmutating set { defaults.set(newValue, forKey: "clothtype.automaticWordSpace") }
    }

    var animatesCompletions: Bool {
        get { defaults.object(forKey: "clothtype.animateCompletions") == nil || defaults.bool(forKey: "clothtype.animateCompletions") }
        nonmutating set { defaults.set(newValue, forKey: "clothtype.animateCompletions") }
    }

    var theme: KeyboardTheme {
        get { KeyboardTheme(rawValue: defaults.string(forKey: "clothtype.theme") ?? "") ?? .system }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "clothtype.theme") }
    }
    var skin: TypewriterSkin { .selectric }

    /// 音效开关。默认开启；实际是否发声还要求扩展有完全访问权限。
    public private(set) var soundEnabled: Bool

    /// 默认构造：可用则共享，否则本地。
    public init() {
        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupID),
           let shared = UserDefaults(suiteName: Self.appGroupID) {
            _ = groupURL  // containerURL 非 nil：进程具备该 App Group 的访问权
            self.suiteName = Self.appGroupID
            self.defaults = shared
        } else {
            self.suiteName = nil
            self.defaults = .standard
        }
        soundEnabled = defaults.object(forKey: Self.soundEnabledKey) as? Bool ?? true
    }

    /// 指定 suite；传 nil 强制本地模式（测试用）。suite 创建失败时回退本地。
    public init(suiteName: String?) {
        let shared = suiteName.flatMap { UserDefaults(suiteName: $0) }
        if let shared {
            self.suiteName = suiteName
            self.defaults = shared
        } else {
            self.suiteName = nil
            self.defaults = .standard
        }
        soundEnabled = defaults.object(forKey: Self.soundEnabledKey) as? Bool ?? true
    }

    /// 是否为跨进程共享模式（App Group）。
    public var isShared: Bool { suiteName != nil }

    /// 写入并持久化。本地模式必然成功；共享模式写入共享容器。
    @discardableResult
    public mutating func setSoundEnabled(_ enabled: Bool) -> Bool {
        soundEnabled = enabled
        defaults.set(enabled, forKey: Self.soundEnabledKey)
        return true
    }

    /// 重新读取（键盘唤起时刷新另一侧的改动；本地模式下为幂等刷新）。
    public mutating func reload() {
        soundEnabled = defaults.object(forKey: Self.soundEnabledKey) as? Bool ?? soundEnabled
    }
}
