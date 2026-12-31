import XCTest

/// testdata/ 里的向量由 Swift 实现生成，Android 的 :core 测试读同一批文件。
/// 默认只校验；设 UPDATE_VECTORS=1（经 xcodebuild 时写作 TEST_RUNNER_UPDATE_VECTORS=1）重写。
final class SharedVectorTests: XCTestCase {

    private static let tolerance = 0.001
    private static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().appendingPathComponent("../../testdata").standardized

    func testLayoutVectors() throws { try check("layout", layoutVectors()) }
    func testSelectricVectors() throws { try check("selectric", selectricVectors()) }
    func testCandidateVectors() throws { try check("candidates", candidateVectors()) }
    func testCandidateCommitVectors() throws {
        let cases: [Any] = CandidateCommitHarness.scenarios().map { scenario -> Any in
            var dict = scenario
            dict["expected"] = CandidateCommitHarness.run(scenario)
            return dict
        }
        try check("candidate-commit", ["cases": cases])
    }
    func testRuleVectors() throws { try check("rules", ruleVectors()) }
    func testKeyPreviewVectors() throws { try check("key-preview", keyPreviewVectors()) }
    func testGestureVectors() throws { try check("gestures", gestureVectors()) }

    func testCorrectionVectors() throws { try check("correction", correctionVectors()) }
    func testMixedVectors() throws { try check("english-mix", mixedVectors()) }

    func testPunctuationVectors() throws { try check("punctuation", punctuationVectors()) }

    func testNextWordVectors() throws { try check("next-words", nextWordVectors()) }

    /// R44：[光标前文, 要查的上下文] 和 [表里的一行, 词]。
    private func nextWordVectors() -> [String: [Any]] {
        let befores = ["", "好", "你好", "我们喜欢", "中国人民", "abc", "好a", "好，", "好 ", "好\n", "a中国", "好\n你",
                       "𠀀好", "好𠀀", "好😀", "😀好", "〇", "あ好", "好あ", "好\u{FE00}"]
        return ["contexts": befores.map { [$0, NextWords.contexts($0)] as [Any] },
                "split": ["", "的", "的 们 可以"].map { [$0, NextWords.split($0)] as [Any] }]
    }

    /// R41：[标点, 光标前文, 上屏的字, 是否还可能改成全角]。
    private func punctuationVectors() -> [String: [Any]] {
        let befores: [String?] = [nil, "", "3", "一共30", "10", "1", "12", "  1", "1a", "a1", "第1", "好\n2", "3\n好",
                                  "好\n", "３", "½", "3 ", "3.", "好", "abc", "他说“3"]
        let marks = ["，", "。", "：", ",", ".", ":", "…", "—", "、", "“"]
        return ["cases": befores.flatMap { before in
            marks.map { mark -> Any in
                [mark, before ?? NSNull(), ChinesePunctuation.convert(mark, after: before),
                 ChinesePunctuation.isRevisable(mark, after: before ?? "")] as [Any]
            }
        }]
    }

    /// R30：按空格时换成什么（null = 不动）。输入框类型的限制由各端自测。
    private func correctionVectors() -> [String: [Any]] {
        let engine = CandidateEngine()
        let befores: [String?] = [nil, "", "teh", "Teh", "I saw teh", "I saw Teh", "Done. Teh", "TEH", "tEh", "te",
            "helo3", "3helo", "wrold", "the wrold", "helllo", "recieve", "definately", "beutiful", "tomorow", "Tomorow",
            "keybaord", "pockte", "hello", "typ", "nihao", "huang", "kubectl", "wifi", "iphone", "www.helo", "a@wrold",
            "-wrold", "(wrold", "\"wrold", "“wrold", "wrold.", "wrold ", "line\nwrold", "你好wrold", "你好 wrold",
            "i dont", "Im", "xqzv", "see you tomorow", "thank yuo", "你好teh"]
        var cases: [Any] = []
        func add(_ before: String?, _ after: String? = nil, _ nearby: [Int: String] = [:]) {
            let found = engine.correction(before: before, after: after, nearbyKeys: nearby)
            cases.append(["before": before ?? NSNull(), "after": after ?? NSNull(),
                          "nearby": Dictionary(uniqueKeysWithValues: nearby.map { (String($0.key), $0.value) }),
                          "word": found?.word ?? NSNull(), "replaces": found?.deleteCount ?? 0] as [String: Any])
        }
        befores.forEach { add($0) }
        for after in ["", "ld", "2", " next", ".", "\n"] { add("wrold", after) }
        add("teh", "你好")
        add("vook", nil, [0: "b"])
        add("gello", nil, [0: "h"])
        return ["limits": [["minScore": CandidateEngine.correctionMinScore, "margin": CandidateEngine.correctionMargin]],
                "cases": cases]
    }

    /// R31：哪些英文词、排第几。index 是它在中文候选里的下标，英文为 null。
    private func mixedVectors() -> [String: [Any]] {
        let engine = CandidateEngine()
        let letters = ["a", "ni", "nh", "zg", "bj", "wd", "de", "ha", "women", "hen", "can", "fan", "lv", "ok", "app",
                       "pdf", "ppt", "vip", "hi", "hello", "email", "iphone", "wifi", "github", "wechat", "ipho",
                       "iph", "hell", "emai", "meet", "meeting", "xian", "xi'an", "shang", "hellp", "goog", "zzzz",
                       "offic", "nihao", "th", "the"]
        let offers = letters.map { text -> Any in
            let found = engine.englishOffers(text)
            return [text, EnglishMix.isFullPinyin(text), found.equal ?? NSNull(), found.completion ?? NSNull()] as [Any]
        }
        let chinese = ["甲", "乙", "丙", "丁"]
        let merge = ["hello", "ok", "women", "ipho", "nh", "emai", "app", "can", "meet"].flatMap { text in
            [0, 1, 4].map { count -> Any in
                let found = engine.englishOffers(text), list = Array(chinese.prefix(count))
                let merged = EnglishMix.merge(text, chinese: list, offers: found)
                return [text, list, merged.map { [$0.word, $0.index ?? NSNull()] as [Any] }] as [Any]
            }
        }
        return ["syllables": EnglishMix.syllables.sorted(),
                "minLogFrequency": [EnglishMix.minLogFrequency], "offers": offers, "merge": merge]
    }

    /// R28 长按符号表；R29 一步删多少、滑多远选几个词。
    private func gestureVectors() -> [String: [Any]] {
        let english = KeyboardLayout.holdSymbols(language: .english)
        let chinese = KeyboardLayout.holdSymbols(language: .chinese)
        let symbols = "qwertyuiopasdfghjklzxcvbnm".map { [String($0), english[String($0)]!] as [Any] }
        let chineseSymbols = chinese.keys.sorted().map { [$0, chinese[$0]!] as [Any] }
        // 中文分词两端系统各自实现，这里只放结果一致的西文、数字、标点、空白与换行。
        let contexts = ["", "a", "hello world", "hello world ", "one, two. ", "line one\nline two", "a\n\nb", "行\n   ",
                        "wait... what?!", "pi is 3.14", "x = 42;", "it's fine", "tab\there", "   ", "ok 👍 go"]
        let steps = contexts.map { [$0, TypistKeyboardController.wordDeleteSteps(contextBefore: $0)] as [Any] }
        let distances: [CGFloat] = [-30, -0.5, 0, 0.5, 23.5, 24, 47.5, 48, 100]
        return ["holdSymbols": symbols, "holdSymbolsChinese": chineseSymbols, "wordSteps": steps,
                "slideCounts": distances.map { [Double($0), SelectricLayout.wordDeleteCount(past: $0)] as [Any] }]
    }

    // MARK: - 布局

    private func rect(_ r: CGRect) -> [Double] {
        [r.minX, r.minY, r.width, r.height].map { Double($0) }
    }

    private func layoutVectors() -> [String: [Any]] {
        var rows: [Any] = []
        for language in InputLanguage.allCases {
            for page in KeyboardPage.allCases {
                for shift in [ShiftState.off, .oneShot, .locked] {
                    for composing in [false, true] {
                        rows.append(["language": language.rawValue, "page": page.rawValue,
                                     "shift": String(describing: shift), "shiftLocked": shift == .locked,
                                     "composing": composing,
                                     "rows": KeyboardLayout.rows(page: page, shift: shift, language: language, composing: composing).map { $0.map { [$0.id, $0.label] } }])
                    }
                }
            }
        }
        var layouts: [Any] = [], beds: [Any] = []
        for (width, height, safe) in [(320.0, 216.0, 0.0), (375, 291, 0), (390, 336, 34), (390, 358, 34),
                                      (430, 355, 34), (844, 190, 12), (320, 360, 20), (1024, 360, 20), (390, 300, 200)] {
            let layout = SelectricLayout(size: CGSize(width: width, height: height), clearance: safe)
            layouts.append(["width": width, "height": height, "clearance": safe,
                            "casting": rect(layout.casting), "bar": rect(layout.bar), "bed": rect(layout.bed),
                            "phoneHeight": Double(SelectricLayout.phoneHeight(width: width, screenHeight: height * 2.5))])
            for side in [true, false] {
                for secondRowCount in [9, 10] {
                let size = layout.bed.size
                let bed = SelectricLayout.Keybed(size: size, sideKey: side ? .globe : .hidden, secondRowCount: secondRowCount)
                // 采样点避开正中线，免得两键距离相等时由舍入决定。
                var hits: [Any] = []
                for row in 0..<9 {
                    for column in 0..<13 {
                        let x = ((Double(column) + 0.37) / 13 * Double(size.width) * 100).rounded() / 100
                        let y = ((Double(row) + 0.53) / 9 * Double(size.height) * 100).rounded() / 100
                        hits.append([x, y, bed.hit(CGPoint(x: x, y: y)) ?? -1] as [Any])
                    }
                }
                for point in [CGPoint(x: bed.keys[0].midX, y: bed.bay.maxY + 4),
                              CGPoint(x: bed.keys[0].midX, y: bed.bay.maxY - 4),
                              CGPoint(x: bed.keys[30].midX, y: size.height - 4),
                              CGPoint(x: bed.keys[34].isEmpty ? size.width - 20 : bed.keys[34].midX,
                                      y: bed.keys[10].midY)] {
                    hits.append([Double(point.x), Double(point.y), bed.hit(point) ?? -1] as [Any])
                }
                beds.append(["width": Double(size.width), "height": Double(size.height), "showsSideKey": side,
                             "secondRowCount": bed.secondRowCount, "secondRowTen": bed.secondRowCount == 10,
                             "bay": rect(bed.bay), "keys": bed.keys.map(rect), "rows": bed.rows.map(rect),
                             "carriage": [-1, 0, 1.0 / 18, 0.5, 1, 2].map { [$0, rect(bed.carriage(at: $0))] as [Any] },
                             "elementFrame": rect(bed.elementFrame), "hits": hits])
                }
            }
        }
        return ["rows": rows, "layouts": layouts, "keybeds": beds]
    }

    // MARK: - 按键预览

    private func keyPreviewVectors() -> [String: [Any]] {
        var frames: [Any] = []
        // pane 缺省即没有玻璃窗。
        func record(_ key: CGRect, _ containerWidth: CGFloat, _ barBottom: CGFloat, _ pane: CGRect = .null) {
            let frame = SelectricLayout.keyPreviewFrame(key: key, containerWidth: containerWidth,
                                                        barBottom: barBottom, pane: pane)
            var item: [String: Any] = ["key": rect(key), "containerWidth": Double(containerWidth),
                                       "barBottom": Double(barBottom), "frame": rect(frame)]
            if !pane.isNull { item["pane"] = rect(pane) }
            frames.append(item)
        }
        // 真实键面（容器坐标）：各行两端与中间的键。
        for (width, height, safe) in [(320.0, 216.0, 0.0), (360, 300, 0), (375, 291, 0), (390, 336, 34),
                                      (430, 355, 34), (844, 190, 12), (1024, 360, 20)] {
            let layout = SelectricLayout(size: CGSize(width: width, height: height), clearance: safe)
            let bed = SelectricLayout.Keybed(size: layout.bed.size)
            for slot in [0, 4, 9, 10, 18, 20, 26] {
                record(bed.keys[slot].offsetBy(dx: 0, dy: layout.bar.maxY), width, layout.bar.maxY)
            }
        }
        // 边界：间距收窄、缩高、到 32 为止盖住本键、本来就矮于 32、左右贴边。
        for room in [60.0, 56, 54, 52, 40, 32, 20, 0] {
            record(CGRect(x: 100, y: 40 + room, width: 34, height: 46), 390, 40)
        }
        record(CGRect(x: 100, y: 50, width: 20, height: 24), 390, 40)
        record(CGRect(x: 0, y: 200, width: 34, height: 46), 390, 40)
        record(CGRect(x: 356, y: 200, width: 34, height: 46), 390, 40)
        record(CGRect(x: 60, y: 200, width: 80, height: 40), 390, 40)
        // 玻璃窗：不相交、移左、移右、左右一侧放不下、两侧都放不下。
        for (keyX, paneX, paneWidth) in [(250.0, 150.0, 70.0), (150, 150, 70), (190, 150, 70),
                                         (3, 0, 70), (353, 320, 70), (180, 20, 350)] {
            record(CGRect(x: keyX, y: 80, width: 34, height: 30), 390, 0,
                   CGRect(x: paneX, y: 0, width: paneWidth, height: 60))
        }
        return ["frames": frames]
    }

    // MARK: - 字球

    private func cell(_ cell: SelectricCharacterMap?) -> Any {
        guard let cell else { return NSNull() }
        return ["row": cell.row, "column": cell.column, "glyph": cell.glyph, "slot": cell.slot,
                "yaw": Double(cell.yaw), "tilt": Double(cell.tilt)] as [String: Any]
    }

    private func selectricVectors() -> [String: [Any]] {
        var wheels: [Any] = [], cells: [Any] = []
        let extraKeys = ["a", "A", "t", "T", "z", "Z", "5", "ß", "é", "π", "", "，", "。", "：", "《", "【", "…", "—", "［", "」"]
        for wheel in TypeWheel.allCases {
            wheels.append(["wheel": wheel.rawValue, "bands": wheel.bands, "home": wheel.home])
            let keys = Array(Set(wheel.bands.flatMap { $0 })).sorted() + extraKeys
            for key in keys {
                cells.append(["key": key, "wheel": wheel.rawValue,
                              "cell": cell(SelectricCharacterMap(key, on: wheel))])
            }
        }
        var ink = SelectricInk()
        var inkSteps: [Any] = []
        func record(_ op: String, _ text: String?, _ wheel: TypeWheel, _ result: SelectricCharacterMap?) {
            inkSteps.append(["op": op, "text": text ?? NSNull(), "wheel": wheel.rawValue,
                             "cell": cell(result)] as [String: Any])
        }
        let steps: [(String, String?, TypeWheel)] = [
            ("cell", nil, .lowercase), ("select", "t", .lowercase), ("select", "t", .letters),
            ("select", "T", .lowercase), ("cell", nil, .letters), ("cell", nil, .lowercase),
            ("select", "a", .letters), ("cell", nil, .lowercase), ("select", "5", .numbers),
            ("cell", nil, .letters), ("restore", "Typ", .letters), ("restore", "TYP", .letters),
            ("restore", "", .letters), ("restore", nil, .letters), ("restore", "ty", .lowercase),
            ("restore", "a，", .lowercase), ("restore", "a🙂", .letters), ("select", "space", .letters),
            ("restore", "（", .numbers), ("cell", nil, .numbers), ("select", "%", .symbols),
        ]
        for (op, text, wheel) in steps {
            switch op {
            case "select": record(op, text, wheel, ink.select(text!, on: wheel))
            case "restore": record(op, text, wheel, ink.restore(before: text, on: wheel))
            default: record(op, text, wheel, ink.cell(on: wheel))
            }
        }
        var motion: [Any] = []
        for i in -10...260 {
            let t = Double(i) / 200
            let elapsed = Double(i) / 1000
            motion.append(["t": t, "elapsed": elapsed,
                           "ease": SelectricMotion.ease(t), "release": SelectricMotion.release(t),
                           "carriage": SelectricMotion.carriage(t), "turn": SelectricMotion.turn(t),
                           "ribbon": SelectricMotion.ribbon(elapsed), "ink": SelectricMotion.ink(elapsed),
                           "strike": SelectricMotion.strike(elapsed)])
        }
        let timelines: [[Double]] = [
            (-2...30).map { Double($0) / 30 }, (-2...60).map { Double($0) / 60 }, (-2...24).map { Double($0) / 120 },
            [-0.01, 0.019, 0.02, 0.02, 0.012, 0.072], [0.09, 0.101], [0.191], [0, 0.116],
        ]
        let cues: [Any] = timelines.map { times in
            var cues = SelectricStrikeCues()
            return times.map { [$0, cues.advance(to: $0)?.rawValue ?? NSNull()] as [Any] }
        }
        let rotations: [Any] = [(0, 0), (0.049, 0), (0.05, 0), (0, -0.32), (1.09, 0), (1.1, 0), (-2.4, 0.1)].map {
            (yaw: Float, tilt: Float) -> Any in
            [Double(yaw), Double(tilt), SelectricSound.rotation(yaw: yaw, tilt: tilt)?.rawValue ?? NSNull()] as [Any]
        }
        let sounds: [Any] = SelectricSound.allCases.map { [$0.rawValue, $0.sample, Double($0.gain)] as [Any] }
        let turnDuration: [Any] = [0, 0.1, 0.5, 1, Double.pi / 2, 2.5, Double.pi, 4].map {
            (angle: Double) -> Any in ["angle": angle, "duration": SelectricMotion.turnDuration(angle)]
        }
        var carriedTurn: [Any] = []
        for (delta, carry) in [(1.4, 0.0), (1.4, -0.6), (-2.5, 1.0), (0.0, 0.8)] {
            for i in 0...20 {
                let u = Double(i) / 20
                carriedTurn.append(["u": u, "delta": delta, "carry": carry,
                                    "value": SelectricMotion.carriedTurn(u, delta: delta, carry: carry),
                                    "slope": SelectricMotion.carriedSlope(u, delta: delta, carry: carry)])
            }
        }
        let exchange: [Any] = (0...50).map { (i: Int) -> Any in
            let u = Double(i) / 50
            return ["u": u, "e": SelectricMotion.exchange(u)]
        }
        return ["wheels": wheels, "cells": cells, "ink": inkSteps, "motion": motion, "cues": cues,
                "rotations": rotations, "sounds": sounds, "turnDuration": turnDuration,
                "carriedTurn": carriedTurn, "exchange": exchange]
    }

    // MARK: - 候选

    private func items(_ items: [CandidateItem]) -> [Any] {
        items.map { [$0.word, $0.deleteCount, $0.insertText] as [Any] }
    }

    private func candidateVectors() -> [String: [Any]] {
        let contexts = [
            "", "my pock", "Pock", "POCK", "a pock", "ty", "my pockrt", "hello worl", "my ", "a ", "I ", "i", "i'", "I’m ",
            "gello", "vook", "to vook", "thank you ", "are you ", "can you ", "Thank You  ", "pockte", "teh", "Teh", "TEH",
            "hello.", "hello. ", "zzzzz ", "zzzzz", "my\n", "line one\nthe", "word\t", "I don’t", "don't ", "it's a",
            "one, two ", "x", "qw", "wrold", "recieve", "definately", "the quick brown f", "I want to ", "how are ",
            "see you ", "你好", "你好hel", "café", "cafe\u{301} ", "🙂", "🙂 ", "abc123", "123 ", "'", "’ ", "  ",
            "antidisestablishmentarianismxx", String(repeating: "ab", count: 20), String(repeating: "word ", count: 60) + "go",
        ]
        let engine = CandidateEngine()
        var cases: [Any] = contexts.map { context -> Any in
            ["context": context, "nearby": [String: String](), "currentWord": CandidateEngine.currentWord(in: context) ?? NSNull(),
             "items": items(engine.candidates(contextBefore: context))] as [String: Any]
        }
        for (context, nearby) in [("vook", [0: "c"]), ("vook", [0: "b"]), ("gello", [0: "h"]), ("cst", [1: "a"]),
                                  ("the", [0: "r"]), ("to vook", [0: "c"]), ("pockrt", [4: "e"])] {
            cases.append(["context": context,
                          "nearby": Dictionary(uniqueKeysWithValues: nearby.map { (String($0.key), $0.value) }),
                          "currentWord": CandidateEngine.currentWord(in: context) ?? NSNull(),
                          "items": items(engine.candidates(contextBefore: context, nearbyKeys: nearby))] as [String: Any])
        }
        // 无数据库时的词表路径。
        let words = ["pock", "pocket", "pockets", "pocketbook", "poem", "cat", "cot", "cut", "I'm", "i"]
        let next = ["my": ["pocket", "typewriter", "own"]]
        let small = CandidateEngine(words: words, nextWords: next)
        let fallback: [Any] = [("my pock", [:]), ("poc", [:]), ("Po", [:]), ("PO", [:]), ("cst", [:]), ("cst", [1: "u"]),
                               ("my ", [:]), ("My\nmy ", [:]), ("i", [:]), ("zz", [:]), ("pocekt", [:])]
            .map { (context: String, nearby: [Int: String]) -> Any in
                ["context": context, "nearby": Dictionary(uniqueKeysWithValues: nearby.map { (String($0.key), $0.value) }),
                 "items": items(small.candidates(contextBefore: context, nearbyKeys: nearby))] as [String: Any]
            }
        return ["model": cases,
                "vocabularyCount": [engine.vocabularyCount],
                "wordList": [["words": words, "nextWords": next] as [String: Any]],
                "fallback": fallback]
    }

    // MARK: - 输入规则

    private func ruleVectors() -> [String: [Any]] {
        let contexts: [String?] = [nil, "", "   ", "Hello. ", "Wow! ", "Really?\n", "line one\n", "Hello wor", "Hello ",
                                   "hello\t", "a.", "a.\t ", "a, ", "a\r\n", "a\u{A0}", "。", "3. ", "e\u{301}"]
        let types: [(String, UITextAutocapitalizationType)] = [("none", .none), ("words", .words),
                                                             ("sentences", .sentences), ("allCharacters", .allCharacters)]
        var autocap: [Any] = []
        for context in contexts {
            for (name, type) in types {
                autocap.append([context ?? NSNull(), name,
                                AutoCapitalize.shouldCapitalize(contextBefore: context, type: type)] as [Any])
            }
        }
        var punctuation: [Any] = []
        for text in ["，", "。", "：", "…", "—", "、", "“", "”", "（", "）", "；", "！", "？", ",", ".", ":", "?", "!", "<", ">", "［", "］", "@", "a", " "] {
            for context: String? in [nil, "", "你好", "3", "３", "三", "他说“好", "他说“好”", "他说‘好"] {
                punctuation.append([text, context ?? NSNull(), ChinesePunctuation.convert(text, after: context)] as [Any])
            }
        }
        let keyboards: [(String, UIKeyboardType)] = [
            ("default", .default), ("asciiCapable", .asciiCapable), ("numbersAndPunctuation", .numbersAndPunctuation),
            ("url", .URL), ("numberPad", .numberPad), ("phonePad", .phonePad), ("namePhonePad", .namePhonePad),
            ("emailAddress", .emailAddress), ("decimalPad", .decimalPad), ("twitter", .twitter),
            ("webSearch", .webSearch), ("asciiCapableNumberPad", .asciiCapableNumberPad),
        ]
        var shortcuts: [Any] = []
        for (name, type) in keyboards {
            for (first, second, gap) in [("Hi", "Hi ", 0.18), ("Hi", "Hi ", 0.44), ("Hi", "Hi ", 0.46), ("Hi", "other ", 0.1),
                                         ("Hi!", "Hi! ", 0.1), ("42", "42 ", 0.1), ("好", "好 ", 0.1), ("a ", "a  ", 0.1)] {
                var rule = SpaceShortcut()
                let a = rule.shouldInsertPeriod(before: first, at: 1, type: type)
                let b = rule.shouldInsertPeriod(before: second, at: 1 + gap, type: type)
                shortcuts.append(["type": name, "prefersNumbers": type.prefersNumbers,
                                  "presses": [[first, 1.0, a] as [Any], [second, 1 + gap, b]]] as [String: Any])
            }
        }
        let shared: [Any] = [("pocket", 4, "pocket", "My pock"), ("pocket", 4, "pocket", "My Pock"), ("I", 0, "I ", ""),
                             ("pocket", 6, "pocket", "pocket"), ("don’t", 3, "don’t", "don"), ("café", 3, "café", "caf")]
            .map { (word, count, insert, context) -> Any in
                let item = CandidateItem(word: word, deleteCount: count, insertText: insert)
                return [word, count, insert, context, item.sharedPrefixLength(in: context)] as [Any]
            }
        return ["autoCapitalize": autocap, "punctuation": punctuation, "shortcuts": shortcuts,
                "sharedPrefix": shared, "engine": engineSequences()]
    }

    /// 输入状态机：每一步的事件与按键后的页面、shift。
    private func engineSequences() -> [Any] {
        let sequences: [[(String, Double)]] = [
            [("auto:", 0)] + ["t", "space", "t", "delete", "t", "return"].enumerated().map { ($0.element, Double($0.offset)) },
            [("shift", 0), ("h", 0.1), ("e", 0.2), ("shift", 0.3), ("shift", 0.5),
             ("auto:He", 0.6), ("e", 0.6), ("l", 0.7), ("shift", 2), ("h", 2.1)],
            [("shift", 0), ("shift", 0.41), ("shift", 0.5), ("shift", 0.7)],
            [("shift", 0), ("shift", 0.1), ("numbers", 0.2), ("1", 0.3), ("shift", 0.4),
             ("symbols", 0.5), ("∆", 0.6), ("numbers", 0.7), ("…", 0.8),
             ("letters", 0.9), ("letters", 1), ("a", 1.1)],
            ["nextKeyboard", "settings", "language", "emoji", "😀", "A", "€", "·", "5", "π", "'"].map { ($0, 1) },
            // shiftHold / shiftRelease / shiftSlide 是 holdShift 的三种调用，不是键。
            // 按住打两个字母；没用过就松开；锁定后按住再解除。
            [("shift", 0), ("shiftHold", 0), ("a", 0.1), ("b", 0.2), ("shiftRelease", 0.3), ("c", 0.4),
             ("shift", 1), ("shiftHold", 1), ("shiftRelease", 1.5), ("d", 1.6),
             ("shift", 2), ("shiftHold", 2), ("shiftRelease", 2.05), ("shift", 2.1), ("shiftHold", 2.1),
             ("e", 2.2), ("shiftRelease", 2.3), ("f", 2.4),
             ("shift", 3), ("shiftHold", 3), ("g", 3.1), ("shiftRelease", 3.2), ("h", 3.3)].map { ($0.0, $0.1) },
            // 从 Shift 滑到字母（含解除锁定那一下）；按住时换页；没按住的松开无效。
            [("shift", 0), ("shiftHold", 0), ("shiftSlide", 0.1), ("a", 0.2), ("b", 0.3),
             ("shift", 1), ("shift", 1.1), ("shift", 2), ("shiftHold", 2), ("shiftSlide", 2.1), ("c", 2.2), ("d", 2.3),
             ("shift", 3), ("shiftHold", 3), ("numbers", 3.1), ("letters", 3.2), ("e", 3.3),
             ("shiftRelease", 3.4), ("shiftSlide", 3.5), ("f", 3.6)].map { ($0.0, $0.1) },
            // 自动大写：auto:/noauto: 后面是位置。取消、同一位置不再亮、快速双击锁定、手动 Shift 保留。
            [("auto:", 0), ("shift", 0.1), ("auto:", 0.2), ("i", 0.3), ("noauto:i", 0.4),
             ("auto:i. ", 1), ("shift", 1.1), ("shift", 1.2), ("a", 1.3), ("shift", 2),
             ("auto:i. A", 2.1), ("noauto:i", 2.2), ("shift", 3), ("noauto:", 3.1), ("b", 3.2),
             ("auto:b\n", 4), ("shiftHold", 4), ("shiftRelease", 4.5)],
        ]
        return sequences.map { sequence -> Any in
            let engine = KeyboardInputEngine()
            return sequence.map { key, time -> Any in
                let event: InputEvent
                switch key {
                case "shiftHold": event = InputEvent(shiftChanged: engine.holdShift(true))
                case "shiftRelease": event = InputEvent(shiftChanged: engine.holdShift(false))
                case "shiftSlide": event = InputEvent(shiftChanged: engine.holdShift(false, slidToLetter: true))
                default:
                    let parts = key.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
                    if parts.count == 2, parts[0] == "auto" || parts[0] == "noauto" {
                        let changed = engine.setAutoCapitalize(parts[0] == "auto", at: String(parts[1]))
                        event = InputEvent(shiftChanged: changed)
                    } else {
                        event = engine.handleKey(key, at: time)
                    }
                }
                return ["key": key, "time": time,
                        "insertedText": event.insertedText ?? NSNull(), "deleteCount": event.deleteCount,
                        "pageChanged": event.pageChanged, "shiftChanged": event.shiftChanged,
                        "openSettings": event.openSettings, "page": engine.page.rawValue,
                        "shift": "\(engine.shift)"] as [String: Any]
            }
        }
    }

    // MARK: - 读写与比较

    /// 每个用例占一行，便于查看差异。
    private func encode(_ vectors: [String: [Any]]) throws -> Data {
        let sections = try vectors.keys.sorted().map { key -> String in
            let lines = try vectors[key]!.map { value -> String in
                let data = try JSONSerialization.data(withJSONObject: value,
                                                      options: [.sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes])
                return String(decoding: data, as: UTF8.self)
            }
            return "\"\(key)\": [\n" + lines.joined(separator: ",\n") + "\n]"
        }
        return Data(("{\n" + sections.joined(separator: ",\n") + "\n}\n").utf8)
    }

    private func check(_ name: String, _ vectors: [String: [Any]]) throws {
        let url = Self.directory.appendingPathComponent(name + ".json")
        let generated = try encode(vectors)
        if ProcessInfo.processInfo.environment["UPDATE_VECTORS"] == "1" {
            try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
            try generated.write(to: url)
            return
        }
        compare(try JSONSerialization.jsonObject(with: generated),
                try JSONSerialization.jsonObject(with: Data(contentsOf: url)), name)
    }

    /// 浮点数按绝对误差 0.001 比较，其余须相等。只报第一处。
    @discardableResult
    private func compare(_ actual: Any, _ expected: Any, _ path: String) -> Bool {
        if let a = actual as? [String: Any], let e = expected as? [String: Any] {
            guard Set(a.keys) == Set(e.keys) else { XCTFail("\(path): 字段不同"); return false }
            return a.keys.sorted().allSatisfy { compare(a[$0]!, e[$0]!, path + "." + $0) }
        }
        if let a = actual as? [Any], let e = expected as? [Any] {
            guard a.count == e.count else { XCTFail("\(path): 长度 \(a.count) ≠ \(e.count)"); return false }
            return a.indices.allSatisfy { compare(a[$0], e[$0], "\(path)[\($0)]") }
        }
        let equal: Bool
        if let a = actual as? NSNumber, let e = expected as? NSNumber {
            equal = abs(a.doubleValue - e.doubleValue) <= Self.tolerance
        } else {
            equal = (actual as? NSObject) == (expected as? NSObject)
        }
        if !equal { XCTFail("\(path): \(actual) ≠ \(expected)") }
        return equal
    }
}
