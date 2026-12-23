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
}

/// 一行按键：id 为输出/功能标识，label 为键帽铭文。
public typealias KeyRow = [(id: String, label: String)]

/// 逐键布局表（键位表）。字母页键面铭文恒为大写衬线风格（按参考视频），
/// 输出大小写由 KeyboardInputEngine 依据 shift/自动大写决定。
public enum KeyboardLayout {
    static let printableIDs = Set(KeyboardPage.allCases.flatMap { rows(page: $0).flatMap { $0.map(\.id) } }.filter { $0.count == 1 })

    private static func letterKeys(_ letters: String) -> KeyRow {
        letters.map { (id: String($0), label: String($0).uppercased()) }
    }

    private static func plainKeys(_ symbols: String) -> KeyRow {
        symbols.map { (id: String($0), label: String($0)) }
    }

    private static func bottomRow(_ pageKey: String, _ label: String) -> KeyRow {
        [
            (id: pageKey, label: label),
            (id: FunctionKeyID.nextKeyboard, label: "切换键盘"),
            (id: FunctionKeyID.space, label: "space"),
            (id: FunctionKeyID.`return`, label: "⏎"),
        ] + plainKeys(",.") // 视觉上分在空格两侧；排在最后，原有槽号不变（R26）。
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
                letterKeys("qwertyuiop"),
                letterKeys("asdfghjkl"),
                [
                    (id: FunctionKeyID.shift, label: shiftLocked ? "⇪" : "⇧"),
                ] + letterKeys("zxcvbnm") + [
                    (id: FunctionKeyID.delete, label: "⌫"),
                ],
                bottomRow(FunctionKeyID.numbers, "123"),
            ]
        case .numbers:
            // 按参考帧：第一排 1–0（10 键）；第二排 9 个符号（含 @ 与双引号）；
            // 第三排 #+= 后依次 . , & ? ! 直撇号 ' 弯撇号 '，尾接退格；
            // 底行 ABC / 笑脸 / 空格 / 回车。行内键数随屏幕宽度由键阵视图自适应。
            return [
                plainKeys("1234567890"),
                plainKeys("-/:;()$@\""),
                [
                    (id: FunctionKeyID.symbols, label: "#+="),
                ] + plainKeys(".,&?!'’") + [
                    (id: FunctionKeyID.delete, label: "⌫"),
                ],
                bottomRow(FunctionKeyID.letters, "ABC"),
            ]
        case .symbols:
            return [
                plainKeys("[]{}#%^*+="),
                plainKeys("_\\|~<>€£¥"),
                [
                    (id: FunctionKeyID.numbers, label: "123"),
                ] + plainKeys("·.,?!'’") + [
                    (id: FunctionKeyID.delete, label: "⌫"),
                ],
                bottomRow(FunctionKeyID.letters, "ABC"),
            ]
        }
    }
}
