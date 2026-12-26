import XCTest

final class PerfHostAndCommitTests: XCTestCase {
    func testPerfHostFieldsAndEnglishCandidateImmediateCommit() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-ct-perf-host", "-ct-draft-qa", UUID().uuidString,
            "-clothtype.language", "en", "-clothtype.language.changedAt", "9999999999",
            "-clothtype.automaticWordSpace", "YES", "-clothtype.animateCompletions", "YES",
            "-AppleKeyboards", "(com.clothpath.typeball.keyboard)",
        ]
        app.launch()

        let ids = ["plain", "url", "email", "number", "password", "partial"]
        for id in ids {
            XCTAssertTrue(app.descendants(matching: .any)["perf.field.\(id)"].waitForExistence(timeout: 5), id)
        }
        XCTAssertTrue(app.descendants(matching: .any)["perf.field.multiline"].waitForExistence(timeout: 3))

        let plain = app.descendants(matching: .any)["perf.field.plain"]
        plain.tap()
        let keyP = app.descendants(matching: .any)["mechanical.key.p"]
        if !keyP.waitForExistence(timeout: 4) {
            // 模拟器当前激活系统键盘时，点按“下一个键盘”切换直到已启用的 Typeball 出现（前置：系统设置中已添加 Typeball 键盘）。
            for _ in 0..<8 {
                let nextButton = app.buttons.matching(NSPredicate(
                    format: "label == '下一个键盘' OR label == 'Next keyboard'"
                )).firstMatch
                if nextButton.exists {
                    nextButton.tap()
                } else if app.keyboards.firstMatch.exists {
                    app.keyboards.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.065, dy: 0.9)).tap()
                }
                usleep(900_000)
                if keyP.exists { break }
            }
        }
        XCTAssertTrue(keyP.waitForExistence(timeout: 6), "Typeball keyboard should appear in perf host")

        // 键盘扩展独立进程读取共享语言偏好，不接收宿主 App 的 -clothtype.language 启动参数；
        // 中文系统默认中文时，通过语言键切到英文再测英文候选。
        let languageKey = app.descendants(matching: .any)["mechanical.key.language"]
        if languageKey.waitForExistence(timeout: 4) {
            for _ in 0..<3 {
                let value = (languageKey.value as? String) ?? ""
                if value == "英文" || value == "English" { break }
                languageKey.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                usleep(600_000)
            }
        }

        func tapKey(_ id: String) {
            let key = app.descendants(matching: .any)["mechanical.key.\(id)"]
            XCTAssertTrue(key.waitForExistence(timeout: 4), id)
            key.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        tapKey("p")
        tapKey("o")
        tapKey("c")

        let pocket = app.buttons["pocket"].exists ? app.buttons["pocket"] : app.buttons["Pocket"]
        XCTAssertTrue(pocket.waitForExistence(timeout: 4))
        pocket.tap()

        let committed = (plain.value as? String ?? "")
        let word = committed.trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(word.lowercased(), "pocket", "点选回调后立即读到完整单词")

        usleep(300_000)
        XCTAssertEqual(plain.value as? String, committed, "300 ms 后没有迟到的动画补字")

        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "01-ios-candidate-committed"
        shot.lifetime = .keepAlways
        add(shot)

        // 立即切换到邮箱框：完整词留在 plain，邮箱框不出现补打尾巴。
        let email = app.descendants(matching: .any)["perf.field.email"]
        email.tap()
        usleep(300_000)
        let emailValue = (email.value as? String) ?? ""
        XCTAssertFalse(emailValue.lowercased().contains("ket"))
        XCTAssertEqual(plain.value as? String, committed)

        // 密码框可聚焦且键盘可用。
        let password = app.descendants(matching: .any)["perf.field.password"]
        password.tap()
        usleep(200_000)
    }
}

