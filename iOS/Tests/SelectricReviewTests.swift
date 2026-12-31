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

    func testRekeyDuringExchangeDoesNotRestartIt() {
        let element = SelectricElement(preloadInBackground: false)
        let window = attachToWindow(element)
        XCTAssertFalse(UIAccessibility.isReduceMotionEnabled)

        element.setWheel(.lowercase, animated: false)
        let base = CACurrentMediaTime()
        element.setWheel(.numbers, animated: true, at: base)
        element.advance(to: base + 0.1)
        XCTAssertTrue(element.select("5", at: base + 0.1, duration: 0.108))

        var prev = element.ballOffsets[0]
        for i in 1...30 {
            element.advance(to: base + 0.1 + Double(i) * 0.004)
            let next = element.ballOffsets[0]
            // 进来的球一路往下，只在末尾过冲后回弹 0.065 以内。
            XCTAssertLessThanOrEqual(next, max(prev + 0.0005, 0))
            XCTAssertGreaterThanOrEqual(next, -0.07)
            prev = next
        }
        element.advance(to: base + 0.3)
        XCTAssertEqual(element.ballOffsets, [0])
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
            XCTAssertEqual(element.ballOffsets, [0])
            XCTAssertEqual(element.activeWheel, .letters)
            time += 0.005
        }
        XCTAssertFalse(window.isHidden)
    }

    func testInstallWheelWithAwaitingStrikeHasZeroInk() throws {
        let element = SelectricElement(preloadInBackground: false)
        let window = attachToWindow(element)

        element.setWheel(.lowercase, animated: false)
        XCTAssertTrue(element.select("a", at: CACurrentMediaTime()))
        element.strike(at: CACurrentMediaTime())
        let old = element.renderedInk.slot
        element.setWheel(.numbers, animated: true)
        let now = CACurrentMediaTime()
        XCTAssertTrue(element.select("5", at: now))
        XCTAssertEqual(element.renderedInk.slot, old, "换球装上前不在旧球上提前高亮新槽位")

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
