import XCTest

/// R27：两种语言的文案齐全，界面代码里不留下没有走本地化的中文。
final class LocalizationTests: XCTestCase {
    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    private func catalog() throws -> [String: [String: String]] {
        let data = try Data(contentsOf: root.appendingPathComponent("Shared/Resources/Localizable.xcstrings"))
        let file = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try XCTUnwrap(file["strings"] as? [String: [String: Any]]).mapValues { entry in
            (entry["localizations"] as? [String: [String: [String: String]]] ?? [:])
                .compactMapValues { $0["stringUnit"]?["value"] }
        }
    }

    /// 格式参数按类型比较；位置写法 %1$lld 与 %lld 视作相同。
    private func arguments(_ text: String) -> [String] {
        let pattern = try! NSRegularExpression(pattern: "%(?:\\d+\\$)?(lld|@|d|f)")
        return pattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .map { String(text[Range($0.range(at: 1), in: text)!]) }.sorted()
    }

    func testEveryTextExistsInBothLanguages() throws {
        let strings = try catalog()
        XCTAssertGreaterThan(strings.count, 100)
        for (key, values) in strings {
            for language in ["en", "zh-Hans", "zh-Hant"] {
                let value = values[language] ?? ""
                XCTAssertFalse(value.isEmpty, "\(language) 缺：\(key)")
                XCTAssertEqual(arguments(value), arguments(key), "\(language)：\(key)")
            }
            XCTAssertEqual(values["zh-Hans"], key, "现有中文不变")
            XCTAssertEqual(values["zh-Hant"], key, "任何中文都显示简体")
        }
    }

    /// 允许保留的中文字面量及原因。
    private let allowed = [
        "label: \"切换键盘\"": "键位数据（进共享向量），界面上画的是地球图标，读屏名另取本地化文案",
        "label: \"英\"": "取不到键名时的占位，画的是地球图标",
        "\"你好，世界。\\n打字机装在\\n口袋里。\"": "试打示例跟随打字语言",
        "text.contains(\"你好\") ? \"你好\"": "识别用户打出的内容",
        "\"返回\"": "中文 Gboard 键面铭文，非界面文案",
        "\"分词\"": "中文分词键铭文，仅中文键盘显示",
        "\"重输\"": "九宫格“重输”键铭文，仅中文键盘显示",
        "\"符\"": "九宫格符号键铭文，仅中文键盘显示",
    ]

    func testNoChineseLiteralIsLeftInInterfaceCode() throws {
        let keys = Set(try catalog().keys.map(shape))
        let literal = try NSRegularExpression(pattern: "\"((?:[^\"\\\\]|\\\\.)*)\"")
        var used = Set<String>()
        for folder in ["Shared/Core", "Shared/UI", "MechanicalUI", "Typeball", "KeyboardExtension"] {
            let directory = root.appendingPathComponent(folder)
            for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) where name.hasSuffix(".swift") {
                let source = try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
                for line in source.components(separatedBy: "\n") where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                    for match in literal.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
                        let text = String(line[Range(match.range(at: 1), in: line)!])
                        guard text.unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) }) else { continue }
                        if line[..<Range(match.range, in: line)!.lowerBound].hasSuffix("String(localized: ") {
                            XCTAssertTrue(keys.contains(shape(text.replacingOccurrences(of: "\\n", with: "\n"))),
                                          "\(name) 的文案不在表里：\(text)")
                        } else if let reason = allowed.keys.first(where: line.contains) {
                            used.insert(reason)
                        } else {
                            XCTFail("\(name) 有未本地化的中文：\(text)")
                        }
                    }
                }
            }
        }
        XCTAssertEqual(used, Set(allowed.keys), "名单里有多余项")
    }

    /// 把插值和格式参数都抹成同一个记号。
    private func shape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\\\\\((?:[^()]|\\((?:[^()]|\\([^()]*\\))*\\))*\\)|%(?:\\d+\\$)?(?:lld|@|d|f)",
                                  with: "§", options: .regularExpression)
    }
}
