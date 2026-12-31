import XCTest
import UIKit
import SceneKit

final class SelectricReviewTests: XCTestCase {
    private func attachToWindow(_ element: SelectricElement) -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 300))
        window.isHidden = false
        element.frame = CGRect(x: 0, y: 0, width: 390, height: 120)
        window.addSubview(element)
        return window
    }

    func testRisingExchangeRekeyDoesNotSinkAgain() throws {
        let element = SelectricElement(preloadInBackground: false)
        let window = attachToWindow(element)
        XCTAssertFalse(UIAccessibility.isReduceMotionEnabled)

        element.setWheel(.lowercase, animated: false)
        element.setWheel(.numbers, animated: true)
        let base = CACurrentMediaTime()
        var tRise: CFTimeInterval?
        var t = base
        for _ in 0..<200 {
            element.advance(to: t)
            if element.activeWheel == .numbers && element.dropDepth > 0.05 && element.dropDepth < 0.98 {
                tRise = t
                break
            }
            t += 0.002
        }
        let now = try XCTUnwrap(tRise, "numbers wheel should be installed and rising")
        XCTAssertTrue(element.select("5", at: now, duration: 0.108))

        var prev = element.dropDepth
        var time = now
        for _ in 0..<30 {
            time += 0.004
            element.advance(to: time)
            let next = element.dropDepth
            XCTAssertLessThanOrEqual(next, prev + 0.0005, "dropDepth must decrease monotonically during rise-only exchange")
            prev = next
        }
        XCTAssertEqual(element.dropDepth, 0, accuracy: 0.001)
        XCTAssertEqual(element.activeWheel, .numbers)
        XCTAssertNil(element.pendingWheel)
        XCTAssertFalse(window.isHidden)
    }

    func testSetWheelBackToActiveDuringWaitingCancelsWithoutSinking() {
        let element = SelectricElement(preloadInBackground: false)
        let window = attachToWindow(element)

        let t0 = CACurrentMediaTime()
        XCTAssertTrue(element.select("a", at: t0, duration: 0.108))
        element.setWheel(.lowercase, animated: true)
        XCTAssertEqual(element.pendingWheel, .lowercase)
        element.setWheel(.letters, animated: true)
        XCTAssertNil(element.pendingWheel)

        var time = CACurrentMediaTime()
        for _ in 0..<100 {
            element.advance(to: time)
            XCTAssertEqual(element.dropDepth, 0, accuracy: 0.0001)
            XCTAssertEqual(element.activeWheel, .letters)
            time += 0.005
        }
        XCTAssertFalse(window.isHidden)
    }

    func testInstallWheelWithAwaitingStrikeHasZeroInk() throws {
        let element = SelectricElement(preloadInBackground: false)
        let window = attachToWindow(element)

        element.setWheel(.lowercase, animated: false)
        element.setWheel(.numbers, animated: true)
        let now = CACurrentMediaTime()
        XCTAssertTrue(element.select("5", at: now, duration: 0.108))
        XCTAssertEqual(element.renderedInk.slot, -1, "换球装上前不在旧球上提前高亮新槽位")

        var time = now
        var installed = false
        for _ in 0..<200 {
            element.advance(to: time)
            if element.activeWheel == .numbers {
                installed = true
                break
            }
            time += 0.001
        }
        XCTAssertTrue(installed, "numbers wheel should install while selection is still awaiting strike")
        XCTAssertGreaterThanOrEqual(element.renderedInk.slot, 0)
        XCTAssertEqual(element.renderedInk.amount, 0)
        XCTAssertFalse(window.isHidden)
    }

    func testBackgroundPreloadDoesNotRetainUIView() {
        weak var weakElement: SelectricElement?
        do {
            var element: SelectricElement? = SelectricElement(preloadInBackground: true)
            weakElement = element
            element = nil
        }
        XCTAssertNil(weakElement)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        XCTAssertNil(weakElement)
    }
}
