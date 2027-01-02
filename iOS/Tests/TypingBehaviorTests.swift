import XCTest

final class TypingBehaviorTests: XCTestCase {
    func testCandidateOnlyPlaysUnenteredKeys() {
        let completion = CandidateItem(word: "pocket", deleteCount: 4, insertText: "pocket")
        XCTAssertEqual(completion.sharedPrefixLength(in: "My pock"), 4)
        XCTAssertEqual(completion.sharedPrefixLength(in: "My Pock"), 0)
        let next = CandidateItem(word: "I", deleteCount: 0, insertText: "I ")
        XCTAssertEqual(next.sharedPrefixLength(in: ""), 0)
        let unchanged = CandidateItem(word: "pocket", deleteCount: 6, insertText: "pocket")
        XCTAssertEqual(unchanged.sharedPrefixLength(in: "pocket"), 6)
    }
    func testDoubleSpaceRequiresRecentAdjacentWordAndProseField() {
        var rule = SpaceShortcut()
        XCTAssertFalse(rule.shouldInsertPeriod(before: "Hi", at: 0, type: .default))
        XCTAssertTrue(rule.shouldInsertPeriod(before: "Hi ", at: 0.18, type: .default))
        for (text,type) in [("Hi!", UIKeyboardType.default),("foo",.URL),("foo",.emailAddress),("42",.decimalPad)] {
            rule.reset()
            XCTAssertFalse(rule.shouldInsertPeriod(before: text, at: 1, type: type))
            XCTAssertFalse(rule.shouldInsertPeriod(before: text+" ", at: 1.2, type: type))
        }
        _ = rule.shouldInsertPeriod(before: "hi", at: 2, type: .default)
        XCTAssertFalse(rule.shouldInsertPeriod(before: "hi ", at: 3, type: .default))
        _ = rule.shouldInsertPeriod(before: "hi", at: 4, type: .default)
        XCTAssertFalse(rule.shouldInsertPeriod(before: "other ", at: 4.1, type: .default))
    }
    func testFieldTraitsChooseExpectedStartingPage() {
        XCTAssertTrue(UIKeyboardType.numberPad.prefersNumbers)
        XCTAssertTrue(UIKeyboardType.decimalPad.prefersNumbers)
        XCTAssertFalse(UIKeyboardType.emailAddress.prefersNumbers)
        XCTAssertFalse(UIKeyboardType.default.prefersNumbers)
    }
    func testHeightCalibrationUsesDifferenceOfOccupiedFrames() {
        let sample = KeyboardHeightReference("TypeballFit/2/390/328/308")
        XCTAssertEqual(sample?.adjustedBody(CGRect(x: 0, y: 0, width: 390, height: 216)), 236)
        XCTAssertNil(sample?.adjustedBody(CGRect(x: 0, y: 0, width: 844, height: 165)))
        let landscape = KeyboardHeightReference("TypeballFit/2/844/224/197")
        XCTAssertEqual(landscape?.adjustedBody(CGRect(x: 0,y: 0,width: 694,height: 160), hostWidth: 844), 187)
        XCTAssertNil(KeyboardHeightReference("TypeballFit/2/390/600/110"))
        XCTAssertNil(KeyboardHeightReference("some text"))
    }
    func testJapaneseCalibrationKeepsHostAccessoryOutOfPortableBody() {
        let suite = "typeball.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let profile = KeyboardHeightProfile(screen: CGSize(width: 844, height: 390), width: 694,
            compactHeight: true, system: .init(majorVersion: 27, minorVersion: 2, patchVersion: 0), defaults: defaults)
        profile.saveCalibration(body: 147, occupied: 184)
        XCTAssertEqual(profile.height, 164)
        XCTAssertEqual(profile.occupied, 184)
        profile.saveCalibration(body: 187, occupied: 224)
        XCTAssertEqual(profile.height, 204)
        XCTAssertEqual(profile.occupied, 224)
        XCTAssertNil(KeyboardHeightReference("TypeballFit/1/390/328/308"))
    }

    // R69.11 九宫格横屏加高 20，校准值里不含这 20，不叠加。
    func testNineKeyRaisesOnlyLandscapeHeight() {
        let suite = "typeball.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        func profile(_ nineKey: Bool, compact: Bool = true) -> KeyboardHeightProfile {
            KeyboardHeightProfile(screen: CGSize(width: 844, height: 390), width: 694, compactHeight: compact,
                system: .init(majorVersion: 27, minorVersion: 2, patchVersion: 0), nineKey: nineKey, defaults: defaults)
        }
        func body(_ nineKey: Bool) -> CGFloat? { profile(nineKey).mechanicalHeight(width: 694, screenHeight: 390, compact: true) }
        XCTAssertEqual(body(false), 164)
        XCTAssertEqual(body(true), 184)
        XCTAssertEqual(profile(true).trialHeight(size: CGSize(width: 844, height: 390), safe: 20, compact: true), 204)
        profile(true).saveCalibration(body: 164, occupied: 184)
        XCTAssertEqual(body(true), 184)
        XCTAssertEqual(body(false), 164)
        XCTAssertEqual(profile(true, compact: false).mechanicalHeight(width: 390, screenHeight: 844, compact: false),
                       profile(false, compact: false).mechanicalHeight(width: 390, screenHeight: 844, compact: false))
    }

    func testThemePersistenceAndUnknownSkinFallback() {
        let suite = "typeball.tests."+UUID().uuidString
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let settings = KeyboardSettings(suiteName: suite)
        XCTAssertTrue(settings.animatesCompletions)
        settings.animatesCompletions = false
        XCTAssertFalse(KeyboardSettings(suiteName: suite).animatesCompletions)
        XCTAssertEqual(settings.theme, .system)
        settings.theme = .dark
        XCTAssertEqual(KeyboardSettings(suiteName: suite).theme, .dark)
        for page in KeyboardPage.allCases {
            XCTAssertEqual(KeyboardLayout.rows(page: page)[3][1].id, FunctionKeyID.nextKeyboard)
        }
    }
}
