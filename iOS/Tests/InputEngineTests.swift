import XCTest

/// 输入引擎自动验证：A2（输入通路）、D1（两行样文）、D2（状态与删除）、D4（速打序列）。
final class InputEngineTests: XCTestCase {

    // MARK: - A2 输入通路（T、空格、T、退格、T → 两个预设字母，重置后重复 3 次）

    /// 预设输出大小写：宿主开启句首自动大写（备忘录默认）时首字母为大写 → “T t”。
    func testA2InputPathSequenceWithSentenceAutocap() {
        for _ in 0..<3 {
            let buffer = TextBuffer()
            buffer.autocapitalizationType = .sentences
            let engine = KeyboardInputEngine()
            var time: TimeInterval = 0
            TypingSimulator.type(["t", "space", "t", "delete", "t"], into: buffer, engine: engine, time: &time)
            XCTAssertEqual(buffer.text, "T t", "A2 预设（句首自动大写）：两个字母、中间恰好一个空格、退格只删末字")
        }
    }

    /// 固定测试框（关闭自动大写）时预设为小写 → “t t”。
    func testA2InputPathSequenceWithoutAutocap() {
        for _ in 0..<3 {
            let buffer = TextBuffer()
            buffer.autocapitalizationType = .none
            let engine = KeyboardInputEngine()
            var time: TimeInterval = 0
            TypingSimulator.type(["t", "space", "t", "delete", "t"], into: buffer, engine: engine, time: &time)
            XCTAssertEqual(buffer.text, "t t", "A2 预设（无自动大写）：两个 t、一个空格")
        }
    }

    // MARK: - D1 两行样文

    /// 第一行 `A typewriter in my pocket.` 第二行 `It's 10:42!`
    /// 句号在数字页，撇号在数字页；按真实键位（含切页）输入。
    func testD1TwoSampleLines() {
        let line1: [String] = ["a", "space",
                               "t", "y", "p", "e", "w", "r", "i", "t", "e", "r", "space",
                               "i", "n", "space",
                               "m", "y", "space",
                               "p", "o", "c", "k", "e", "t",
                               "numbers", ".", "letters", "return"]
        let line2: [String] = ["i", "t",
                               "numbers", "'",
                               "letters", "s", "space",
                               "numbers", "1", "0", ":", "4", "2", "!"]
        let typed = TypingSimulator.type(line1 + line2)
        XCTAssertEqual(typed, "A typewriter in my pocket.\nIt's 10:42!", "D1：两行样文逐字符一致")
    }

    func testInputModeSwitchAndUnsupportedKeysDoNotInsertText() {
        let engine = KeyboardInputEngine()
        for key in [FunctionKeyID.nextKeyboard, "emoji", "😀"] {
            XCTAssertNil(engine.handleKey(key).insertedText)
            XCTAssertEqual(engine.page, .letters)
        }
    }

    // MARK: - D2 状态与删除

    func testD2SingleShiftAffectsOnlyNextLetter() {
        // 不自动大写，只看手动 Shift（句首亮着时再按是取消）。
        let typed = TypingSimulator.type(["shift", "h", "e", "l", "l", "o"], autocapitalization: .none)
        XCTAssertEqual(typed, "Hello")
    }

    func testD2DoubleTapShiftLocks() {
        let engine = KeyboardInputEngine()
        var time: TimeInterval = 0
        _ = engine.handleKey("shift", at: time)
        _ = engine.handleKey("shift", at: time + 0.2)
        XCTAssertEqual(engine.shift, .locked, "双击（间隔 0.2s < 0.4s）进入锁定")
        let event = engine.handleKey("e", at: time + 0.25)
        XCTAssertEqual(event.insertedText, "E", "锁定后字母大写")
        XCTAssertEqual(engine.shift, .locked, "锁定不被字母消耗")
    }

    func testD2LockedShiftPersistsUntilUnlock() {
        let buffer = TextBuffer()
        let engine = KeyboardInputEngine()
        var time: TimeInterval = 0
        TypingSimulator.type(["shift", "shift", "h", "e"], into: buffer, engine: engine, time: &time, interval: 0.15)
        XCTAssertEqual(buffer.text, "HE", "锁定后连续字母都大写")
        TypingSimulator.type(["l", "l", "o"], into: buffer, engine: engine, time: &time, interval: 0.15)
        XCTAssertEqual(buffer.text, "HELLO", "锁定持续到解锁")
        // 解锁
        _ = engine.handleKey("shift", at: time + 0.5)
        XCTAssertEqual(engine.shift, .off)
        TypingSimulator.type(["h"], into: buffer, engine: engine, time: &time, interval: 0.5)
        XCTAssertEqual(buffer.text, "HELLOh", "解锁后字母恢复小写")
    }

    func testD2SlowShiftLetterShiftLetter() {
        // 两次独立的一次性 shift（中间被字母隔开）：各影响下一个字母。
        let typed = TypingSimulator.type(["shift", "h", "shift", "e"], autocapitalization: .none)
        XCTAssertEqual(typed, "HE")
    }

    func testD2AutoCapitalizeAtSentenceStart() {
        let buffer = TextBuffer()
        buffer.text = "Hello. "
        let typed = TypingSimulator.typeIntoExisting(buffer: buffer, keys: ["w", "o", "r", "l", "d", "space"])
        XCTAssertEqual(typed, "Hello. World ", "句首自动大写（宿主 autocapitalizationType 为 sentences）")
    }

    func testD2AutoCapitalizeRespectsNone() {
        let buffer = TextBuffer()
        buffer.text = "Hello. "
        buffer.autocapitalizationType = .none
        let typed = TypingSimulator.typeIntoExisting(buffer: buffer, keys: ["w"])
        XCTAssertEqual(typed, "Hello. w", "宿主关闭自动大写时不干预")
    }

    func testD2PageCycling() {
        let buffer = TextBuffer()
        let engine = KeyboardInputEngine()
        var time: TimeInterval = 0
        // 依次切换 123 → #+= → 123 → ABC。
        TypingSimulator.type(["numbers", "1", "2", "3",
                              "symbols", "[", "]",
                              "numbers", "4",
                              "letters", "a", "b", "c"],
                             into: buffer, engine: engine, time: &time)
        XCTAssertEqual(buffer.text, "123[]4abc", "D2：各页可去可回，字符与页面一致")
        XCTAssertEqual(engine.page, .letters)
    }

    func testD2SingleDeleteAndLongPressRepeat() {
        let buffer = TextBuffer()
        buffer.autocapitalizationType = .none  // D2 在固定测试框（关闭自动大写）中测试
        let engine = KeyboardInputEngine()
        var time: TimeInterval = 0
        TypingSimulator.type(["a", "b", "c"], into: buffer, engine: engine, time: &time)
        // 单删一次 → "ab"
        TypingSimulator.type(["delete"], into: buffer, engine: engine, time: &time)
        XCTAssertEqual(buffer.text, "ab", "D2：单次退格得 ab")
        // 长按连删（视图驱动 onDeleteRepeat）：引擎对每个事件恰好删一个。
        XCTAssertEqual(engine.handleDeleteRepeat(at: time), 1)
        buffer.deleteBackward()
        XCTAssertEqual(buffer.text, "a")
        // 松手（视图可能再提交一次 delete）：删到空。
        TypingSimulator.type(["delete"], into: buffer, engine: engine, time: &time)
        XCTAssertEqual(buffer.text, "", "D2：长按删至空")
        // 松手后输入 x 保留
        TypingSimulator.type(["x"], into: buffer, engine: engine, time: &time)
        XCTAssertEqual(buffer.text, "x", "D2：连删后输入 x 保留")
    }

    /// 松手后紧接着的普通退格不被误吞（删除事件语义与视图职责一致：每个事件删一个）。
    func testNormalDeleteRightAfterRepeatStillWorks() {
        let buffer = TextBuffer()
        buffer.autocapitalizationType = .none
        let engine = KeyboardInputEngine()
        var time: TimeInterval = 0
        TypingSimulator.type(["a", "b"], into: buffer, engine: engine, time: &time)
        _ = engine.handleDeleteRepeat(at: time)   // 长按期间连删 1 次 → "a"
        buffer.deleteBackward()
        XCTAssertEqual(buffer.text, "a")
        // 松手后 0.05s 内的普通退格：正常删除。
        TypingSimulator.type(["delete"], into: buffer, engine: engine, time: &time, interval: 0.05)
        XCTAssertEqual(buffer.text, "", "松手后紧跟的普通退格必须生效")
    }

    /// 切页会复位 shift（一次性与锁定都不跨页保留）。
    func testShiftResetsOnPageChange() {
        let buffer = TextBuffer()
        buffer.autocapitalizationType = .none
        let engine = KeyboardInputEngine()
        var time: TimeInterval = 0
        TypingSimulator.type(["shift", "shift", "numbers"], into: buffer, engine: engine, time: &time, interval: 0.15)
        XCTAssertEqual(engine.shift, .off, "切页后锁定复位")
        TypingSimulator.type(["letters", "a"], into: buffer, engine: engine, time: &time)
        XCTAssertEqual(buffer.text, "a")
    }

    // MARK: - D4 吞吐（可自动验证部分：240 字符序列逐字符一致）

    func testD4ReplaySequenceType60Times() {
        let buffer = TextBuffer()
        buffer.autocapitalizationType = .none  // 关闭自动大写按固定序列比对
        let engine = KeyboardInputEngine()
        var time: TimeInterval = 0
        let burst: [String] = ["t", "y", "p", "e"]
        for _ in 0..<60 {
            TypingSimulator.type(burst, into: buffer, engine: engine, time: &time, interval: 0.05)
        }
        let expected = String(repeating: "type", count: 60)
        XCTAssertEqual(buffer.text.count, 240)
        XCTAssertEqual(buffer.text, expected, "D4：240 字符速打无漏字、无重复、无乱序")
    }

    /// 快速重按同一键（0.05s 间隔）：顺序提交、数量精确。
    func testRapidSameKeyRepeatsExactly() {
        let buffer = TextBuffer()
        buffer.autocapitalizationType = .none
        let engine = KeyboardInputEngine()
        var time: TimeInterval = 0
        for _ in 0..<50 {
            TypingSimulator.type(["t"], into: buffer, engine: engine, time: &time, interval: 0.05)
        }
        XCTAssertEqual(buffer.text, String(repeating: "t", count: 50))
    }

    /// 回车、空格在符号页也可用（各页行为一致）。
    func testSpaceAndReturnWorkOnAllPages() {
        let buffer = TextBuffer()
        let engine = KeyboardInputEngine()
        var time: TimeInterval = 0
        TypingSimulator.type(["symbols", "space", "return", "letters"], into: buffer, engine: engine, time: &time)
        XCTAssertEqual(buffer.text, " \n")
    }

    func testPrintableIdsAndNonAsciiUnderShift() {
        let engine = KeyboardInputEngine()
        for key in ["'", "…", "—", "《", "》", "【", "】", "，", "。"] {
            XCTAssertEqual(engine.handleKey(key).insertedText, key, key)
        }
        XCTAssertNil(engine.handleKey("·").insertedText, "旧间隔号不再可输出")

        _ = engine.handleKey("symbols")
        XCTAssertEqual(engine.handleKey("π").insertedText, "π")
        _ = engine.handleKey("letters")
        _ = engine.handleKey("shift", at: 10)
        XCTAssertEqual(engine.shift, .oneShot)
        let pi = engine.handleKey("π", at: 10.1)
        XCTAssertEqual(pi.insertedText, "π")
        XCTAssertFalse(pi.shiftChanged)
        XCTAssertEqual(engine.shift, .oneShot, "π 不是 ASCII 字母，不消耗一次性 Shift")

        let a = engine.handleKey("a", at: 10.2)
        XCTAssertEqual(a.insertedText, "A")
        XCTAssertTrue(a.shiftChanged)
        XCTAssertEqual(engine.shift, .off)

        _ = engine.handleKey("shift", at: 11)
        XCTAssertEqual(engine.shift, .oneShot)
        let page = engine.handleKey("numbers", at: 11.1)
        XCTAssertTrue(page.pageChanged)
        XCTAssertTrue(page.shiftChanged)
        XCTAssertEqual(engine.shift, .off)
    }
}

private extension TypingSimulator {
    /// 在已有文本的缓冲上继续输入（模拟句首自动大写等场景）。
    static func typeIntoExisting(buffer: TextBuffer, keys: [String]) -> String {
        var time: TimeInterval = 100
        let engine = KeyboardInputEngine()
        TypingSimulator.type(keys, into: buffer, engine: engine, time: &time)
        return buffer.text
    }
}
