import XCTest

/// 句首/词首自动大写判定的边界（TypistKeyboardController 每键前计算）。
final class AutoCapitalizeTests: XCTestCase {

    func testSentenceRules() {
        XCTAssertTrue(AutoCapitalize.shouldCapitalize(contextBefore: "", type: .sentences), "文档开头大写")
        XCTAssertTrue(AutoCapitalize.shouldCapitalize(contextBefore: "Hello. ", type: .sentences), "句号后大写")
        XCTAssertTrue(AutoCapitalize.shouldCapitalize(contextBefore: "Wow! ", type: .sentences))
        XCTAssertTrue(AutoCapitalize.shouldCapitalize(contextBefore: "Really?\n", type: .sentences), "问号与换行后大写")
        XCTAssertTrue(AutoCapitalize.shouldCapitalize(contextBefore: "line one\n", type: .sentences), "换行后大写")
        XCTAssertFalse(AutoCapitalize.shouldCapitalize(contextBefore: "Hello wor", type: .sentences), "词中不大写")
        XCTAssertFalse(AutoCapitalize.shouldCapitalize(contextBefore: "Hello ", type: .sentences), "普通空格后不大写")
        XCTAssertFalse(AutoCapitalize.shouldCapitalize(contextBefore: nil, type: .sentences), "宿主不给上下文时不大写（宁缺勿误）")
    }

    func testWordsRules() {
        XCTAssertTrue(AutoCapitalize.shouldCapitalize(contextBefore: "", type: .words))
        XCTAssertTrue(AutoCapitalize.shouldCapitalize(contextBefore: "hello ", type: .words), "词模式：空格后大写")
        XCTAssertFalse(AutoCapitalize.shouldCapitalize(contextBefore: "hel", type: .words))
    }

    func testNoneAndAllCharacters() {
        XCTAssertFalse(AutoCapitalize.shouldCapitalize(contextBefore: "Hello. ", type: .none))
        XCTAssertTrue(AutoCapitalize.shouldCapitalize(contextBefore: "mid word ", type: .allCharacters))
    }

    /// 全空白上下文（如刚按过换行）视作新句首。
    func testWhitespaceOnlyContext() {
        XCTAssertTrue(AutoCapitalize.shouldCapitalize(contextBefore: "   ", type: .sentences))
    }
}
