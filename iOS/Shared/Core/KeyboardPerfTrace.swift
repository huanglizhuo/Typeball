import Foundation
import QuartzCore
import os

public enum KeyboardPerfEvent: String, CaseIterable {
    case touch
    case keyDownFirstFrame
    case textCommit
    case candidatesShown
    case keyboardFocus
    case keyboardReady
}

public enum KeyboardPerfSpan: String {
    case candidateCommit
    case candidatesRefresh
    case keyboardAppear
}

public struct KeyboardPerfMetrics {
    public var touchToKeyDownFirstFrame: [Double] = []
    public var touchToTextCommit: [Double] = []
    public var touchToCandidatesShown: [Double] = []
    public var keyboardAppearToReady: [Double] = []
}

/// 04a 性能阶段追踪：只记录阶段事件、耗时区间和单调时钟时间，绝不记录按键、正文或宿主名称。
/// 同步发出 os_signpost 供 Instruments 使用；内存样本供自动化基准测试统计 P50/P95。
public final class KeyboardPerfTrace: @unchecked Sendable {
    public static let shared = KeyboardPerfTrace()

    public struct Sample {
        public let event: KeyboardPerfEvent
        public let time: TimeInterval
    }

    public var clock: () -> TimeInterval = { CACurrentMediaTime() }
    public var isEnabled = true
    private let lock = NSLock()
    private var samples: [Sample] = []
    private let capacity = 4096

    private let signposter = OSSignposter(subsystem: "com.clothpath.typeball", category: "KeyboardPerf")
    private var spanIDs: [KeyboardPerfSpan: OSSignpostID] = [:]

    public func mark(_ event: KeyboardPerfEvent) {
        guard isEnabled else { return }
        let time = clock()
        switch event {
        case .touch: signposter.emitEvent("touch")
        case .keyDownFirstFrame: signposter.emitEvent("keyDownFirstFrame")
        case .textCommit: signposter.emitEvent("textCommit")
        case .candidatesShown: signposter.emitEvent("candidatesShown")
        case .keyboardFocus: signposter.emitEvent("keyboardFocus")
        case .keyboardReady: signposter.emitEvent("keyboardReady")
        }
        lock.lock()
        samples.append(Sample(event: event, time: time))
        if samples.count > capacity { samples.removeFirst(samples.count - capacity) }
        lock.unlock()
    }

    public func measure<T>(_ span: KeyboardPerfSpan, _ body: () -> T) -> T {
        guard isEnabled else { return body() }
        let id: OSSignpostID
        lock.lock()
        if let existing = spanIDs[span] {
            id = existing
        } else {
            id = signposter.makeSignpostID()
            spanIDs[span] = id
        }
        lock.unlock()
        let state = signposter.beginInterval(span.signpostName, id: id)
        defer { signposter.endInterval(span.signpostName, state) }
        return body()
    }

    public func snapshot() -> [Sample] {
        lock.lock()
        defer { lock.unlock() }
        return samples
    }

    public func reset() {
        lock.lock()
        samples.removeAll()
        lock.unlock()
    }

    /// 每个起点事件向后配对第一个对应终点事件，得出分阶段耗时（秒）。
    public static func intervals(from samples: [Sample]) -> KeyboardPerfMetrics {
        var result = KeyboardPerfMetrics()
        for (index, sample) in samples.enumerated() {
            let rest = samples[(index + 1)...]
            switch sample.event {
            case .touch:
                if let frame = rest.first(where: { $0.event == .keyDownFirstFrame }) {
                    result.touchToKeyDownFirstFrame.append(frame.time - sample.time)
                }
                if let commit = rest.first(where: { $0.event == .textCommit }) {
                    result.touchToTextCommit.append(commit.time - sample.time)
                }
                if let shown = rest.first(where: { $0.event == .candidatesShown }) {
                    result.touchToCandidatesShown.append(shown.time - sample.time)
                }
            case .keyboardFocus:
                if let ready = rest.first(where: { $0.event == .keyboardReady }) {
                    result.keyboardAppearToReady.append(ready.time - sample.time)
                }
            default: break
            }
        }
        return result
    }

    public static func percentile(_ p: Double, of values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let rank = max(0, min(sorted.count - 1, Int((p * Double(sorted.count - 1)).rounded(.up))))
        return sorted[rank]
    }
}

private extension KeyboardPerfSpan {
    var signpostName: StaticString {
        switch self {
        case .candidateCommit: return "candidateCommit"
        case .candidatesRefresh: return "candidatesRefresh"
        case .keyboardAppear: return "keyboardAppear"
        }
    }
}
