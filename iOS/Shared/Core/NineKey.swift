/// R69 九宫格的键。键 id 不是单个字符，长按打出的数字才不会和点按混淆。
enum NineKey {
    static let groups: [Character: String] = [
        "2": "abc", "3": "def", "4": "ghi", "5": "jkl",
        "6": "mno", "7": "pqrs", "8": "tuv", "9": "wxyz",
    ]

    /// '1'…'9' 的键 id；'1' 是符号 / 分词键。
    static func id(_ digit: Character) -> String { "nine\(digit)" }

    static func digit(_ id: String) -> Character? {
        guard id.count == 5, id.hasPrefix("nine"), let digit = id.last, ("1"..."9").contains(digit) else { return nil }
        return digit
    }
}
