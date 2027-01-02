import XCTest

/// librime 是进程级单例，所有用例共用一个引擎与一个临时用户词典。
final class PinyinEngineTests: XCTestCase {

    /// 词库复制一份，用例可以拿走其中的文件。
    static let data = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    static let user = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    static let engine: PinyinEngine? = {
        guard let bundled = Bundle(for: PinyinEngineTests.self).url(forResource: "pinyin-data", withExtension: nil),
              (try? FileManager.default.copyItem(at: bundled, to: data)) != nil else { return nil }
        return PinyinEngine(dataDirectory: data, userDirectory: user)
    }()
    private var engine: PinyinEngine!

    override func setUpWithError() throws {
        engine = try XCTUnwrap(Self.engine)
        engine.configure(learns: true, fuzzy: [], nineKey: false, scheme: .full, emoji: true)
        engine.reset()
    }

    private func type(_ text: String) { for character in text { XCTAssertTrue(engine.type(character)) } }

    // MARK: - 挂起时不持锁（0xDEAD10CC）

    /// 本进程是否还开着用户词典的 LOCK。同进程用 F_GETLK 看不到自己的锁，所以查描述符。
    static func holdsUserLock() -> Bool {
        let suffix = "\(user.lastPathComponent)/clothtype_pinyin.userdb/LOCK"
        var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        return (0..<getdtablesize()).contains {
            fcntl($0, F_GETPATH, &path) == 0 && String(cString: path).hasSuffix(suffix)
        }
    }

    func testCloseReleasesTheLockAndKeepsCompositionAndLearnedWords() throws {
        XCTAssertTrue(engine.clearLearnedWords())
        XCTAssertFalse(Self.holdsUserLock())
        let original = first("pangqiuzhe")
        let phrase = teach("pangqiuzhe")
        XCTAssertNotEqual(phrase, original)
        XCTAssertTrue(Self.holdsUserLock())
        engine.close()
        XCTAssertFalse(Self.holdsUserLock())
        XCTAssertEqual(first("pangqiuzhe"), phrase)

        type("nihao")
        engine.close()
        XCTAssertFalse(Self.holdsUserLock())
        XCTAssertEqual(engine.rawInput, "nihao")
        XCTAssertEqual(engine.state.preedit, "ni hao")
        XCTAssertEqual(engine.commitFirst(), "你好")

        // 逐词选了一半时关掉：选择丢了，旧下标不能拿去选新列表。
        type("nihao")
        XCTAssertNil(engine.select(try XCTUnwrap(engine.state.candidates.firstIndex(of: "你"))))
        engine.close()
        XCTAssertNil(engine.select(0))
        XCTAssertEqual(engine.state.preedit, "ni hao")
    }

    func testExpiringActivityClosesAndTypingResumes() {
        var blocks: [(Bool) -> Void] = []
        let previous = engine.expiringActivity
        engine.close()
        engine.expiringActivity = { blocks.append($0) }
        defer { engine.expiringActivity = previous }
        type("niha")
        XCTAssertEqual(blocks.count, 1)
        guard let block = blocks.first else { return }
        let waiting = expectation(description: "活动随 close 结束"), expired = expectation(description: "到期")
        DispatchQueue.global().async { block(false); waiting.fulfill() }
        DispatchQueue.global().async { block(true); expired.fulfill() }
        wait(for: [waiting, expired], timeout: 5)
        XCTAssertFalse(Self.holdsUserLock())
        type("o")
        XCTAssertEqual(engine.commitFirst(), "你好")
    }

    /// R44 打包进应用的后续词表。
    func testBundledNextWords() throws {
        let table = try XCTUnwrap(engine.nextTable)
        XCTAssertEqual(table.nextWords(after: "今天"), ["的", "我们", "是", "早上", "晚上"])
        XCTAssertEqual(table.nextWords(after: "abc今天"), table.nextWords(after: "今天"))
        XCTAssertEqual(table.nextWords(after: "中国人"), [], "空行不退回更短的后缀")
        XCTAssertFalse(table.nextWords(after: "人").isEmpty)
        XCTAssertEqual(table.nextWords(after: "今天。"), [])

        let broken = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("not a database".utf8).write(to: broken)
        defer { try? FileManager.default.removeItem(at: broken) }
        XCTAssertEqual(EnglishLanguageModel(url: broken)?.nextWords(after: "今天") ?? [], [])
        XCTAssertNil(EnglishLanguageModel(url: broken.appendingPathExtension("missing")))

        let start = CFAbsoluteTimeGetCurrent()
        for _ in 0..<1000 { _ = table.nextWords(after: "我们喜欢") }
        print("R44 nextWords: \(CFAbsoluteTimeGetCurrent() - start) ms per lookup")
    }

    func testWordAndSentence() {
        type("nihao")
        XCTAssertEqual(engine.state.preedit, "ni hao")
        XCTAssertEqual(engine.commitFirst(), "你好")
        XCTAssertFalse(engine.isComposing)
        type("jintiantianqihenhao")
        XCTAssertEqual(engine.commitFirst(), "今天天气很好")
    }

    func testAbbreviationSeparatorAndUmlaut() {
        type("nh")
        XCTAssertTrue(engine.state.candidates.contains("你好"))
        engine.reset()
        type("xi'an")
        XCTAssertEqual(engine.state.candidates.first, "西安")
        engine.reset()
        type("nv")
        XCTAssertTrue(engine.state.candidates.contains("女"))
    }

    func testPartialSelectionContinuesWithRemainder() throws {
        type("nihao")
        let single = try XCTUnwrap(engine.state.candidates.firstIndex(of: "你"))
        XCTAssertNil(engine.select(single))
        XCTAssertTrue(engine.state.preedit.hasPrefix("你"))
        let rest = try XCTUnwrap(engine.state.candidates.firstIndex(of: "好"))
        XCTAssertEqual(engine.select(rest), "你好")
        XCTAssertEqual(engine.state, .init())
    }

    // MARK: - R21 邻键纠错

    /// "nihso" 的 s 偏向 a。
    private let slipped: [Character?] = [nil, nil, nil, "a", nil]

    func testCorrectionSelectsNeighbourSpelling() throws {
        type("nihso")
        let found = try XCTUnwrap(engine.corrections(neighbors: slipped))
        XCTAssertGreaterThanOrEqual(found.at, 1)
        XCTAssertLessThanOrEqual(found.items.count, 2)
        let hello = try XCTUnwrap(found.items.first)
        XCTAssertEqual(hello.word, "你好")
        XCTAssertEqual(hello.letters, "nihao")
        XCTAssertEqual(engine.select(hello), "你好")
        XCTAssertEqual(engine.state, .init())
        XCTAssertFalse(engine.isComposing)
    }

    func testCorrectionLeavesCompositionExact() throws {
        // 三个拼音不完整的串，候选多于一批。
        for (letters, at, neighbor) in [("nihso", 3, "a"), ("zhobg", 3, "n"), ("yiv", 2, "n")] as [(String, Int, Character)] {
            var neighbors = [Character?](repeating: nil, count: letters.count)
            neighbors[at] = neighbor
            engine.reset()
            type(letters)
            let before = engine.state
            var more = before
            var loaded: [String] = []
            if before.hasMore {
                engine.loadMore()
                loaded = engine.state.candidates
                more = engine.state
                engine.reset()
                type(letters)
            }
            XCTAssertNotNil(engine.corrections(neighbors: neighbors), letters)
            XCTAssertEqual(engine.state, before, letters)
            XCTAssertEqual(engine.rawInput, letters)
            guard before.hasMore else { continue }
            engine.loadMore()
            XCTAssertEqual(engine.state, more, letters)
            XCTAssertNotNil(engine.corrections(neighbors: neighbors), letters)
            XCTAssertEqual(engine.state, more, letters)
            XCTAssertEqual(engine.rawInput, letters)
            // librime 自己的候选列表也一样：靠后的下标仍选得到同一个词。
            let last = loaded.count - 1
            XCTAssertEqual(engine.select(last) ?? String(engine.state.preedit.prefix(loaded[last].count)), loaded[last])
        }
    }

    func testCorrectionSkips() {
        type("nihao")
        XCTAssertNil(engine.corrections(neighbors: [nil, nil, nil, "s", nil]), "拼音完整")
        engine.reset()
        type("xi'ah")
        XCTAssertNil(engine.corrections(neighbors: [nil, nil, nil, nil, "n"]), "有隔音符")
        engine.reset()
        type("shj")
        XCTAssertNil(engine.corrections(neighbors: [nil, nil, "i"]), "原串前 10 个候选都能转换整串")
        engine.reset()
        type("nihso")
        XCTAssertNil(engine.corrections(neighbors: [nil, nil, nil, nil, nil]), "没有偏向")
        XCTAssertNil(engine.corrections(neighbors: ["a"]), "长度对不上")
        XCTAssertNil(engine.corrections(neighbors: [nil, nil, nil, "q", nil]), "换了仍不完整")
        engine.reset()
        type("zhobg")
        XCTAssertNil(engine.select(engine.state.candidates.firstIndex(of: "中")!))
        XCTAssertNil(engine.corrections(neighbors: [nil, nil, nil, "n", nil]), "已经选过词")
    }

    func testCorrectionLearnsOnlyWhenLearning() throws {
        for learns in [false, true] {
            XCTAssertTrue(engine.clearLearnedWords())
            let original = first("jin")
            engine.configure(learns: learns, fuzzy: [])
            var word = ""
            for _ in 0..<5 {
                engine.reset()
                type("jiv")
                // 学到以后它排到前面，所以按词找。
                let item = try XCTUnwrap(engine.corrections(neighbors: [nil, nil, "n"])?.items.first { $0.word != original })
                word = try XCTUnwrap(engine.select(item))
            }
            engine.configure(learns: true, fuzzy: [])
            reopen()
            XCTAssertEqual(first("jin"), learns ? word : original, "learns \(learns)")
        }
        XCTAssertTrue(engine.clearLearnedWords())
    }

    func testDeletingBackToEmpty() {
        type("ni")
        engine.deleteBackward()
        XCTAssertEqual(engine.rawInput, "n")
        engine.deleteBackward()
        XCTAssertEqual(engine.state, .init())
        XCTAssertFalse(engine.isComposing)
    }

    func testUnconvertibleInputIsNeverLost() {
        type("vvv")
        XCTAssertFalse(engine.state.hasMore)
        XCTAssertEqual(engine.commitFirst(), "vvv")
        XCTAssertFalse(engine.isComposing)
    }

    private func first(_ pinyin: String) -> String? {
        engine.reset()
        type(pinyin)
        defer { engine.reset() }
        return engine.state.candidates.first
    }

    private var allFuzzy: [Set<FuzzyPinyin>] {
        FuzzyPinyin.allCases.reduce([[]]) { sets, group in sets + sets.map { $0.union([group]) } }
    }

    func testEveryConfigurationLoadsItsOwnRules() {
        XCTAssertEqual(allFuzzy.count, 32)
        for learns in [true, false] {
            for fuzzy in allFuzzy {
                engine.configure(learns: learns, fuzzy: fuzzy)
                XCTAssertEqual(first("nihao"), "你好", "\(fuzzy)")
                XCTAssertEqual(first("zhogn"), "中", "\(fuzzy)")
                XCTAssertEqual(first("cifan") == "吃饭", fuzzy.contains(.zcs), "\(fuzzy)")
                XCTAssertEqual(first("fanbian") == "方便", fuzzy.contains(.nasal), "\(fuzzy)")
                XCTAssertEqual(first("liunai") == "牛奶", fuzzy.contains(.nl), "\(fuzzy)")
            }
        }
    }

    func testExactSpellingRanksAboveFuzzy() throws {
        engine.configure(learns: false, fuzzy: Set(FuzzyPinyin.allCases))
        XCTAssertEqual(first("zong"), "总")
        XCTAssertEqual(first("zhong"), "中")
        XCTAssertEqual(first("lan"), "蓝")
        type("zong")
        XCTAssertTrue(engine.state.candidates.prefix(3).contains("中"))
    }

    func testConfigureDropsCompositionOnlyWhenChanged() {
        type("ni")
        engine.configure(learns: true, fuzzy: [])
        XCTAssertEqual(engine.rawInput, "ni")
        engine.configure(learns: true, fuzzy: [.nl])
        XCTAssertEqual(engine.state, .init())
        XCTAssertFalse(engine.isComposing)
    }

    func testAllCandidatesCanBeLoadedAndSelected() {
        type("yi")
        XCTAssertEqual(engine.state.candidates.count, 50)
        XCTAssertTrue(engine.state.hasMore)
        let first = engine.state.candidates
        while engine.state.hasMore {
            let count = engine.state.candidates.count
            engine.loadMore()
            XCTAssertGreaterThan(engine.state.candidates.count, count)
        }
        let all = engine.state.candidates
        XCTAssertEqual(Array(all.prefix(50)), first)
        XCTAssertEqual(Set(all).count, all.count)
        engine.loadMore()
        XCTAssertEqual(engine.state.candidates, all)
        let index = all.count - 1
        XCTAssertGreaterThanOrEqual(index, 50)
        XCTAssertEqual(engine.select(index), all[index])
        XCTAssertEqual(engine.state, .init())
    }

    /// 逐字选靠后的单字，拼出一个词库里不会排在前面的词。
    private func commitUnusual(_ pinyin: String) -> String {
        type(pinyin)
        for _ in pinyin {
            let single = engine.state.candidates.indices.filter { engine.state.candidates[$0].count == 1 }
            if let text = engine.select(single[min(6, single.count - 1)]) { return text }
        }
        XCTFail("没有选完")
        return ""
    }

    private func teach(_ pinyin: String) -> String {
        var phrase = ""
        for _ in 0..<5 { phrase = commitUnusual(pinyin) }
        return phrase
    }

    /// 换到别的方案再换回来，用户词典随之关闭重开。
    private func reopen() {
        engine.configure(learns: false, fuzzy: [])
        engine.configure(learns: true, fuzzy: [])
    }

    func testLearningCanBeTurnedOffAndCleared() {
        let input = "pangqiuzhe"
        XCTAssertTrue(engine.clearLearnedWords())
        let original = first(input)

        engine.configure(learns: false, fuzzy: [])
        let ignored = teach(input)
        XCTAssertNotEqual(ignored, original)
        XCTAssertEqual(first(input), original)
        engine.configure(learns: true, fuzzy: [])
        XCTAssertEqual(first(input), original)

        let phrase = teach(input)
        XCTAssertNotEqual(phrase, original)
        reopen()
        XCTAssertEqual(first(input), phrase)
        // 关掉后不使用已学的词；模糊音共用同一份词典。
        engine.configure(learns: false, fuzzy: [])
        XCTAssertEqual(first(input), original)
        engine.configure(learns: true, fuzzy: [.zcs])
        XCTAssertEqual(first(input), phrase)

        type("ni")
        XCTAssertTrue(engine.clearLearnedWords())
        XCTAssertEqual(engine.state, .init())
        XCTAssertEqual(engine.fuzzy, [.zcs])
        XCTAssertEqual(first("cifan"), "吃饭")
        XCTAssertEqual(first(input), original)
        reopen()
        XCTAssertEqual(first(input), original)
    }

    /// R43.2：撤回后排序与上屏前一样；之后别的上屏也不会让记忆补写进去。
    func testRevertLearningForgetsTheJustLearnedPhrase() {
        let input = "pangqiuzhe"
        func ranking() -> [String] {
            type(input)
            defer { engine.reset() }
            return engine.state.candidates
        }
        for revert in [false, true] {
            XCTAssertTrue(engine.clearLearnedWords())
            let before = ranking()
            let phrase = commitUnusual(input)
            XCTAssertNotEqual(phrase, before.first)
            if revert { engine.revertLearning() }
            type("nihao")
            _ = engine.commitFirst()
            reopen()
            XCTAssertEqual(ranking() == before, revert)
        }
    }

    func testMissingVariantNeverLeavesLearningOn() throws {
        let file = Self.data.appendingPathComponent("build/clothtype_pinyin_zl_private.schema.yaml")
        let saved = try Data(contentsOf: file)
        try FileManager.default.removeItem(at: file)
        defer { try? saved.write(to: file) }
        XCTAssertTrue(engine.clearLearnedWords())
        let original = first("pangqiuzhe")
        engine.configure(learns: false, fuzzy: [.zcs, .nl])
        XCTAssertEqual(first("nihao"), "你好")
        _ = teach("pangqiuzhe")
        engine.configure(learns: true, fuzzy: [])
        XCTAssertEqual(first("pangqiuzhe"), original)
    }

    // MARK: - 统一万象词库、Emoji、双拼、模糊音 f/h r/l、九宫格注释与 _private 方案

    func testUnifiedGrammarHotwordsAndRareChars() {
        engine.configure(learns: false, fuzzy: [], nineKey: false, scheme: .full, emoji: false)
        XCTAssertEqual(first("woxiangqingjiayitian"), "我想请假一天")
        XCTAssertEqual(first("damoxing"), "大模型")

        engine.reset()
        type("zhe")
        while engine.state.candidates.count < 100, engine.state.hasMore { engine.loadMore() }
        XCTAssertTrue(engine.state.candidates.prefix(100).contains("喆"), "超 8105 生僻字 喆 应可打出")
    }

    func testEmojiOptionTogglesWithoutDroppingComposition() {
        engine.configure(learns: false, fuzzy: [], nineKey: false, scheme: .full, emoji: true)
        type("kaixin")
        XCTAssertTrue(engine.state.candidates.prefix(10).contains("😄"),
                      "emoji 开启时 kaixin 应含 😄，实际：\(Array(engine.state.candidates.prefix(10)))")

        engine.configure(learns: false, fuzzy: [], nineKey: false, scheme: .full, emoji: false)
        XCTAssertEqual(engine.rawInput, "kaixin", "仅切换 emoji 不应丢失组合")
        XCTAssertFalse(engine.state.candidates.prefix(10).contains("😄"),
                       "emoji 关闭时 kaixin 不应含 😄，实际：\(Array(engine.state.candidates.prefix(10)))")

        engine.configure(learns: false, fuzzy: [], nineKey: false, scheme: .full, emoji: true)
        XCTAssertEqual(engine.rawInput, "kaixin", "切回 emoji 开启不应丢失组合")
        XCTAssertTrue(engine.state.candidates.prefix(10).contains("😄"))
    }

    func testFourShuangpinLayouts() {
        let cases: [(PinyinScheme, String, String)] = [
            (.xiaohe, "nihc", "你好"),
            (.xiaohe, "vsgo", "中国"),
            (.xiaohe, "bwjk", "北京"),
            (.xiaohe, "ai", "爱"),
            (.xiaohe, "er", "二"),
            (.zrm, "nihk", "你好"),
            (.zrm, "vsgo", "中国"),
            (.zrm, "bzjy", "北京"),
            (.zrm, "ai", "爱"),
            (.zrm, "er", "二"),
            (.ms, "nihk", "你好"),
            (.ms, "vsgo", "中国"),
            (.ms, "bzj;", "北京"),
            (.ms, "ol", "爱"),
            (.ms, "or", "二"),
            (.sogou, "nihk", "你好"),
            (.sogou, "vsgo", "中国"),
            (.sogou, "bzj;", "北京"),
            (.sogou, "ol", "爱"),
            (.sogou, "or", "二"),
        ]
        for (scheme, input, expected) in cases {
            engine.configure(learns: false, fuzzy: [], nineKey: false, scheme: scheme, emoji: false)
            engine.reset()
            type(input)
            XCTAssertTrue(engine.state.candidates.prefix(5).contains(expected),
                          "\(scheme.rawValue) \(input) 期望含 \(expected)，实际：\(Array(engine.state.candidates.prefix(5)))")
        }
    }

    func testFuzzyFHAndRL() {
        engine.configure(learns: false, fuzzy: [.fh], nineKey: false, scheme: .full, emoji: false)
        XCTAssertEqual(first("feiji"), "飞机")
        XCTAssertEqual(first("hunan"), "湖南")
        type("heiji")
        XCTAssertTrue(engine.state.candidates.prefix(5).contains("飞机"))
        engine.reset()
        type("funan")
        XCTAssertTrue(engine.state.candidates.prefix(8).contains("湖南"))

        engine.configure(learns: false, fuzzy: [.rl], nineKey: false, scheme: .full, emoji: false)
        XCTAssertEqual(first("ren"), "人")
        engine.reset()
        type("len")
        XCTAssertTrue(engine.state.candidates.prefix(5).contains("人"))
        engine.reset()
        type("laoshi")
        XCTAssertTrue(engine.state.candidates.prefix(2).contains("老师"))
        engine.reset()
        type("raoshi")
        XCTAssertTrue(engine.state.candidates.prefix(5).contains("老师"))
    }

    func testNineKeyKeepsCommentWhenEmojiEnabled() {
        engine.configure(learns: false, fuzzy: [], nineKey: true, scheme: .full, emoji: true)
        type("64426")
        XCTAssertTrue(engine.state.candidates.prefix(5).contains("你好"))
        XCTAssertFalse(engine.state.comment.isEmpty, "九宫格开启 Emoji 时应保留首选拼音 comment")
    }

    func testPrivateVariantsWorkWithoutLearning() {
        XCTAssertTrue(engine.clearLearnedWords())
        engine.configure(learns: false, fuzzy: [.fh, .rl], nineKey: false, scheme: .xiaohe, emoji: true)
        XCTAssertFalse(engine.learns)
        XCTAssertEqual(PinyinEngine.schemaName(learns: false, fuzzy: [.fh, .rl], nineKey: false, scheme: .xiaohe),
                       "clothtype_sp_xiaohe_fr_private")
        type("nihc")
        XCTAssertTrue(engine.state.candidates.prefix(5).contains("你好"))
        XCTAssertEqual(engine.commitFirst(), "你好")
        XCTAssertFalse(Self.holdsUserLock(), "_private 隐私方案不应持有 userdb 锁")

        engine.configure(learns: false, fuzzy: [.fh, .rl], nineKey: true, scheme: .full, emoji: true)
        type("64426")
        XCTAssertTrue(engine.state.candidates.prefix(5).contains("你好"))
        XCTAssertFalse(engine.state.comment.isEmpty)
        XCTAssertFalse(Self.holdsUserLock())
    }

    func testPunctuation() {
        // 键 id 已经是上屏字符：除数字后 R41 与省略号/破折号外原样返回。
        XCTAssertEqual(ChinesePunctuation.convert("，", after: "你好"), "，")
        XCTAssertEqual(ChinesePunctuation.convert(",", after: "你好"), ",")
        XCTAssertEqual(ChinesePunctuation.convert(".", after: "3"), ".")
        XCTAssertEqual(ChinesePunctuation.convert("。", after: "3"), ".")
        XCTAssertEqual(ChinesePunctuation.convert("，", after: "3"), ",")
        XCTAssertEqual(ChinesePunctuation.convert("：", after: "3"), ":")
        XCTAssertEqual(ChinesePunctuation.convert("，", after: "3."), "，")
        XCTAssertEqual(ChinesePunctuation.convert("，", after: "３"), "，")
        XCTAssertEqual(ChinesePunctuation.convert("，", after: nil), "，")
        XCTAssertEqual(ChinesePunctuation.convert("…", after: "你好"), "……")
        XCTAssertEqual(ChinesePunctuation.convert("—", after: "3"), "——")
        XCTAssertEqual(ChinesePunctuation.convert("\"", after: "他说"), "\"")
        XCTAssertEqual(ChinesePunctuation.convert("\"", after: "他说“好"), "\"")
        XCTAssertEqual(ChinesePunctuation.convert("@", after: ""), "@")
        XCTAssertEqual(ChinesePunctuation.convert("’", after: nil), "’")
        XCTAssertEqual(ChinesePunctuation.convert("\\", after: nil), "\\")
        XCTAssertEqual(ChinesePunctuation.convert("<", after: "他说"), "<")
        XCTAssertEqual(ChinesePunctuation.convert("'", after: "他说‘好"), "'")

        // isRevisable 查的是正文里实际写下的半角符号；纯数字行的句号是编号。
        XCTAssertTrue(ChinesePunctuation.isRevisable(",", after: "3"))
        XCTAssertTrue(ChinesePunctuation.isRevisable(":", after: "10"))
        XCTAssertFalse(ChinesePunctuation.isRevisable(".", after: "3"))
        XCTAssertFalse(ChinesePunctuation.isRevisable(".", after: "好\n12"))
        XCTAssertTrue(ChinesePunctuation.isRevisable(".", after: "第3"))
        XCTAssertTrue(ChinesePunctuation.isRevisable(".", after: "3.1"))
        XCTAssertFalse(ChinesePunctuation.isRevisable("，", after: "3"))
        XCTAssertFalse(ChinesePunctuation.isRevisable("?", after: "3"))
    }
}
