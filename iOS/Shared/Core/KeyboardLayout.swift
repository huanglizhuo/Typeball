import Foundation

/// 键盘页面：字母 / 数字(123) / 符号(#+=)。
public enum KeyboardPage: String, CaseIterable, Equatable, Sendable {
    case letters
    case numbers
    case symbols
}

/// 与 MechanicalUI / KeyboardAudio 共同约定的功能键 ID。
/// 除这些 ID 外，单字符 ID 表示实际输出的小写字母或符号。
public enum FunctionKeyID {
    public static let shift = "shift"
    public static let delete = "delete"
    public static let space = "space"
    public static let `return` = "return"
    public static let numbers = "numbers"
    public static let letters = "letters"
    public static let symbols = "symbols"
    public static let nextKeyboard = "nextKeyboard"
    public static let settings = "settings"
    /// Takes the globe socket when the system does not need its switch key.
    public static let language = "language"

    public static let allIDs: Set<String> = [
        shift, delete, space, `return`, numbers, letters, symbols, nextKeyboard, settings, language,
    ]
}

/// 一行按键：id 为输出/功能标识，label 为键帽铭文。
public typealias KeyRow = [(id: String, label: String)]

/// 逐键布局表（键位表）。字母页键面铭文恒为大写衬线风格（按参考视频），
/// 输出大小写由 KeyboardInputEngine 依据 shift/自动大写决定。
public enum KeyboardLayout {
    static let printableIDs = Set(KeyboardPage.allCases.flatMap { rows(page: $0).flatMap { $0.map(\.id) } }.filter { $0.count == 1 })


    private static func letterKey(_ c: Character) -> (id: String, label: String) {
        (id: String(c), label: String(c).uppercased())
    }

    private static func letterKey(_ s: String) -> (id: String, label: String) {
        (id: s, label: s.uppercased())
    }

    private static func plainKey(_ c: Character) -> (id: String, label: String) {
        (id: String(c), label: String(c))
    }

    private static func plainKey(_ s: String) -> (id: String, label: String) {
        (id: s, label: s)
    }

    /// R28：字母页长按给出的字符 = 123 页同一槽位的字符，从两页定义推出，不另写表。
    public static let holdSymbols: [String: String] = Dictionary(uniqueKeysWithValues:
        zip(rows(page: .letters).prefix(3).joined(), rows(page: .numbers).prefix(3).joined())
            .filter { $0.0.id.count == 1 }.map { ($0.0.id, $0.1.id) })

    /// 生成指定页面的键阵行。shiftLocked 时 shift 键铭文换为 ⇪ 以提示锁定。
    public static func rows(page: KeyboardPage, shiftLocked: Bool = false) -> [KeyRow] {
        switch page {
        case .letters:
            return [
                "qwertyuiop".map { letterKey($0) },
                "asdfghjkl".map { letterKey($0) },
                [
                    (id: FunctionKeyID.shift, label: shiftLocked ? "⇪" : "⇧"),
                ] + "zxcvbnm".map { letterKey($0) } + [
                    (id: FunctionKeyID.delete, label: "⌫"),
                ],
                [
                    (id: FunctionKeyID.numbers, label: "123"),
                    (id: FunctionKeyID.nextKeyboard, label: "切换键盘"),
                    (id: FunctionKeyID.space, label: "space"),
                    (id: FunctionKeyID.`return`, label: "⏎"),
                    // 视觉上分在空格两侧；排在最后，原有槽号不变（R26）。
                    plainKey(","), plainKey("."),
                ],
            ]
        case .numbers:
            // 按参考帧：第一排 1–0（10 键）；第二排 9 个符号（含 @ 与双引号）；
            // 第三排 #+= 后依次 . , & ? ! 直撇号 ' 弯撇号 '，尾接退格；
            // 底行 ABC / 笑脸 / 空格 / 回车。行内键数随屏幕宽度由键阵视图自适应。
            return [
                "1234567890".map { plainKey($0) },
                ["-", "/", ":", ";", "(", ")", "$", "@", "\""].map { plainKey($0) },
                [
                    (id: FunctionKeyID.symbols, label: "#+="),
                ] + [".", ",", "&", "?", "!", "'", "’"].map { plainKey($0) } + [
                    (id: FunctionKeyID.delete, label: "⌫"),
                ],
                [
                    (id: FunctionKeyID.letters, label: "ABC"),
                    (id: FunctionKeyID.nextKeyboard, label: "切换键盘"),
                    (id: FunctionKeyID.space, label: "space"),
                    (id: FunctionKeyID.`return`, label: "⏎"),
                    // 视觉上分在空格两侧；排在最后，原有槽号不变（R26）。
                    plainKey(","), plainKey("."),
                ],
            ]
        case .symbols:
            return [
                ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="].map { plainKey($0) },
                ["_", "\\", "|", "~", "<", ">", "€", "£", "¥"].map { plainKey($0) },
                [
                    (id: FunctionKeyID.numbers, label: "123"),
                ] + ["·", ".", ",", "?", "!", "'", "’"].map { plainKey($0) } + [
                    (id: FunctionKeyID.delete, label: "⌫"),
                ],
                [
                    (id: FunctionKeyID.letters, label: "ABC"),
                    (id: FunctionKeyID.nextKeyboard, label: "切换键盘"),
                    (id: FunctionKeyID.space, label: "space"),
                    (id: FunctionKeyID.`return`, label: "⏎"),
                    // 视觉上分在空格两侧；排在最后，原有槽号不变（R26）。
                    plainKey(","), plainKey("."),
                ],
            ]
        }
    }
}
