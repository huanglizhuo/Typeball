import XCTest

/// 候选与替换（计划 D3 及第 3 节“联想”约定）的自动验证。
final class CandidateEngineTests: XCTestCase {

    let engine = CandidateEngine()

    func testWordlistLoadsFromBundle() {
        XCTAssertGreaterThan(engine.words.count, 500, "词表应从随包资源加载（当前 \(engine.words.count) 词）")
        XCTAssertTrue(engine.words.contains("pocket"), "预置词表必须含 pocket（D3）")
        XCTAssertTrue(engine.words.contains("typewriter"), "预置词表必须含 typewriter（D1 样文）")
        XCTAssertTrue(engine.words.contains("world"))
    }

    // MARK: - D3 候选与替换

    func testD3CompletionForPockPrefix() {
        let items = engine.candidates(contextBefore: "my pock")
        XCTAssertEqual(items.first?.word, "pocket", "pock 的首选补全是 pocket")
        XCTAssertEqual(items.first?.deleteCount, 4, "点选只替换 4 字符前缀 pock")
        XCTAssertEqual(items.first?.insertText, "pocket")
        XCTAssertLessThanOrEqual(items.count, CandidateEngine.maxCompletionCount, "至多两个补全")
        for item in items {
            XCTAssertTrue(item.word.lowercased().hasPrefix("pock"))
        }
        // 应用：my 前缀保留。
        XCTAssertEqual(CandidateEngine.apply(items.first!, to: "my pock"), "my pocket")
    }

    /// 确定词表覆盖“两条匹配”分支：命中词按词表顺序填满两个补全槽。
    func testTwoCompletionsFillBothSlotsWithDeterministicWordlist() {
        let deterministic = CandidateEngine(
            words: ["pock", "pocket", "pockets", "pocketbook", "poem"],
            nextWords: [:])
        let items = deterministic.candidates(contextBefore: "my pock")
        XCTAssertEqual(items.count, 2, "词表命中超过两条时恰好给两条（当前词槽之外的两个补全槽）")
        XCTAssertEqual(items.map(\.word), ["pocket", "pockets"], "按词表顺序，跳过与当前词相同的项")
        XCTAssertEqual(items.map(\.deleteCount), [4, 4])
        XCTAssertEqual(CandidateEngine.apply(items[0], to: "my pock"), "my pocket")
        XCTAssertEqual(CandidateEngine.apply(items[1], to: "my pock"), "my pockets")
        // 只有一条命中时不强凑两条。
        let single = CandidateEngine(words: ["pocket", "poem"], nextWords: [:])
        XCTAssertEqual(single.candidates(contextBefore: "poc").count, 1)
    }

    /// 候选栏第一栏独立显示的“当前词”。
    func testCurrentWordExtraction() {
        XCTAssertEqual(CandidateEngine.currentWord(in: "my pock"), "pock")
        XCTAssertEqual(CandidateEngine.currentWord(in: "Pock"), "Pock", "保留用户大小写（显示原样）")
        XCTAssertEqual(CandidateEngine.currentWord(in: "hello worl"), "worl")
        XCTAssertNil(CandidateEngine.currentWord(in: "my "), "空格后无当前词")
        XCTAssertNil(CandidateEngine.currentWord(in: "hello."), "标点后无当前词")
        XCTAssertNil(CandidateEngine.currentWord(in: nil))
        XCTAssertNil(CandidateEngine.currentWord(in: ""))
    }

    func testChineseBoundaryBeforeEnglishWord() {
        XCTAssertEqual(CandidateEngine.currentWord(in: "你好hel"), "hel")
        XCTAssertNil(CandidateEngine.currentWord(in: "你好"))
        let items = engine.candidates(contextBefore: "你好hel")
        XCTAssertFalse(items.isEmpty)
        for item in items {
            XCTAssertEqual(item.deleteCount, 3)
            XCTAssertTrue(item.word.lowercased().hasPrefix("hel"))
            XCTAssertEqual(CandidateEngine.apply(item, to: "你好hel"), "你好" + item.insertText)
        }
        let fallback = CandidateEngine(words: ["help", "hello"])
        XCTAssertTrue(fallback.candidates(contextBefore: "你好hel").contains {
            $0.word == "hello" && $0.deleteCount == 3
        })
        XCTAssertEqual(CandidateEngine.currentWord(in: "你好don't"), "don't")
        XCTAssertEqual(CandidateEngine.currentWord(in: "你好I don’t"), "don’t")
        XCTAssertEqual(CandidateEngine.currentWord(in: "你好café"), "café")
    }

    func testD3ReplacementPreservesLeadingContext() {
        // 前缀以外的上文不被触碰（apply 语义：光标在文本末尾，删除前缀长度）。
        let items = engine.candidates(contextBefore: "a pock")
        XCTAssertEqual(items.first?.deleteCount, 4)
        XCTAssertEqual(CandidateEngine.apply(items.first!, to: "a pock"), "a pocket")
        let items2 = engine.candidates(contextBefore: "my pock")
        XCTAssertEqual(CandidateEngine.apply(items2.first!, to: "my pock"), "my pocket")
    }

    func testCompletionsAllStartWithPrefix() {
        let items = engine.candidates(contextBefore: "ty")
        XCTAssertFalse(items.isEmpty)
        for item in items {
            XCTAssertTrue(item.word.lowercased().hasPrefix("ty"))
            XCTAssertNotEqual(item.word.lowercased(), "ty", "候选长于当前拼写（保留当前拼写由用户决定）")
        }
    }

    /// 纠错：无前缀补全且前缀 ≥ 3 时，给编辑距离 1 的候选（pockrt → pocket）。
    func testCorrectionSuggestion() {
        let items = engine.candidates(contextBefore: "my pockrt")
        XCTAssertTrue(items.contains { $0.word.lowercased() == "pocket" },
                      "应给出 pockrt → pocket 的纠错候选")
        XCTAssertEqual(items.first?.deleteCount, 6, "替换整个拼错前缀 pockrt（6 字符）")
        XCTAssertEqual(CandidateEngine.apply(items.first!, to: "my pockrt"), "my pocket")
    }

    /// 前缀首字母大写时候选保持首字母大写（句首补全）。
    func testCapitalizationPreserved() {
        let items = engine.candidates(contextBefore: "Pock")
        XCTAssertEqual(items.first?.word, "Pocket")
    }

    // MARK: - 上下文边界

    func testNilContextYieldsNoCandidates() {
        XCTAssertTrue(engine.candidates(contextBefore: nil).isEmpty, "宿主不给上下文时无候选，输入不受影响")
    }

    func testEmptyContextYieldsNoCandidates() {
        XCTAssertTrue(engine.candidates(contextBefore: "").isEmpty)
    }

    func testPunctuationEndYieldsNoCandidates() {
        XCTAssertTrue(engine.candidates(contextBefore: "hello.").isEmpty, "句号后无当前词")
    }

    func testCursorMoveInvalidatesOldCandidates() {
        // 光标移到 "my " 之后（词首、无字母前缀）→ 旧候选失效。
        XCTAssertTrue(engine.candidates(contextBefore: "my ").allSatisfy { $0.deleteCount == 0 },
                      "空格后只剩下一词预测，不会误删前文")
    }

    /// 词中上下文：前缀来自光标前（"world" 输入到 worl 时）。
    func testMidWordCompletion() {
        let items = engine.candidates(contextBefore: "hello worl")
        XCTAssertTrue(items.contains { $0.word.lowercased() == "world" })
    }

    // MARK: - 下一词预测（空格后）

    func testNextWordPredictionAfterSpace() {
        let items = engine.candidates(contextBefore: "my ")
        XCTAssertEqual(items.count, 2)
        XCTAssertTrue(items.contains { $0.word == "own" })
        for item in items {
            XCTAssertEqual(item.deleteCount, 0, "下一词预测不删除任何字符")
            XCTAssertEqual(item.insertText, item.word + " ", "插入词与空格")
        }
        XCTAssertEqual(CandidateEngine.apply(items.first!, to: "my "), "my " + items[0].word + " ")
    }

    func testAdjacentKeysUseTouchLocationAndSentenceHistory() {
        XCTAssertEqual(engine.candidates(contextBefore: "gello").first?.word, "hello")
        XCTAssertEqual(engine.candidates(contextBefore: "vook").first?.word, "book")
        XCTAssertEqual(engine.candidates(contextBefore: "vook", nearbyKeys: [0:"c"]).first?.word, "cook")
        XCTAssertEqual(engine.candidates(contextBefore: "to vook").first?.word, "look")
    }

    func testModelUsesTwoWordsOfHistoryAndHandlesTranspositions() {
        XCTAssertGreaterThan(engine.vocabularyCount, 30_000)
        XCTAssertEqual(engine.candidates(contextBefore: "thank you ").first?.word, "for")
        XCTAssertNotEqual(engine.candidates(contextBefore: "are you "), engine.candidates(contextBefore: "can you "))
        XCTAssertTrue(engine.candidates(contextBefore: "pockte").contains { $0.word == "pocket" })
        XCTAssertEqual(CandidateEngine.currentWord(in: "I don’t"), "don’t")
        XCTAssertTrue(engine.candidates(contextBefore: "teh").contains { $0.word == "the" })
        XCTAssertEqual(engine.candidates(contextBefore: "POCK").first?.word, "POCKET")
    }

    func testNextWordUnknownWordYieldsNothing() {
        XCTAssertTrue(engine.candidates(contextBefore: "zzzzz ").isEmpty)
    }

    func testNewlineIsNotNextWordTrigger() {
        // 换行后不做下一词预测（交给句首自动大写）。
        XCTAssertTrue(engine.candidates(contextBefore: "my\n").isEmpty)
    }
}

private extension CandidateEngine {
    /// 把候选应用到文本：先删前缀再插入。
    static func apply(_ item: CandidateItem, to text: String) -> String {
        let delete = min(item.deleteCount, text.count)
        return String(text.dropLast(delete)) + item.insertText
    }
}
