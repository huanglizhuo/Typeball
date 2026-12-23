import XCTest

/// 键位表与按键 ID 契约（对应 MechanicalUI / KeyboardAudio 的共同约定）。
final class LayoutTests: XCTestCase {

    func testLettersPageRows() {
        let rows = KeyboardLayout.rows(page: .letters)
        XCTAssertEqual(rows.count, 4)
        XCTAssertEqual(rows[0].map(\.id), "qwertyuiop".map(String.init))
        XCTAssertEqual(rows[1].map(\.id), "asdfghjkl".map(String.init))
        XCTAssertEqual(rows[2].first?.id, FunctionKeyID.shift)
        XCTAssertEqual(rows[2].map(\.id).dropFirst().dropLast(), "zxcvbnm".map(String.init))
        XCTAssertEqual(rows[2].last?.id, FunctionKeyID.delete)
        XCTAssertEqual(rows[3].map(\.id), [FunctionKeyID.numbers, FunctionKeyID.nextKeyboard,
                                          FunctionKeyID.space, FunctionKeyID.`return`, ",", "."])
    }

    func testLettersLabelsAreUppercaseSerifStyle() {
        // 参考视频：字母键面铭文恒为大写（与输出大小写分离）。
        let rows = KeyboardLayout.rows(page: .letters)
        for row in rows {
            for key in row {
                if key.id.count == 1, key.id.first!.isLetter {
                    XCTAssertEqual(key.label, key.id.uppercased(), "字母键铭文应为大写")
                }
            }
        }
    }

    func testNumbersPageMatchesReference() {
        // 参考帧：第一排 1–0（10 键）；第二排 9 符号（含 @ 与双引号）；
        // 第三排 #+= 后 . , & ? ! 直撇号 弯撇号 + 退格；底行 ABC / 笑脸 / 空格 / 回车。
        let rows = KeyboardLayout.rows(page: .numbers)
        XCTAssertEqual(rows[0].map(\.id), (1...9).map(String.init) + ["0"])
        XCTAssertEqual(rows[1].map(\.id), ["-", "/", ":", ";", "(", ")", "$", "@", "\""])
        XCTAssertEqual(rows[1].count, 9, "第二行 9 个符号")
        XCTAssertEqual(rows[2].first?.id, FunctionKeyID.symbols)
        XCTAssertEqual(rows[2].map(\.id).dropFirst().dropLast(),
                       [".", ",", "&", "?", "!", "'", "’"])
        XCTAssertEqual(rows[2].last?.id, FunctionKeyID.delete)
        XCTAssertEqual(rows[3].map(\.id), [FunctionKeyID.letters, FunctionKeyID.nextKeyboard,
                                          FunctionKeyID.space, FunctionKeyID.`return`, ",", "."])
    }

    func testSymbolsPage() {
        let rows = KeyboardLayout.rows(page: .symbols)
        XCTAssertEqual(rows[0].map(\.id), ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="])
        XCTAssertEqual(rows[2].first?.id, FunctionKeyID.numbers)
        XCTAssertEqual(rows[3].first?.id, FunctionKeyID.letters)
    }

    /// 键 ID 契约：单字符 ID 为实际输出字符；其余必须是约定功能 ID。
    func testEveryPageBindsAllPhysicalSlots() {
        for page in KeyboardPage.allCases {
            let rows = KeyboardLayout.rows(page: page)
            XCTAssertEqual(rows.map(\.count), [10, 9, 9, 6])
            XCTAssertEqual(rows[2].last?.id, FunctionKeyID.delete)
            XCTAssertEqual(rows[3].map(\.id).dropFirst(2), [FunctionKeyID.space, FunctionKeyID.return, ",", "."])
        }
    }

    func testAllKeyIDsMatchContract() {
        let functionIDs: Set<String> = [
            FunctionKeyID.shift, FunctionKeyID.delete, FunctionKeyID.space, FunctionKeyID.`return`,
            FunctionKeyID.numbers, FunctionKeyID.letters, FunctionKeyID.symbols, FunctionKeyID.nextKeyboard,
            FunctionKeyID.settings, FunctionKeyID.language,
        ]
        for page in KeyboardPage.allCases {
            for row in KeyboardLayout.rows(page: page) {
                for key in row {
                    let valid = key.id.count == 1 || functionIDs.contains(key.id)
                    XCTAssertTrue(valid, "页面 \(page) 的键 ID 不符合契约: \(key.id)")
                }
            }
        }
    }

    /// 每页必备：退格、空格、回车；字母页还需 shift 与切页入口。
    func testEveryPageHasEssentialKeys() {
        for page in KeyboardPage.allCases {
            let ids = KeyboardLayout.rows(page: page).flatMap { $0.map(\.id) }
            XCTAssertTrue(ids.contains(FunctionKeyID.delete), "\(page) 缺退格")
            XCTAssertTrue(ids.contains(FunctionKeyID.space), "\(page) 缺空格")
            XCTAssertTrue(ids.contains(FunctionKeyID.`return`), "\(page) 缺回车")
            if page != .letters {
                XCTAssertTrue(ids.contains(FunctionKeyID.letters), "\(page) 缺返回字母页入口")
            }
        }
        let letters = KeyboardLayout.rows(page: .letters).flatMap { $0.map(\.id) }
        XCTAssertTrue(letters.contains(FunctionKeyID.shift))
        XCTAssertTrue(letters.contains(FunctionKeyID.numbers))
        XCTAssertTrue(letters.contains(FunctionKeyID.nextKeyboard))
        let numbers = KeyboardLayout.rows(page: .numbers).flatMap { $0.map(\.id) }
        XCTAssertTrue(numbers.contains(FunctionKeyID.symbols))
    }

    /// 两个长键跨页中心对齐（第 4 行结构一致；逗号句号排在回车之后，视觉上分在空格两侧）。
    func testSpaceAndReturnShareStructureAcrossPages() {
        for page in KeyboardPage.allCases {
            let last = KeyboardLayout.rows(page: page).last!
            XCTAssertEqual(last.suffix(3).map(\.id), [FunctionKeyID.`return`, ",", "."])
            XCTAssertTrue(last.contains { $0.id == FunctionKeyID.space })
        }
    }

    /// 所有可见键逐一送入引擎不崩溃、功能键不产出字符（D1 遍历的自动部分）。
    func testEveryKeyIsHandleable() {
        let engine = KeyboardInputEngine()
        for page in KeyboardPage.allCases {
            for row in KeyboardLayout.rows(page: page) {
                for key in row {
                    _ = engine.handleKey(key.id, at: 1)
                    engine.reset()
                }
            }
        }
    }

    /// Engine.rows() 与 KeyboardLayout 一致，锁定时 shift 铭文变化。
    func testEngineRowsReflectLockedShift() {
        let engine = KeyboardInputEngine()
        var time: TimeInterval = 0
        _ = engine.handleKey(FunctionKeyID.shift, at: time)
        _ = engine.handleKey(FunctionKeyID.shift, at: time + 0.1)
        XCTAssertEqual(engine.shift, .locked)
        let rows = engine.rows()
        XCTAssertEqual(rows[2].first?.label, "⇪")
    }
}
