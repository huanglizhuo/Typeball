import Foundation

/// Shift 状态：关闭 / 只影响下一字母 / 锁定（双击）。
public enum ShiftState: Equatable, Sendable {
    case off
    case oneShot
    case locked
}

/// 处理一次按键后，宿主需要执行的动作与状态变化。
public struct InputEvent: Equatable, Sendable {
    /// 需要插入的文本（nil 表示本次按键不产出字符）。
    public var insertedText: String?
    /// 需要向后删除的字符数（当前只会是 0 或 1）。
    public var deleteCount: Int = 0
    /// 页面发生切换（宿主需要刷新键阵）。
    public var pageChanged = false
    /// shift 状态发生切换（宿主需要刷新键阵/指示）。
    public var shiftChanged = false
    /// 请求打开设置面板（键盘内音效开关）。
    public var openSettings = false

    public init(insertedText: String? = nil,
                deleteCount: Int = 0,
                pageChanged: Bool = false,
                shiftChanged: Bool = false,
                openSettings: Bool = false) {
        self.insertedText = insertedText
        self.deleteCount = deleteCount
        self.pageChanged = pageChanged
        self.shiftChanged = shiftChanged
        self.openSettings = openSettings
    }
}

/// 纯输入状态机：页面、大小写。不依赖 UIKit，可重复自动测试。
/// 键事件来自 MechanicalKeyboardView 的 onKey（抬起提交）/ onDeleteRepeat（长按连删）；
/// 删除手势本身（连删节奏、抬起是否再提交、取消清理）由视图负责，
/// 引擎对每个到达的删除事件恰好删除一个字符。
public final class KeyboardInputEngine {

    /// 双击 shift 进入锁定的最大间隔。
    public let doubleTapShiftInterval: TimeInterval

    public private(set) var page: KeyboardPage = .letters
    public private(set) var shift: ShiftState = .off

    private var lastShiftTap: TimeInterval = -1
    private var shiftHeld = false
    private var typedWhileHeld = false
    /// 当前的一次性状态是自动大写点亮的。
    private var autoShift = false
    /// 宿主最近报告的位置；用户取消或已用掉大写的位置不再自动点亮。
    private var position: String?
    private var spentPosition: String?
    private var cancelledAutoShift = false

    public init(doubleTapShiftInterval: TimeInterval = 0.3) {
        self.doubleTapShiftInterval = doubleTapShiftInterval
    }

    /// R28 试打页的字母先上屏、长按时间到才换成符号：Shift 要退回打字母之前。
    struct ShiftMemory {
        let shift: ShiftState, autoShift: Bool, typedWhileHeld: Bool, spentPosition: String?
    }
    var shiftMemory: ShiftMemory {
        get { ShiftMemory(shift: shift, autoShift: autoShift, typedWhileHeld: typedWhileHeld, spentPosition: spentPosition) }
        set {
            shift = newValue.shift
            autoShift = newValue.autoShift
            typedWhileHeld = newValue.typedWhileHeld
            spentPosition = newValue.spentPosition
        }
    }

    /// 当前页面键阵行（供 MechanicalKeyboardView.rows）。
    public func rows() -> [KeyRow] {
        KeyboardLayout.rows(page: page, shiftLocked: shift == .locked)
    }

    /// 控制器在上下文可能变化时调用。position 由宿主报告的内容组成（nil = 未提供），
    /// 只有它变了才算换了位置，重复或迟到的回调不会重新点亮。返回 shift 状态是否变化。
    @discardableResult
    public func setAutoCapitalize(_ wanted: Bool, at newPosition: String?) -> Bool {
        if let newPosition {
            position = newPosition
            if newPosition != spentPosition { spentPosition = nil }
        }
        if wanted, shift == .off, page == .letters, newPosition != nil, spentPosition == nil {
            shift = .oneShot
            autoShift = true
            return true
        }
        if !wanted, autoShift, shift == .oneShot {
            shift = .off
            autoShift = false
            return true
        }
        return false
    }

    /// 处理一次按键提交。time 用于双击锁定判定，测试中可注入。
    public func handleKey(_ keyID: String,
                          at time: TimeInterval = KeyboardInputEngine.currentTime()) -> InputEvent {
        var event = InputEvent()
        if keyID != FunctionKeyID.shift { cancelledAutoShift = false }

        switch keyID {
        case FunctionKeyID.shift:
            guard page == .letters else { break }
            let old = shift
            let isDoubleTap = time - lastShiftTap <= doubleTapShiftInterval
            switch shift {
            case .off:
                // 刚取消了自动大写又快速按一次，仍是双击锁定。
                shift = cancelledAutoShift && isDoubleTap ? .locked : .oneShot
                cancelledAutoShift = false
            case .oneShot where autoShift:
                shift = .off
                spentPosition = position
                cancelledAutoShift = true
            case .oneShot:
                // 与上一次按下 shift 的间隔在阈值内 → 锁定，否则仍为一次性。
                shift = isDoubleTap ? .locked : .oneShot
            case .locked:
                shift = .off
            }
            autoShift = false
            lastShiftTap = time
            if shift != old { event.shiftChanged = true }

        case FunctionKeyID.delete:
            event.deleteCount = 1

        case FunctionKeyID.space:
            event.insertedText = " "

        case FunctionKeyID.`return`:
            event.insertedText = "\n"

        case FunctionKeyID.numbers:
            setPage(.numbers, into: &event)

        case FunctionKeyID.letters:
            setPage(.letters, into: &event)

        case FunctionKeyID.symbols:
            setPage(.symbols, into: &event)

        case FunctionKeyID.nextKeyboard:
            break // The hosting input controller handles this UI event.

        case FunctionKeyID.settings:
            event.openSettings = true

        default:
            guard keyID.count == 1, KeyboardLayout.printableIDs.contains(keyID) else { break }
            if page == .letters,
               keyID.count == 1,
               let ch = keyID.first,
               ch.isLetter, ch.isLowercase {
                let upper = shift != .off || shiftHeld
                spentPosition = position
                event.insertedText = upper ? String(ch).uppercased() : keyID
                if shiftHeld {
                    // 按住期间保持大写，一次性状态到松开时才复位。
                    typedWhileHeld = true
                } else if shift == .oneShot {
                    shift = .off
                    autoShift = false
                    event.shiftChanged = true
                }
            } else {
                // 数字与标点原样输出。
                event.insertedText = keyID
            }
        }
        // 字母以外的键改了正文：之后的位置重新判断。
        if event.deleteCount > 0 || event.insertedText.map({ $0.first?.isLetter != true }) == true {
            spentPosition = nil
        }
        return event
    }

    /// Shift 键按住 / 松开（按下本身仍走 handleKey）。返回 shift 状态是否变化。
    /// 按住时打过字母，松开后一次性状态复位，锁定保持；没打过则状态不变，
    /// 除非手指滑到了字母键上（slidToLetter），那个字母仍要大写。
    @discardableResult
    public func holdShift(_ held: Bool, slidToLetter: Bool = false) -> Bool {
        if held {
            shiftHeld = true
            return false
        }
        guard shiftHeld else { return false }
        let old = shift
        if typedWhileHeld {
            if shift == .oneShot, !autoShift { shift = .off }
        } else if slidToLetter && shift == .off {
            shift = .oneShot
        }
        endShiftHold()
        return shift != old
    }

    private func endShiftHold() {
        shiftHeld = false
        typedWhileHeld = false
    }

    /// 长按退格的一次连删脉冲。返回需要删除的字符数（0/1）。
    @discardableResult
    public func handleDeleteRepeat(at time: TimeInterval = KeyboardInputEngine.currentTime()) -> Int {
        1
    }

    /// 回到初始状态（字母页、shift 关闭）。
    public func reset() {
        page = .letters
        shift = .off
        lastShiftTap = -1
        autoShift = false
        cancelledAutoShift = false
        position = nil
        spentPosition = nil
        endShiftHold()
    }

    private func setPage(_ newPage: KeyboardPage, into event: inout InputEvent) {
        guard newPage != page else { return }
        page = newPage
        event.pageChanged = true
        endShiftHold()
        if shift != .off {
            shift = .off
            autoShift = false
            event.shiftChanged = true
        }
    }

    /// 单调时钟：进程内可用于默认时间戳。
    public static func currentTime() -> TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }
}
