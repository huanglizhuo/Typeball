import XCTest

/// librime 是进程级单例，所有用例共用一个引擎与一个临时用户词典。
final class PinyinEngineTests: XCTestCase {

    private static let engine: PinyinEngine? = {
        guard let data = Bundle(for: PinyinEngineTests.self).url(forResource: "pinyin-data", withExtension: nil)
        else { return nil }
        let user = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return PinyinEngine(dataDirectory: data, userDirectory: user)
    }()
    private var engine: PinyinEngine!

    override func setUpWithError() throws {
        engine = try XCTUnwrap(Self.engine)
        engine.reset()
    }

    private func type(_ text: String) { for character in text { XCTAssertTrue(engine.type(character)) } }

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
        XCTAssertEqual(engine.commitFirst(), "vvv")
        XCTAssertFalse(engine.isComposing)
    }

    func testPunctuation() {
        XCTAssertEqual(ChinesePunctuation.convert(",", after: "你好"), "，")
        XCTAssertEqual(ChinesePunctuation.convert(".", after: "3"), ".")
        XCTAssertEqual(ChinesePunctuation.convert("\"", after: "他说"), "“")
        XCTAssertEqual(ChinesePunctuation.convert("\"", after: "他说“好"), "”")
        XCTAssertEqual(ChinesePunctuation.convert("@", after: ""), "@")
    }
}
