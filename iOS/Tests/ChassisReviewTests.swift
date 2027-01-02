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

        let controller = TypistKeyboardController(host: .inAppDemo, settings: settings) { _, _, _, done in done(nil) }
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

    func testDockedPortraitPaperClearsTheTopAndMatchesTheOpening() throws {
        let width: CGFloat = 375
        let height = SelectricLayout.phoneHeight(width: width, screenHeight: 667)
        let (initialSettings, _, container, chassis) = makeKeyboard(size: CGSize(width: width, height: height))
        try XCTSkipUnless(container.traitCollection.userInterfaceIdiom == .phone)
        let bedFrame = container.keyboardView.frame
        let bar = container.candidateBar
        let barFrame = bar.frame
        let touchHeight = bar.touchHeight
        var settings = initialSettings
        settings.theme = .system
        container.systemDock = true
        container.applyAppearance(settings)
        container.layoutIfNeeded()
        bar.layoutIfNeeded()

        let paper = bar.strip
        let path = try XCTUnwrap((chassis.layer.mask as? CAShapeLayer)?.path)
        XCTAssertGreaterThanOrEqual(paper.minY, 4)
        XCTAssertLessThanOrEqual(paper.minY, 6)
        XCTAssertEqual(paper.midY, bar.bounds.midY, accuracy: 0.01)
        XCTAssertFalse(path.contains(CGPoint(x: paper.midX, y: paper.minY - 0.25)))
        XCTAssertTrue(path.contains(CGPoint(x: paper.midX, y: paper.minY + 0.25)))
        XCTAssertTrue(path.contains(CGPoint(x: paper.midX, y: paper.maxY - 0.25)))
        XCTAssertFalse(path.contains(CGPoint(x: paper.midX, y: paper.maxY + 0.25)))
        XCTAssertEqual(container.keyboardView.frame, bedFrame)
        XCTAssertEqual(bar.frame, barFrame)
        XCTAssertEqual(bar.touchHeight, touchHeight)
        XCTAssertEqual(bar.words[0].frame.height, bar.bounds.height, accuracy: 0.01)

        container.superview?.overrideUserInterfaceStyle = .light
        settings.theme = .dark
        container.applyAppearance(settings)
        container.layoutIfNeeded()
        XCTAssertNil(chassis.layer.mask)
        XCTAssertEqual(bar.strip, paper)
    }

    /// R52：机身不带键孔，9 键与 10 键页共用一张底图，换页不重画。
    func testControllerPageSwitchKeepsTheCleanDeck() {
        let (_, controller, container, chassis) = makeKeyboard()
        let lettersContents = chassis.layer.contents as AnyObject?
        XCTAssertNotNil(lettersContents)

        controller.handleKey(FunctionKeyID.numbers)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))

        XCTAssertEqual(SelectricLayout.Keybed.secondRowCount(for: container.keyboardView.rows), 10)
        let caps = views(SelectricKeycapView.self, in: container)
        XCTAssertEqual(caps.count, 35)
        XCTAssertFalse(caps[34].isHidden)
        XCTAssertTrue((chassis.layer.contents as AnyObject?) === lettersContents)
        guard let render = renderLayer(chassis).cgImage else { return XCTFail("render missing") }
        XCTAssertGreaterThan(meanLuminance(render), 30)

        controller.handleKey(FunctionKeyID.letters)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        XCTAssertTrue(caps[34].isHidden)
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
