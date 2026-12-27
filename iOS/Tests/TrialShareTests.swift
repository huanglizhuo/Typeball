import UIKit
import XCTest

@MainActor
final class TrialShareTests: XCTestCase {
    func testReplayKeysForChinese() {
        XCTAssertEqual(trialReplayKey("中"), "z")
        XCTAssertEqual(trialReplayKey("文"), "w")
        XCTAssertEqual(trialReplayKey("女"), "n")
        for polyphone: Character in ["行", "长", "乐", "重"] {
            let key = trialReplayKey(polyphone)
            XCTAssertTrue(key.count == 1 && ("a"..."z").contains(key), "\(polyphone) → \(key)")
        }
    }

    func testReplayKeysUndoChinesePunctuation() {
        var marks = 0
        for row in KeyboardPage.allCases.flatMap({ KeyboardLayout.rows(page: $0) }) {
            for (id, _) in row where id.count == 1 {
                // Both directions of the paired quotes.
                for context in [nil, "“‘"] {
                    let printed = ChinesePunctuation.convert(id, after: context)
                    guard printed != id else { continue }
                    // 省略号、破折号一次打两个字，回放时逐字敲同一个键。
                    let key = trialReplayKey(printed.first!)
                    XCTAssertTrue(KeyboardLayout.printableIDs.contains(key), "\(printed) → \(key)")
                    XCTAssertEqual(ChinesePunctuation.convert(key, after: context), printed)
                    marks += 1
                }
            }
        }
        XCTAssertGreaterThan(marks, 20)
    }

    func testReplayKeysOtherwiseAsBefore() {
        XCTAssertEqual(trialReplayKey("\n"), FunctionKeyID.return)
        XCTAssertEqual(trialReplayKey("\r\n"), FunctionKeyID.return)
        XCTAssertEqual(trialReplayKey(" "), FunctionKeyID.space)
        for character in "abcXYZ019.,?!'\"-/:;()$@&é€😀👨‍👩‍👧　" {
            XCTAssertEqual(trialReplayKey(character), String(character).lowercased())
        }
        XCTAssertEqual(trialReplayKey("‘"), "'")
        XCTAssertEqual(trialReplayKey("’"), "'")
    }

    func testShareScaleLimits() {
        let limit = TrialPaperView.sharePixelLimit
        XCTAssertEqual(TrialPaperView.shareScale(size: CGSize(width: 367, height: 500), screenScale: 3), 3)
        let long = CGSize(width: 367, height: 8000)
        let reduced = TrialPaperView.shareScale(size: long, screenScale: 3)!
        XCTAssertTrue(reduced >= 1 && reduced < 3)
        XCTAssertLessThanOrEqual(long.height * reduced, TrialPaperView.shareSideLimit + 1)
        XCTAssertLessThanOrEqual(long.width * long.height * reduced * reduced, limit + 1)
        XCTAssertNotNil(TrialPaperView.shareScale(size: CGSize(width: 367, height: 16_384), screenScale: 3))
        XCTAssertNil(TrialPaperView.shareScale(size: CGSize(width: 367, height: 16_385), screenScale: 3))
        // A wide sheet runs out of pixels before it runs out of height.
        XCTAssertNotNil(TrialPaperView.shareScale(size: CGSize(width: 1000, height: 16_000), screenScale: 2))
        XCTAssertNil(TrialPaperView.shareScale(size: CGSize(width: 1000, height: 16_001), screenScale: 2))
    }

    private let mixed = (1...40).map {
        "\($0). The quick brown fox jumps over the lazy dog, 打字机在纸上敲出中文：“你好”，世界。😀"
    }.joined(separator: "\n") + "\nwell-known  (ab/cd)   trailing words here\n最后一行 END"

    func testLinesBreakAsOnScreen() {
        let editor = UITextView()
        let paper = TrialPaperView(editor: editor)
        paper.frame = CGRect(x: 0, y: 0, width: 393, height: 400)
        paper.layoutIfNeeded()
        paper.loadDraft(mixed, selection: NSRange(location: 0, length: 0))
        func lines(_ manager: NSLayoutManager, _ container: NSTextContainer) -> [NSRange] {
            var result: [NSRange] = []
            manager.ensureLayout(for: container)
            manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) { _, _, _, glyphs, _ in
                result.append(manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil))
            }
            return result
        }
        let (storage, manager, container) = TrialPaperView.shareLayout(mixed, width: paper.sheetWidth)
        withExtendedLifetime(storage) {
            XCTAssertEqual(lines(manager, container), lines(editor.layoutManager, editor.textContainer))
        }
    }

    func testRendersTheWholeManuscript() throws {
        let width: CGFloat = 367
        let image = try XCTUnwrap(TrialPaperView.shareImage(mixed, width: width, screenScale: 3))
        let (storage, manager, container) = TrialPaperView.shareLayout(mixed, width: width)
        let used = withExtendedLifetime(storage) { manager.usedRect(for: container).maxY }
        XCTAssertGreaterThan(used, 80 * TrialPaperView.lineHeight)
        XCTAssertEqual(image.size.width, width, accuracy: 0.5)
        XCTAssertEqual(image.size.height, used + 4 * TrialPaperView.lineHeight, accuracy: 1)
        XCTAssertLessThanOrEqual(image.size.width * image.size.height * image.scale * image.scale,
                                 TrialPaperView.sharePixelLimit * 1.01)
        let lastLine = CGRect(x: 49, y: image.size.height - 3 * TrialPaperView.lineHeight,
                              width: width - 98, height: TrialPaperView.lineHeight)
        XCTAssertGreaterThan(try inkPixels(image, in: lastLine), 100)
        let margin = CGRect(x: 49, y: image.size.height - TrialPaperView.lineHeight,
                            width: width - 98, height: TrialPaperView.lineHeight)
        XCTAssertEqual(try inkPixels(image, in: margin), 0)
        try save(image, "long-mixed-light")
    }

    func testShortRenderIsTheSameSheetInDarkMode() throws {
        for (name, text) in [("short-chinese", "你好，打字机。\n今天天气很好！"), ("long-mixed", mixed)] {
            var images: [UIImage] = []
            for style in [UIUserInterfaceStyle.light, .dark] {
                UITraitCollection(userInterfaceStyle: style).performAsCurrent {
                    images.append(TrialPaperView.shareImage(text, width: 367, screenScale: 3)!)
                }
            }
            XCTAssertEqual(images[0].pngData(), images[1].pngData())
            try save(images[0], name + "-light")
            try save(images[1], name + "-dark")
        }
    }

    func testTooLongIsRefusedNotTruncated() {
        XCTAssertNil(TrialPaperView.shareImage(String(repeating: "长\n", count: 500), width: 367, screenScale: 3))
        let start = Date()
        XCTAssertNotNil(TrialPaperView.shareImage(String(repeating: "长文稿 long\n", count: 380),
                                                  width: 367, screenScale: 3)?.pngData())
        print("SHARE largest render + PNG: \(Date().timeIntervalSince(start)) s")
    }

    func testHintHidesWhileComposingAndReappearsAfterCancel() {
        let editor = UITextView()
        let paper = TrialPaperView(editor: editor)
        paper.frame = CGRect(x: 0, y: 0, width: 390, height: 300)
        paper.layoutIfNeeded()
        func hintLabel(_ node: UIView) -> UILabel? {
            if let label = node as? UILabel, label.text == String(localized: "敲一个键，开始试打") { return label }
            for sub in node.subviews { if let found = hintLabel(sub) { return found } }
            return nil
        }
        let hint = hintLabel(paper)
        XCTAssertNotNil(hint)
        XCTAssertFalse(hint!.isHidden)
        paper.setComposing(true)
        XCTAssertTrue(hint!.isHidden, "有未上屏拼音时隐藏提示")
        paper.setComposing(false)
        XCTAssertFalse(hint!.isHidden, "取消拼音且文稿为空时提示回来")
        paper.loadDraft("a", selection: NSRange(location: 1, length: 0))
        paper.setComposing(true)
        paper.setComposing(false)
        XCTAssertTrue(hint!.isHidden, "文稿非空时拼音取消也不出现")
    }

    /// Dark pixels in a rectangle given in points.
    private func inkPixels(_ image: UIImage, in rect: CGRect) throws -> Int {
        let scale = image.scale
        let crop = try XCTUnwrap(image.cgImage?.cropping(to: rect.applying(.init(scaleX: scale, y: scale))))
        var pixels = [UInt8](repeating: 0, count: crop.width * crop.height)
        let context = try XCTUnwrap(CGContext(data: &pixels, width: crop.width, height: crop.height,
            bitsPerComponent: 8, bytesPerRow: crop.width, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
        return pixels.filter { $0 < 90 }.count
    }

    /// Set TEST_RUNNER_CT_SAMPLES to a folder to look at the renders.
    private func save(_ image: UIImage, _ name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["CT_SAMPLES"] else { return }
        try image.pngData()?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
    }
}
