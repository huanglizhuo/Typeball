import Foundation

/// 一个候选词条目。
/// - 补全/纠错：deleteCount = 当前词前缀长度，insertText = 候选词（点选只替换前缀）。
/// - 下一词预测：deleteCount = 0，insertText = 词 + 空格。
public struct CandidateItem: Equatable, Sendable {
    public let word: String
    public let deleteCount: Int
    public let insertText: String

    public init(word: String, deleteCount: Int, insertText: String) {
        self.word = word
        self.deleteCount = deleteCount
        self.insertText = insertText
    }
}

/// Offline English completion, correction and next-word prediction.
public final class CandidateEngine: @unchecked Sendable {
    public static let maxCompletionCount = 2
    public static let maxNextWordCount = 2
    public static let minCorrectionPrefixLength = 3

    private let model: EnglishLanguageModel?
    private let fallback: [String]
    public var words: [String] { model?.vocabulary ?? fallback }
    public var vocabularyCount: Int { model?.vocabularyCount ?? fallback.count }
    private let nextWords: [String: [String]]

    func shrinkMemory() { model?.shrinkMemory() }

    /// 词表资源见 Bundle.keyboardResources（wordlist.txt，每行一词，按频率降序）。
    public init(bundle: Bundle = .keyboardResources) {
        self.model = EnglishLanguageModel(bundle: bundle)
        var loaded: [String] = []
        if model == nil, let url = bundle.url(forResource: "wordlist", withExtension: "txt"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            loaded = text
                .split(separator: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                .filter { !$0.isEmpty }
        }
        // 去重（保持首次出现顺序），避免同一词占满多个候选槽。
        var seen = Set<String>()
        let unique = loaded.filter { seen.insert($0).inserted }
        fallback = unique.isEmpty ? Self.fallbackWords : unique
        nextWords = Self.defaultNextWords
    }

    /// 测试用：注入确定词表。
    public init(words: [String], nextWords: [String: [String]] = [:]) {
        var seen = Set<String>()
        self.model = nil
        self.fallback = words.map { $0.lowercased() }.filter { seen.insert($0).inserted }
        self.nextWords = nextWords
    }

    private static func isIdeographic(_ character: Character) -> Bool {
        character.unicodeScalars.first?.properties.isIdeographic == true
    }

    /// 光标前的当前词片段（小写词中取非汉字字母序列；无则 nil）。
    /// 候选栏第一栏独立显示该片段，后两栏显示补全。
    public static func currentWord(in contextBefore: String?) -> String? {
        guard let context = contextBefore, !context.isEmpty else { return nil }
        guard context.last.map({ ($0.isLetter && !isIdeographic($0)) || $0 == "'" || $0 == "’" }) == true else { return nil }
        let fragment = context.suffix(128).reversed().prefix {
            ($0.isLetter && !isIdeographic($0)) || $0 == "'" || $0 == "’"
        }
        return fragment.contains(where: { $0.isLetter && !isIdeographic($0) }) ? String(fragment.reversed()) : nil
    }

    public func candidates(contextBefore: String?, nearbyKeys: [Int: String] = [:]) -> [CandidateItem] {
        guard let context = contextBefore, let last = context.last, !last.isNewline else { return [] }
        let prefix = Self.currentWord(in: context) ?? ""
        guard !prefix.isEmpty || last.isWhitespace else { return [] }
        let before = context.dropLast(prefix.count).suffix(160)
        let history = Self.history(before)
        let normalized = prefix.lowercased().replacingOccurrences(of: "’", with: "'")
        if let model {
            let words = model.ranked(history: history, prefix: normalized, limit: Self.maxCompletionCount)
            if prefix.isEmpty {
                return words.map { word in
                    let display = Self.englishCase(word)
                    return CandidateItem(word: display, deleteCount: 0, insertText: display + " ")
                }
            }
            guard prefix.count >= Self.minCorrectionPrefixLength, prefix.count <= 32,
                  model.logFrequency(normalized) == nil || !nearbyKeys.isEmpty else {
                return words.map { item(word: $0, prefix: prefix) }
            }
            let near = model.nearMatches(normalized).filter {
                !$0.hasPrefix(normalized) && Self.isOneEditAway(normalized, from: $0)
            }
            var ranked: [(word: String, score: Double)] = []
            for candidate in near.prefix(40) {
                let score = model.logProbability(of: candidate, history: history)
                ranked.append((candidate, score + Self.touchBonus(normalized, candidate, nearbyKeys)))
            }
            ranked.sort { lhs, rhs in
                if lhs.score == rhs.score { return lhs.word < rhs.word }
                return lhs.score > rhs.score
            }
            var proposals = words
            if let best = words.first {
                if let correction = ranked.first, correction.1 > model.logProbability(of: best, history: history) + 1.5 {
                    proposals = [correction.0, best]
                }
            } else { proposals = ranked.prefix(Self.maxCompletionCount).map { $0.0 } }
            return proposals.map { item(word: $0, prefix: prefix) }
        }
        if prefix.isEmpty { return nextWordItems(bodyBeforeTrailingWhitespace: String(before)) }
        return completionItems(forPrefix: prefix, nearbyKeys: nearbyKeys)
    }

    private static func history(_ before: Substring) -> [String] {
        let clause = before.reversed().prefix {
            ($0.isLetter && !isIdeographic($0)) || $0 == "'" || $0 == "’" || $0 == " " || $0 == "\t"
        }
        return String(clause.reversed()).lowercased().replacingOccurrences(of: "’", with: "'")
            .split(whereSeparator: \.isWhitespace).suffix(2).map(String.init)
    }

    // MARK: - R30 自动纠错

    /// 「有把握」的界限，两个平台相同（随向量下发）。分数是 log10 概率加触点加分；
    /// 由 iOS/Scripts/measure-correction.sh 量出。
    static let correctionMinScore = -4.5
    static let correctionMargin = 1.2

    /// 按空格时可以纠的词；nil = 这个位置的词不能动。输入框类型由调用方判断。
    static func correctableWord(before: String?, after: String?) -> String? {
        guard let before, let word = currentWord(in: before), (3...32).contains(word.count),
              word.first?.isLetter == true, word.last?.isLetter == true,
              !word.dropFirst().contains(where: \.isUppercase) else { return nil }
        if let next = after?.first, next.isNumber || (next.isLetter && !isIdeographic(next)) { return nil }
        let start = before.dropLast(word.count)
        // 紧挨着数字、点、斜杠、@ 等的不是单独的词；汉字边界允许。
        if let previous = start.last, !previous.isWhitespace, !"([{\"“‘".contains(previous),
           !isIdeographic(previous) { return nil }
        if word.first?.isUppercase == true,
           !AutoCapitalize.shouldCapitalize(contextBefore: String(start), type: .sentences) { return nil }
        return word
    }

    /// 一次编辑以内得分最高的词和它领先第二名多少；词认识、或没有候选时为 nil。
    func correctionProposal(_ word: String, history: [String], nearbyKeys: [Int: String])
        -> (word: String, score: Double, lead: Double)? {
        let typed = word.lowercased().replacingOccurrences(of: "’", with: "'")
        guard let model, model.logFrequency(typed) == nil, EnglishMix.shared.spelling(typed) == nil else { return nil }
        var ranked: [(word: String, score: Double)] = []
        for candidate in model.nearMatches(typed).filter({ Self.isOneEditAway(typed, from: $0) }).prefix(40) {
            let score: Double = model.logProbability(of: candidate, history: history)
            ranked.append((candidate, score + Self.touchBonus(typed, candidate, nearbyKeys)))
        }
        ranked.sort { $0.score == $1.score ? $0.word < $1.word : $0.score > $1.score }
        guard let best = ranked.first else { return nil }
        // 绝对界限不让前文的回退惩罚压低：和单看词频时取高者。
        let alone = (model.logFrequency(best.word) ?? -12) + Self.touchBonus(typed, best.word, nearbyKeys)
        return (best.word, max(best.score, alone), ranked.count > 1 ? best.score - ranked[1].score : .infinity)
    }

    /// 按空格会换成的词（大小写已按原词），连同要换掉几个字符；没把握时为 nil。
    public func correction(before: String?, after: String?, nearbyKeys: [Int: String] = [:],
                           keeping kept: [String] = []) -> CandidateItem? {
        // R37 撤销过纠正的词哪里都不再改。
        guard let word = Self.correctableWord(before: before, after: after), let before,
              !kept.contains(word.lowercased()),
              let best = correctionProposal(word, history: Self.history(before.dropLast(word.count).suffix(160)),
                                            nearbyKeys: nearbyKeys),
              best.score >= Self.correctionMinScore, best.lead >= Self.correctionMargin else { return nil }
        return item(word: best.word, prefix: word)
    }

    /// R31 这串拼音可以同时给出的英文词。
    func englishOffers(_ letters: String) -> (equal: String?, completion: String?) {
        EnglishMix.shared.offers(letters, model: model)
    }

    /// R30.5 让按空格会用的词出现在候选里；返回它的下标。
    static func showing(_ correction: CandidateItem?, in items: [CandidateItem]) -> (items: [CandidateItem], strong: Int?) {
        guard let correction else { return (items, nil) }
        if let index = items.firstIndex(where: { $0.word == correction.word }) { return (items, index) }
        return ([correction] + items.dropFirst(), 0)
    }

    // MARK: - Internals

    private func nextWordItems(bodyBeforeTrailingWhitespace body: String) -> [CandidateItem] {
        guard !body.isEmpty else { return [] }
        let lastWord = body
            .split(whereSeparator: { $0 == " " || $0.isNewline })
            .last
            .map { String($0).lowercased() } ?? ""
        guard !lastWord.isEmpty, let nexts = nextWords[lastWord] else { return [] }
        return nexts.prefix(Self.maxNextWordCount).map {
            CandidateItem(word: $0, deleteCount: 0, insertText: $0 + " ")
        }
    }

    private func completionItems(forPrefix prefix: String, nearbyKeys: [Int: String]) -> [CandidateItem] {
        let lowercased = prefix.lowercased()
        let completions = words.filter { $0 != lowercased && $0.hasPrefix(lowercased) }
        if !completions.isEmpty {
            return completions.prefix(Self.maxCompletionCount).map {
                item(word: $0, prefix: prefix)
            }
        }
        guard prefix.count >= Self.minCorrectionPrefixLength else { return [] }
        let corrections = words.enumerated().filter { Self.isOneEditAway(lowercased, from: $0.element) }
            .sorted { lhs, rhs in
                let left = Self.touchBonus(lowercased, lhs.element, nearbyKeys)
                let right = Self.touchBonus(lowercased, rhs.element, nearbyKeys)
                return left == right ? lhs.offset < rhs.offset : left > right
            }.map(\.element)
        return corrections.prefix(Self.maxCompletionCount).map {
            item(word: $0, prefix: prefix)
        }
    }

    private static func englishCase(_ word: String) -> String {
        word == "i" || word.hasPrefix("i'") ? "I" + word.dropFirst() : word
    }

    private func item(word: String, prefix: String) -> CandidateItem {
        var display = Self.englishCase(word)
        if prefix.count > 1, prefix == prefix.uppercased() {
            display = word.uppercased()
        } else if let first = prefix.first, first.isUppercase {
            display = word.prefix(1).uppercased() + word.dropFirst()
        }
        return CandidateItem(word: display, deleteCount: prefix.count, insertText: display)
    }

    // Coordinates use the stagger of an English QWERTY board. Actual edge
    // contacts add stronger evidence than adjacency alone, in log10 units.
    private static let keyCenters: [Character: (Double, Double)] = {
        var positions: [Character: (Double, Double)] = [:]
        for (row, letters) in ["qwertyuiop", "asdfghjkl", "zxcvbnm"].enumerated() {
            for (column, key) in letters.enumerated() {
                positions[key] = (Double(column) + [0.0, 0.45, 1.25][row], Double(row))
            }
        }
        return positions
    }()
    private static func touchBonus(_ typed: String, _ proposed: String, _ contacts: [Int: String]) -> Double {
        guard typed.count == proposed.count else { return 0 }
        let differences = zip(typed, proposed).enumerated().filter { $0.element.0 != $0.element.1 }
        guard differences.count == 1, let (index, pair) = differences.first,
              let a = keyCenters[pair.0], let b = keyCenters[pair.1],
              hypot(a.0-b.0, a.1-b.1) <= 1.43 else { return 0 }
        return contacts[index] == String(pair.1) ? 2.2 : 0.65
    }

    /// 编辑距离是否恰为 ≤ 1（插入/删除/替换一次）。
    private static func isOneEditAway(_ typed: String, from word: String) -> Bool {
        let a = Array(typed)
        let b = Array(word)
        if a == b { return false }
        if a.count == b.count, let i = a.indices.first(where: { a[$0] != b[$0] }), i+1 < a.count,
           a[i] == b[i+1], a[i+1] == b[i], a[(i+2)...] == b[(i+2)...] { return true }
        if abs(a.count - b.count) > 1 { return false }
        var i = 0, j = 0, edits = 0
        while i < a.count && j < b.count {
            if a[i] == b[j] {
                i += 1; j += 1
                continue
            }
            edits += 1
            if edits > 1 { return false }
            if a.count == b.count {
                i += 1; j += 1
            } else if a.count < b.count {
                j += 1
            } else {
                i += 1
            }
        }
        edits += (a.count - i) + (b.count - j)
        return edits <= 1
    }

    /// 空格后的高频下一词（首版小表，含演示句相关词，确定性便于测试）。
    static let defaultNextWords: [String: [String]] = [
        "my": ["pocket", "typewriter", "own"],
        "a": ["typewriter", "pocket"],
        "the": ["typewriter", "pocket"],
        "an": ["English", "input"],
        "in": ["my", "the"],
        "is": ["a", "the"],
        "it": ["is", "was"],
        "to": ["type", "the"],
        "type": ["my", "this"],
    ]

    /// 词表资源缺失时的保底词表（正常交付时应为空，测试会校验资源存在）。
    static let fallbackWords: [String] = [
        "the", "of", "and", "to", "in", "is", "it", "my", "type", "typewriter",
        "pocket", "word", "world", "hello", "you", "for", "with", "this", "that",
    ]
}
