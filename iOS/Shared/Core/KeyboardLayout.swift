import Foundation

/// 键盘页面：字母 / 数字(123) / 符号。
public enum KeyboardPage: String, CaseIterable, Equatable, Sendable {
    case letters
    case numbers
    case symbols
}

/// 与 MechanicalUI / KeyboardAudio 共同约定的功能键 ID。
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

/// 一行按键：单字符键的 id 就是它输出的字符，字母 id 恒小写。
public typealias KeyRow = [(id: String, label: String)]

/// 逐键布局表（Gboard 18.8.4 键位）。字母键面在 shift 非 off 时大写，off 时小写；
/// 底行与槽号顺序保持一致，数字/符号页第二排第 10 键追加在底行末尾（槽 34）。
public enum KeyboardLayout {
    private static let lettersInAlphabet = Set("abcdefghijklmnopqrstuvwxyz".map(String.init))

    static let printableIDs: Set<String> = {
        var ids = Set(InputLanguage.allCases.flatMap { language in
            KeyboardPage.allCases.flatMap { page in
                rows(page: page, shift: .off, language: language, composing: true).flatMap { $0.map(\.id) }.filter { $0.count == 1 }
            } + holdSymbols(language: language).values
        })
        ids.insert("'")
        return ids
    }()

    private static func letterKeys(_ letters: String, shift: ShiftState) -> KeyRow {
        letters.map { (id: String($0), label: shift == .off ? String($0) : String($0).uppercased()) }
    }

    private static func plainKeys(_ symbols: String) -> KeyRow {
        symbols.map { (id: String($0), label: String($0)) }
    }

    private static func bottomRow(pageKey: String, pageLabel: String,
                                  comma: String, period: String, extra: String? = nil) -> KeyRow {
        // 槽号顺序：28 换页、29 地球、30 空格、31 回车、32 逗号位、33 句号位、34 第二排第十键。
        // 视觉顺序与宽度在 Keybed 的 slotRanges 里排，插座位置不变。
        var row: KeyRow = [
            (id: pageKey, label: pageLabel),
            (id: FunctionKeyID.nextKeyboard, label: "切换键盘"),
            (id: FunctionKeyID.space, label: "space"),
            (id: FunctionKeyID.`return`, label: "⏎"),
            (id: comma, label: comma),
            (id: period, label: period),
        ]
        if let extra { row.append((id: extra, label: extra)) }
        return row
    }

    /// R28：长按字符表，按 id 查。字母给数字页同一槽位的字符（分语言），中文另有省略号等入口。
    public static func holdSymbols(language: InputLanguage) -> [String: String] {
        let letters = rows(page: .letters, shift: .off, language: language, composing: false)
            .prefix(3).flatMap { $0.map(\.id) }.filter { lettersInAlphabet.contains($0) }
        let numbers = rows(page: .numbers, shift: .off, language: language, composing: false)
            .prefix(3).flatMap { $0.map(\.id) }.filter { $0.count == 1 }
        var result = Dictionary(uniqueKeysWithValues: zip(letters, numbers))
        if language == .chinese {
            result["。"] = "…"
            result["_"] = "—"
            result["<"] = "《"
            result[">"] = "》"
            result["［"] = "【"
            result["］"] = "】"
        }
        return result
    }

    public static func rows(page: KeyboardPage, shift: ShiftState = .off,
                            language: InputLanguage = .english, composing: Bool = false) -> [KeyRow] {
        let returnLabel = language == .chinese ? "返回" : "ABC"
        switch page {
        case .letters:
            let separator = language == .chinese && composing
            return [
                letterKeys("qwertyuiop", shift: shift),
                letterKeys("asdfghjkl", shift: shift),
                [(id: separator ? "'" : FunctionKeyID.shift,
                  label: separator ? "分词" : (shift == .locked ? "⇪" : "⇧"))]
                    + letterKeys("zxcvbnm", shift: shift) + [(id: FunctionKeyID.delete, label: "⌫")],
                language == .chinese
                    ? bottomRow(pageKey: FunctionKeyID.numbers, pageLabel: "?123", comma: "，", period: "。")
                    : bottomRow(pageKey: FunctionKeyID.numbers, pageLabel: "?123", comma: ",", period: "."),
            ]
        case .numbers:
            let chinese = language == .chinese
            return [
                plainKeys("1234567890"),
                plainKeys(chinese ? "@#$_&-+（）" : "@#$_&-+()"),
                [(id: FunctionKeyID.symbols, label: "=\\<")]
                    + plainKeys(chinese ? "、“”：；！？" : "*\"':;!?")
                    + [(id: FunctionKeyID.delete, label: "⌫")],
                bottomRow(pageKey: FunctionKeyID.letters, pageLabel: returnLabel,
                          comma: ",", period: ".", extra: "/"),
            ]
        case .symbols:
            let chinese = language == .chinese
            return [
                plainKeys(chinese ? "~`|•√π÷×*§" : "~`|•√π÷×§∆"),
                plainKeys(chinese ? "£¢€¥^°=「」" : "£¢€¥^°={}"),
                [(id: FunctionKeyID.numbers, label: "?123")]
                    + plainKeys(chinese ? "%‘’™✓［］" : "%©®™✓[]")
                    + [(id: FunctionKeyID.delete, label: "⌫")],
                bottomRow(pageKey: FunctionKeyID.letters, pageLabel: returnLabel,
                          comma: "<", period: ">", extra: "\\"),
            ]
        }
    }
}
