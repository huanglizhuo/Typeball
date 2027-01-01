import Foundation

/// R69 九宫格：把打的键对回首选的读音，只做文字处理。librime 的预编辑是已转换的字加按原样打的键，
/// 注释是首选的完整拼音（字典的写法，音节间空格）。结果里每个键恰好一个字母，' 原样保留。
enum PinyinReading {
    /// 声母简拼；其余的单个字母也算简拼。同长的读法里排在音节之后，按这个顺序（同 Kotlin）。
    private static let initials = ["zh", "ch", "sh"]

    /// 最长的音节有六个字母。
    private static let longestSyllable = 6

    /// 音节开头的字母：i、u、v 开头没有音节，锁了就没有候选。
    private static let starting = Set(EnglishMix.syllables.compactMap(\.first))

    /// 预编辑拆成已转换的头（到最后一个非 ASCII 字符）和去掉空格的尾巴。
    static func split(_ preedit: String) -> (head: String, tail: String) {
        let all = Array(preedit)
        let end = all.lastIndex { $0.asciiValue == nil }.map { $0 + 1 } ?? 0
        return (String(all[..<end]), String(all[end...].filter { $0 != " " }))
    }

    /// typed 是打的键：对得上注释的部分照注释，其余贪心。
    static func reading(_ typed: String, comment: String) -> String {
        align(Array(typed), syllables: comment.split(separator: " ").map(String.init)) ?? greedy(typed)
    }

    /// 最长的对得上的音节，否则该键自己的字母（数字取组内第一个）。
    static func greedy(_ typed: String) -> String {
        let keys = Array(typed)
        var pieces: [String] = []
        var at = 0
        while at < keys.count {
            if keys[at] == "'" {
                pieces.append("'")
                at += 1
                continue
            }
            let piece = longest(keys[at...]) ?? letter(keys[at])
            pieces.append(piece)
            at += piece.count
        }
        return join(pieces)
    }

    /// 这串数字能锁定的读法：数字前缀对得上的音节（长的在前），再是该键一组里能开头的字母；shown 排第一。
    static func readings(_ run: String, shown: String?) -> [String] {
        let keys = Array(run)
        let group = (keys.first.flatMap { NineKey.groups[$0] } ?? "").filter { starting.contains($0) }
        var matched: [String] = []
        for syllable in EnglishMix.syllables.union(initials)
        where syllable.count > 1 && syllable.count <= keys.count && matches(syllable, keys.prefix(syllable.count)) {
            matched.append(syllable)
        }
        // 长的在前；同长先是音节（字母序），再是 zh、ch、sh。
        matched.sort { a, b in
            if a.count != b.count { return a.count > b.count }
            switch (initials.firstIndex(of: a), initials.firstIndex(of: b)) {
            case let (x?, y?): return x < y
            case (nil, _?): return true
            case (_?, nil): return false
            default: return a < b
            }
        }
        let first = shown.flatMap { text -> String? in
            guard let initial = text.first, text.count > 1 || starting.contains(initial) else { return nil }
            return text
        }
        var seen: Set<String> = []
        return ((first.map { [$0] } ?? []) + matched.map(spelling) + group.map(String.init))
            .filter { seen.insert($0).inserted }
    }

    /// 注释的音节逐个对上打的键：整个音节、单字母或 zh ch sh 简拼，或到输入（或 '）末尾的半个音节。
    /// 注释用完以后还有键就贪心；第一个音节就对不上则整体贪心（模糊音的首选是词典写法）。
    private static func align(_ typed: [Character], syllables: [String]) -> String? {
        func go(_ from: Int, _ at: Int) -> String? {  // 打到第 from 个键，对到第 at 个音节
            if from == typed.count { return "" }
            if typed[from] == "'" { return go(from + 1, at).map { "'" + $0 } }
            if at == syllables.count { return greedy(String(typed[from...])) }
            let syllable = Array(syllables[at])
            for k in (1...min(syllable.count, typed.count - from)).reversed() {
                let end = from + k
                let part = String(syllable[..<k])
                let whole = k == syllable.count || k == 1 || initials.contains(part) || end == typed.count || typed[end] == "'"
                guard whole, matches(part, typed[from..<end]) else { continue }
                let rest = (end < typed.count && typed[end] == "'") ? go(end + 1, at + 1).map { "'" + $0 } : go(end, at + 1)
                if let rest { return spelling(part) + (rest.isEmpty || rest.hasPrefix("'") ? "" : " ") + rest }
            }
            return nil
        }
        return go(0, 0)
    }

    /// 以 keys 开头的最长的音节，同长取字母序靠前的（即先列出的）。
    private static func longest(_ keys: ArraySlice<Character>) -> String? {
        for length in stride(from: min(longestSyllable, keys.count), through: 1, by: -1) {
            if let found = EnglishMix.syllables.filter({ $0.count == length && matches($0, keys.prefix(length)) }).min() {
                return found
            }
        }
        return nil
    }

    /// 打的字母就是它自己，打的数字是它那一组。
    private static func matches(_ letters: String, _ keys: ArraySlice<Character>) -> Bool {
        guard letters.count == keys.count else { return false }
        return zip(letters, keys).allSatisfy { letter, key in letter == key || (NineKey.groups[key] ?? "").contains(letter) }
    }

    private static func letter(_ key: Character) -> String {
        NineKey.groups[key].map { String($0.prefix(1)) } ?? String(key)
    }

    /// 注释把 nüe、lüe 写作 nve、lve；候选栏显示 nue、lue，它们也是全键盘的拼法。
    private static func spelling(_ syllable: String) -> String {
        switch syllable {
        case "nve": return "nue"
        case "lve": return "lue"
        default: return syllable
        }
    }

    /// 音节之间空一格，' 紧贴前后。
    private static func join(_ pieces: [String]) -> String {
        var result = ""
        for piece in pieces {
            if piece != "'", !result.isEmpty, !result.hasSuffix("'") { result += " " }
            result += piece
        }
        return result
    }
}
