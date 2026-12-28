import XCTest

/// 键位表与按键 ID 契约（对应 Gboard 键位、槽号与长按字符约定）。
final class LayoutTests: XCTestCase {
    private func ids(_ row: KeyRow) -> [String] { row.map(\.id) }
    private func labels(_ row: KeyRow) -> [String] { row.map(\.label) }

    func testEnglishLettersRowsAndSlotOrder() {
        let rows = KeyboardLayout.rows(page: .letters, language: .english)
        XCTAssertEqual(rows.map(\.count), [10, 9, 9, 6])
        XCTAssertEqual(ids(rows[0]), Array("qwertyuiop").map(String.init))
        XCTAssertEqual(ids(rows[1]), Array("asdfghjkl").map(String.init))
        XCTAssertEqual(rows[2].first?.id, FunctionKeyID.shift)
        XCTAssertEqual(rows[2].first?.label, "⇧")
        XCTAssertEqual(ids(rows[2]).dropFirst().dropLast(), Array("zxcvbnm").map(String.init))
        XCTAssertEqual(rows[2].last?.id, FunctionKeyID.delete)
        XCTAssertEqual(rows[2].last?.label, "⌫")
        XCTAssertEqual(ids(rows[3]), [FunctionKeyID.numbers, FunctionKeyID.nextKeyboard,
                                      FunctionKeyID.space, FunctionKeyID.return, ",", "."])
        XCTAssertEqual(labels(rows[3]), ["?123", "切换键盘", "space", "⏎", ",", "."])

        let flat = rows.flatMap { $0 }
        XCTAssertEqual(flat.count, 34)
        XCTAssertEqual(flat[28].id, FunctionKeyID.numbers)
        XCTAssertEqual(flat[29].id, FunctionKeyID.nextKeyboard)
        XCTAssertEqual(flat[30].id, FunctionKeyID.space)
        XCTAssertEqual(flat[31].id, FunctionKeyID.return)
        XCTAssertEqual(flat[32].id, ",")
        XCTAssertEqual(flat[33].id, ".")
    }

    func testEnglishNumbersAndSymbolsRows() {
        let numbers = KeyboardLayout.rows(page: .numbers, language: .english)
        XCTAssertEqual(numbers.map(\.count), [10, 9, 9, 7])
        XCTAssertEqual(ids(numbers[0]), Array("1234567890").map(String.init))
        XCTAssertEqual(ids(numbers[1]), Array("@#$_&-+()").map(String.init))
        XCTAssertEqual(numbers[2].first?.id, FunctionKeyID.symbols)
        XCTAssertEqual(numbers[2].first?.label, "=\\<")
        XCTAssertEqual(ids(numbers[2]).dropFirst().dropLast(), Array("*\"':;!?").map(String.init))
        XCTAssertEqual(numbers[2].last?.id, FunctionKeyID.delete)
        XCTAssertEqual(ids(numbers[3]), [FunctionKeyID.letters, FunctionKeyID.nextKeyboard,
                                         FunctionKeyID.space, FunctionKeyID.return, ",", ".", "/"])
        XCTAssertEqual(labels(numbers[3]), ["ABC", "切换键盘", "space", "⏎", ",", ".", "/"])

        let symbols = KeyboardLayout.rows(page: .symbols, language: .english)
        XCTAssertEqual(symbols.map(\.count), [10, 9, 9, 7])
        XCTAssertEqual(ids(symbols[0]), Array("~`|•√π÷×§∆").map(String.init))
        XCTAssertEqual(ids(symbols[1]), Array("£¢€¥^°={}").map(String.init))
        XCTAssertEqual(symbols[2].first?.id, FunctionKeyID.numbers)
        XCTAssertEqual(symbols[2].first?.label, "?123")
        XCTAssertEqual(ids(symbols[2]).dropFirst().dropLast(), Array("%©®™✓[]").map(String.init))
        XCTAssertEqual(ids(symbols[3]), [FunctionKeyID.letters, FunctionKeyID.nextKeyboard,
                                         FunctionKeyID.space, FunctionKeyID.return, "<", ">", "\\"])
        XCTAssertEqual(symbols[3].last?.id, "\\")
        XCTAssertEqual(symbols[3].last?.label, "\\")

        for (page, extra) in [(KeyboardPage.numbers, "/"), (.symbols, "\\")] {
            let flat = KeyboardLayout.rows(page: page, language: .english).flatMap { $0 }
            XCTAssertEqual(flat.count, 35)
            XCTAssertEqual(flat[34].id, extra)
            XCTAssertEqual(flat[18].id, page == .numbers ? ")" : "}")
            XCTAssertEqual(flat[19].id, page == .numbers ? FunctionKeyID.symbols : FunctionKeyID.numbers)
        }
    }

    func testChineseRowsAndComposingSeparator() {
        let letters = KeyboardLayout.rows(page: .letters, language: .chinese)
        XCTAssertEqual(ids(letters[0]), Array("qwertyuiop").map(String.init))
        XCTAssertEqual(ids(letters[3]), [FunctionKeyID.numbers, FunctionKeyID.nextKeyboard,
                                         FunctionKeyID.space, FunctionKeyID.return, "，", "。"])
        XCTAssertEqual(labels(letters[3]), ["?123", "切换键盘", "space", "⏎", "，", "。"])

        let composing = KeyboardLayout.rows(page: .letters, shift: .off, language: .chinese, composing: true)
        XCTAssertEqual(composing[2].first?.id, "'")
        XCTAssertEqual(composing[2].first?.label, "分词")
        XCTAssertFalse(ids(composing[2]).contains(FunctionKeyID.shift))
        XCTAssertEqual(labels(composing[2])[1...7].map { $0 }, Array("zxcvbnm").map(String.init))

        let numbers = KeyboardLayout.rows(page: .numbers, language: .chinese)
        XCTAssertEqual(ids(numbers[1]), Array("@#$_&-+（）").map(String.init))
        XCTAssertEqual(numbers[2].first?.label, "=\\<")
        XCTAssertEqual(ids(numbers[2]).dropFirst().dropLast(), Array("、“”：；！？").map(String.init))
        XCTAssertEqual(ids(numbers[3]), [FunctionKeyID.letters, FunctionKeyID.nextKeyboard,
                                         FunctionKeyID.space, FunctionKeyID.return, ",", ".", "/"])
        XCTAssertEqual(labels(numbers[3]).first, "返回")

        let symbols = KeyboardLayout.rows(page: .symbols, language: .chinese)
        XCTAssertEqual(ids(symbols[0]), Array("~`|•√π÷×*§").map(String.init))
        XCTAssertEqual(ids(symbols[1]), Array("£¢€¥^°=「」").map(String.init))
        XCTAssertEqual(ids(symbols[2]).dropFirst().dropLast(), Array("%‘’™✓［］").map(String.init))
        XCTAssertEqual(ids(symbols[3]), [FunctionKeyID.letters, FunctionKeyID.nextKeyboard,
                                         FunctionKeyID.space, FunctionKeyID.return, "<", ">", "\\"])
        XCTAssertEqual(labels(symbols[3]).first, "返回")
    }

    func testLetterLabelsFollowShiftAndNonLettersKeepTheirCharacter() {
        for language in InputLanguage.allCases {
            for shift in [ShiftState.off, .oneShot, .locked] {
                let rows = KeyboardLayout.rows(page: .letters, shift: shift, language: language)
                for row in rows {
                    for key in row where key.id.count == 1 {
                        guard let scalar = key.id.unicodeScalars.first, scalar.value >= 97, scalar.value <= 122 else {
                            XCTAssertEqual(key.label, key.id)
                            continue
                        }
                        XCTAssertEqual(key.id, key.id.lowercased(), "字母键 id 恒小写")
                        XCTAssertEqual(key.label, shift == .off ? key.id : key.id.uppercased())
                    }
                }
                XCTAssertEqual(rows[2].first?.label, shift == .locked ? "⇪" : "⇧")

                let chineseComposing = KeyboardLayout.rows(page: .letters, shift: shift,
                                                           language: .chinese, composing: true)
                XCTAssertEqual(chineseComposing[2].first?.id, "'")
                XCTAssertEqual(chineseComposing[2].first?.label, "分词")
                XCTAssertEqual(chineseComposing[0][0].label, shift == .off ? "q" : "Q")
            }
        }
        for shift in [ShiftState.oneShot, .locked] {
            let symbols = KeyboardLayout.rows(page: .symbols, shift: shift, language: .english)
            XCTAssertEqual(ids(symbols[0]), Array("~`|•√π÷×§∆").map(String.init))
            XCTAssertEqual(labels(symbols[0]), ids(symbols[0]), "π 等符号键面不随 Shift 大写")
        }
    }

    func testSlotIdsAndEssentialKeysAcrossLanguagesAndPages() {
        let functionIDs: Set<String> = [
            FunctionKeyID.shift, FunctionKeyID.delete, FunctionKeyID.space, FunctionKeyID.return,
            FunctionKeyID.numbers, FunctionKeyID.letters, FunctionKeyID.symbols, FunctionKeyID.nextKeyboard,
            FunctionKeyID.settings, FunctionKeyID.language,
        ]
        for language in InputLanguage.allCases {
            for page in KeyboardPage.allCases {
                let rows = KeyboardLayout.rows(page: page, language: language)
                let expectedCounts = page == .letters ? [10, 9, 9, 6] : [10, 9, 9, 7]
                XCTAssertEqual(rows.map(\.count), expectedCounts, "\(language) \(page)")
                XCTAssertEqual(rows[2].last?.id, FunctionKeyID.delete)
                XCTAssertEqual(rows[3][1].id, FunctionKeyID.nextKeyboard)
                XCTAssertEqual(rows[3][2].id, FunctionKeyID.space)
                XCTAssertEqual(rows[3][3].id, FunctionKeyID.return)
                let ids = rows.flatMap { $0.map(\.id) }
                for key in rows.flatMap({ $0 }) {
                    XCTAssertTrue(key.id.count == 1 || functionIDs.contains(key.id),
                                  "页面 \(page) 的键 ID 不符合契约: \(key.id)")
                }
                XCTAssertTrue(ids.contains(FunctionKeyID.delete))
                XCTAssertTrue(ids.contains(FunctionKeyID.space))
                XCTAssertTrue(ids.contains(FunctionKeyID.return))
                if page == .letters {
                    XCTAssertTrue(ids.contains(FunctionKeyID.numbers))
                    XCTAssertTrue(ids.contains(FunctionKeyID.shift) || language == .chinese)
                } else {
                    XCTAssertTrue(ids.contains(FunctionKeyID.letters))
                    XCTAssertTrue(ids.contains(page == .numbers ? FunctionKeyID.symbols : FunctionKeyID.numbers))
                    XCTAssertTrue(ids.contains(page == .numbers ? "/" : "\\"))
                }
            }
        }
    }

    func testHoldSymbolsEnglishAndChinese() {
        let en = KeyboardLayout.holdSymbols(language: .english)
        XCTAssertEqual(en.count, 26)
        let expectedEN = [
            "q": "1", "w": "2", "e": "3", "r": "4", "t": "5", "y": "6", "u": "7", "i": "8", "o": "9", "p": "0",
            "a": "@", "s": "#", "d": "$", "f": "_", "g": "&", "h": "-", "j": "+", "k": "(", "l": ")",
            "z": "*", "x": "\"", "c": "'", "v": ":", "b": ";", "n": "!", "m": "?",
        ]
        XCTAssertEqual(en, expectedEN)

        let zh = KeyboardLayout.holdSymbols(language: .chinese)
        XCTAssertEqual(zh.count, 32)
        for (key, value) in expectedEN where !["k", "l", "z", "x", "c", "v", "b", "n", "m"].contains(key) {
            XCTAssertEqual(zh[key], value)
        }
        let zhOverrides = ["k": "（", "l": "）", "z": "、", "x": "“", "c": "”", "v": "：", "b": "；", "n": "！", "m": "？"]
        for (key, value) in zhOverrides { XCTAssertEqual(zh[key], value) }
        let extras = ["。": "…", "_": "—", "<": "《", ">": "》", "［": "【", "］": "】"]
        for (key, value) in extras { XCTAssertEqual(zh[key], value) }
    }

    func testPrintableIDsCoverAllSingleCharactersHoldsAndApostrophe() {
        for language in InputLanguage.allCases {
            for page in KeyboardPage.allCases {
                for shift in [ShiftState.off, .oneShot, .locked] {
                    for key in KeyboardLayout.rows(page: page, shift: shift, language: language,
                                                   composing: true).flatMap({ $0 }) where key.id.count == 1 {
                        XCTAssertTrue(KeyboardLayout.printableIDs.contains(key.id), "缺少可输出 id \(key.id)")
                    }
                }
            }
            for value in KeyboardLayout.holdSymbols(language: language).values {
                XCTAssertTrue(KeyboardLayout.printableIDs.contains(value), "缺少长按输出 \(value)")
            }
        }
        XCTAssertTrue(KeyboardLayout.printableIDs.contains("'"))
        for labelOnly in ["分词", "ABC", "返回", "not-a-key"] {
            XCTAssertFalse(KeyboardLayout.printableIDs.contains(labelOnly))
        }
    }

    func testShiftEngineRulesAndRows() {
        let engine = KeyboardInputEngine()
        XCTAssertEqual(engine.rows(language: .english, composing: false).map { $0.map(\.id) },
                       KeyboardLayout.rows(page: .letters, language: .english).map { $0.map(\.id) })

        _ = engine.handleKey(FunctionKeyID.shift, at: 0)
        XCTAssertEqual(engine.shift, .oneShot)
        let oneShot = engine.rows(language: .english, composing: false)
        XCTAssertEqual(oneShot[0][0].label, "Q")
        XCTAssertEqual(oneShot[2].first?.label, "⇧")

        let nonLetter = engine.handleKey("π", at: 0.05)
        XCTAssertEqual(nonLetter.insertedText, "π")
        XCTAssertEqual(engine.shift, .oneShot, "π 不是 ASCII a-z，不消耗一次性 Shift")
        let comma = engine.handleKey(",", at: 0.06)
        XCTAssertEqual(comma.insertedText, ",")
        XCTAssertEqual(engine.shift, .oneShot, "非字母不取消一次性 Shift")

        let upper = engine.handleKey("a", at: 0.2)
        XCTAssertEqual(upper.insertedText, "A")
        XCTAssertEqual(engine.shift, .off)
        XCTAssertEqual(engine.rows(language: .english, composing: false)[0][0].label, "q")

        _ = engine.handleKey(FunctionKeyID.shift, at: 1.0)
        _ = engine.handleKey(FunctionKeyID.shift, at: 1.1)
        XCTAssertEqual(engine.shift, .locked)
        let locked = engine.rows(language: .english, composing: false)
        XCTAssertEqual(locked[2].first?.label, "⇪")
        XCTAssertEqual(locked[0][0].label, "Q")
        XCTAssertEqual(locked[0][0].id, "q")

        let zhComposing = engine.rows(language: .chinese, composing: true)
        XCTAssertEqual(zhComposing[2].first?.id, "'")
        XCTAssertEqual(zhComposing[2].first?.label, "分词")

        _ = engine.handleKey(FunctionKeyID.numbers, at: 2.0)
        XCTAssertEqual(engine.page, .numbers)
        XCTAssertEqual(engine.rows(language: .chinese, composing: false).map { $0.map(\.id) },
                       KeyboardLayout.rows(page: .numbers, language: .chinese).map { $0.map(\.id) })
    }

    func testEveryKeyIsHandleable() {
        let engine = KeyboardInputEngine()
        for language in InputLanguage.allCases {
            for page in KeyboardPage.allCases {
                for row in KeyboardLayout.rows(page: page, language: language) {
                    for key in row {
                        _ = engine.handleKey(key.id, at: 1)
                        engine.reset()
                    }
                }
            }
        }
    }
}
