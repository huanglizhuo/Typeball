import CoreText
import XCTest
import UIKit

final class ChassisReviewTests: XCTestCase {
    private var suites: [String] = []
    private var windows: [UIWindow] = []
    private var controllers: [TypistKeyboardController] = []

    override func tearDown() {
        for controller in controllers { controller.keyboardWillDisappear() }
        controllers.removeAll()
        for window in windows { window.isHidden = true }
        windows.removeAll()
        for suite in suites { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        suites.removeAll()
        TypistKeyboardController.clearProcessSavedCompositionForTesting()
        super.tearDown()
    }

    private func views<T: UIView>(_ type: T.Type, in root: UIView) -> [T] {
        root.subviews.flatMap { (($0 as? T).map { [$0] } ?? []) + views(type, in: $0) }
    }

    private func makeKeyboard(size: CGSize = CGSize(width: 390, height: 324))
        -> (KeyboardSettings, TypistKeyboardController, TypistKeyboardContainerView, SelectricChassisView) {
        let suite = "typeball.tests.chassisreview.\(UUID().uuidString)"
        suites.append(suite)
        var settings = KeyboardSettings(local: UserDefaults(suiteName: suite)!, shared: nil)
        settings.language = .english
        settings.setSoundEnabled(false)
        settings.hapticsEnabled = false
        settings.theme = .light

        let controller = TypistKeyboardController(host: .inAppDemo, settings: settings) { _, _, done in done(nil) }
        controllers.append(controller)
        let container = TypistKeyboardContainerView(frame: CGRect(origin: .zero, size: size))
        let proxy = TextBuffer()
        controller.attach(container: container, proxy: proxy)

        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.isHidden = false
        window.addSubview(container)
        windows.append(window)

        container.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        let chassis = views(SelectricChassisView.self, in: container)[0]
        return (settings, controller, container, chassis)
    }

    private func renderLayer(_ view: UIView) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: view.bounds.size, format: format).image { ctx in
            view.layer.render(in: ctx.cgContext)
        }
    }

    private func meanLuminance(_ image: CGImage) -> Double {
        var pixel = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let r = Double(pixel[0]), g = Double(pixel[1]), b = Double(pixel[2])
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    private func patchLuminance(_ cg: CGImage, logicalX: CGFloat, logicalY: CGFloat, viewWidth: CGFloat) -> Double {
        let scale = CGFloat(cg.width) / viewWidth
        let rect = CGRect(x: (logicalX * scale - 1.5).rounded(.down),
                          y: (logicalY * scale - 1.5).rounded(.down), width: 3, height: 3)
        guard rect.minX >= 0, rect.minY >= 0,
              rect.maxX <= CGFloat(cg.width), rect.maxY <= CGFloat(cg.height),
              let crop = cg.cropping(to: rect) else { return 0 }
        var pixels = [UInt8](repeating: 0, count: 36)
        pixels.withUnsafeMutableBytes { raw in
            let ctx = CGContext(data: raw.baseAddress, width: 3, height: 3, bitsPerComponent: 8, bytesPerRow: 12,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(crop, in: CGRect(x: 0, y: 0, width: 3, height: 3))
        }
        var sum = 0.0
        for i in 0..<9 {
            let r = Double(pixels[i * 4]), g = Double(pixels[i * 4 + 1]), b = Double(pixels[i * 4 + 2])
            sum += (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255
        }
        return sum / 9
    }

    /// Item 5 & 12: real controller page switch updates housing sockets without manual setNeedsLayout,
    /// and layer contents are never blank or drawn over.
    func testControllerPageSwitchSwapsHousingSocketsImmediately() {
        let (_, controller, container, chassis) = makeKeyboard()
        let keyboard = container.keyboardView

        XCTAssertNotNil(chassis.layer.contents)
        let lettersContents = chassis.layer.contents as AnyObject?
        XCTAssertEqual(SelectricLayout.Keybed.secondRowCount(for: keyboard.rows), 9)
        guard let lettersRender = renderLayer(chassis).cgImage else {
            return XCTFail("letters render missing")
        }
        XCTAssertGreaterThan(meanLuminance(lettersRender), 30, "letters render via layer.render should be non-blank")

        controller.handleKey(FunctionKeyID.numbers)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))

        XCTAssertEqual(SelectricLayout.Keybed.secondRowCount(for: keyboard.rows), 10)
        let caps = views(SelectricKeycapView.self, in: container)
        XCTAssertEqual(caps.count, 35)
        XCTAssertFalse(caps[34].isHidden)
        let numbersContents = chassis.layer.contents as AnyObject?
        XCTAssertNotNil(numbersContents)
        XCTAssertTrue(numbersContents !== lettersContents, "numbers switch must refresh chassis.layer.contents")

        guard let rawNumbers = chassis.layer.contents else {
            return XCTFail("numbers layer.contents missing")
        }
        let numbersCG = rawNumbers as! CGImage
        let keybedSize = keyboard.bounds.size
        let bed10 = SelectricLayout.Keybed(size: keybedSize, secondRowCount: 10)
        let metrics = SelectricLayout(size: container.bounds.size, clearance: container.bottomClearance)
        let bedOriginY = metrics.bed.minY - chassis.frame.minY
        let slots1 = bed10.slotRanges[1]
        var row1Gaps: [Double] = [], row0Gaps: [Double] = []
        for i in 0..<9 {
            let gx1 = (bed10.keys[slots1[i]].maxX + bed10.keys[slots1[i + 1]].minX) / 2
            row1Gaps.append(patchLuminance(numbersCG, logicalX: gx1,
                                           logicalY: bedOriginY + bed10.keys[10].midY, viewWidth: chassis.bounds.width))
            let gx0 = (bed10.keys[i].maxX + bed10.keys[i + 1].minX) / 2
            row0Gaps.append(patchLuminance(numbersCG, logicalX: gx0,
                                           logicalY: bedOriginY + bed10.keys[0].midY, viewWidth: chassis.bounds.width))
        }
        let meanRow1 = row1Gaps.reduce(0, +) / Double(row1Gaps.count)
        let meanRow0 = row0Gaps.reduce(0, +) / Double(row0Gaps.count)
        XCTAssertGreaterThan(meanRow1, 0.5, "row-1 socket gaps should sit on bright enamel, got \(meanRow1)")
        XCTAssertGreaterThanOrEqual(meanRow1, 0.85 * meanRow0,
                                    "row-1 gaps (\(meanRow1)) should match row-0 gap tone (\(meanRow0))")

        guard let numbersRender = renderLayer(chassis).cgImage else {
            return XCTFail("numbers render missing")
        }
        XCTAssertGreaterThan(meanLuminance(numbersRender), 30)

        controller.handleKey(FunctionKeyID.letters)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))

        XCTAssertEqual(SelectricLayout.Keybed.secondRowCount(for: keyboard.rows), 9)
        XCTAssertTrue(caps[34].isHidden)
        let lettersAgain = chassis.layer.contents as AnyObject?
        XCTAssertNotNil(lettersAgain)
        XCTAssertTrue(lettersAgain !== numbersContents)
        XCTAssertTrue(lettersAgain === lettersContents)
    }

    /// Item 5: dark/light trait change rebuilds layer.contents directly (no draw() fallback needed).
    func testThemeToggleKeepsHousingContentsNonBlank() {
        var (settings, controller, container, chassis) = makeKeyboard()
        _ = container
        XCTAssertNotNil(chassis.layer.contents)
        let lightContents = chassis.layer.contents as AnyObject?

        settings.theme = .dark
        controller.reloadSettings()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        chassis.layer.displayIfNeeded()
        chassis.layoutIfNeeded()

        guard let darkContents = chassis.layer.contents as AnyObject?,
              let rawDark = chassis.layer.contents else {
            return XCTFail("dark housing layer.contents missing")
        }
        let darkCG = rawDark as! CGImage
        XCTAssertTrue(darkContents !== lightContents)
        XCTAssertGreaterThan(darkCG.width, 100)
        XCTAssertGreaterThan(darkCG.height, 100)
        let darkLum = meanLuminance(darkCG)
        XCTAssertGreaterThan(darkLum, 20, "dark housing must not be blank/black, got \(darkLum)")
        guard let darkRender = renderLayer(chassis).cgImage else {
            return XCTFail("dark render missing")
        }
        XCTAssertGreaterThan(meanLuminance(darkRender), 20)

        settings.theme = .light
        controller.reloadSettings()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        chassis.layer.displayIfNeeded()

        guard let lightAgain = chassis.layer.contents as AnyObject?,
              let rawLight = chassis.layer.contents else {
            return XCTFail("restored light housing layer.contents missing")
        }
        let lightCG = rawLight as! CGImage
        XCTAssertTrue(lightAgain !== darkContents)
        let lightLum = meanLuminance(lightCG)
        XCTAssertGreaterThan(lightLum, 20)
        XCTAssertGreaterThan(lightLum, darkLum)
    }

    /// Item 13: multi-character function labels use medium weight and fit within 70% of key width.
    func testMultiCharacterLabelsFitAcrossWidthsAndLanguages() {
        let sizes: [CGSize] = [
            CGSize(width: 320, height: 235),
            CGSize(width: 844, height: 140),
            CGSize(width: 390, height: 286),
        ]
        let cases: [(page: KeyboardPage, language: InputLanguage, composing: Bool, expected: [Int: String])] = [
            (.numbers, .english, false, [19: "=\\<", 28: "ABC"]),
            (.symbols, .english, false, [19: "?123", 28: "ABC"]),
            (.numbers, .chinese, false, [19: "=\\<", 28: "返回"]),
            (.symbols, .chinese, false, [19: "?123", 28: "返回"]),
            (.letters, .chinese, true, [19: "分词", 28: "?123"]),
        ]

        for size in sizes {
            for testCase in cases {
                let keyboard = MechanicalKeyboardView(frame: CGRect(origin: .zero, size: size))
                keyboard.rows = KeyboardLayout.rows(page: testCase.page, language: testCase.language,
                                                    composing: testCase.composing)
                keyboard.setNeedsLayout()
                keyboard.layoutIfNeeded()
                let caps = views(SelectricKeycapView.self, in: keyboard)
                XCTAssertEqual(caps.count, 35)
                for cap in caps {
                    cap.setNeedsLayout()
                    cap.layoutIfNeeded()
                }

                for (slot, expectedText) in testCase.expected {
                    let cap = caps[slot]
                    let labels = views(UILabel.self, in: cap).filter { $0.accessibilityIdentifier != "key.hint" }
                    guard let label = labels.first, let text = label.text else {
                        XCTFail("missing label at slot \(slot) for \(testCase.page)")
                        continue
                    }
                    XCTAssertEqual(text, expectedText, "size \(size)")
                    XCTAssertEqual(label.textColor.resolvedColor(with: cap.traitCollection),
                                   KeyboardColor.functionLegend.resolvedColor(with: cap.traitCollection))

                    let traits = label.font.fontDescriptor.object(forKey: .traits) as? NSDictionary
                    let weight = (traits?[UIFontDescriptor.TraitKey.weight.rawValue] as? NSNumber)?.doubleValue ?? 0
                    XCTAssertEqual(weight, UIFont.Weight.medium.rawValue, accuracy: 0.02,
                                   "\(text) should be medium weight, got \(weight)")

                    let attrs: [NSAttributedString.Key: Any] = [.font: label.font as Any]
                    let textWidth = NSAttributedString(string: text, attributes: attrs).size().width
                    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
                    let ctWidth = CTLineGetTypographicBounds(line, nil, nil, nil)
                    XCTAssertLessThanOrEqual(textWidth, 0.72 * cap.bounds.width,
                                             "\(text) width \(textWidth) exceeds 0.72 * key width \(cap.bounds.width) at \(size)")
                    XCTAssertLessThanOrEqual(ctWidth, 0.72 * cap.bounds.width)
                    XCTAssertLessThanOrEqual(label.bounds.width, cap.bounds.width + 0.5)
                    XCTAssertGreaterThanOrEqual(label.bounds.width, 0.66 * cap.bounds.width - 0.5)
                }
            }
        }
    }
}
