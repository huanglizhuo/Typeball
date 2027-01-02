import UIKit

/// Modular mechanical typewriter keybed with a moving type element.
public final class MechanicalKeyboardView: UIView {

    // MARK: - Public API

    public var rows: [[(id: String, label: String)]] = [] {
        didSet {
            let nextWheel = Self.wheel(for: rows)
            let nextPage: KeyboardPage = nextWheel == .numbers ? .numbers : nextWheel == .symbols ? .symbols : .letters
            let pageChanged = nextPage != currentPage
            currentPage = nextPage
            if pageChanged { endErase() }
            // 长按换走的球，换页时也要回来。
            if nextWheel != currentWheel || selectricElement.activeWheel != nextWheel {
                currentWheel = nextWheel
                // 大小写只换球与键面：藏预览只发生在真正的换页（C）。
                if pageChanged { hideKeyPreviews() }
                selectricElement.setWheel(nextWheel, animated: window != nil && !UIAccessibility.isReduceMotionEnabled)
                if selectricElement.isAnimating { startDisplayLink() }
            }
            configureKeys()
            if SelectricLayout.Keybed.secondRowCount(for: rows) != SelectricLayout.Keybed.secondRowCount(for: oldValue)
                || nineKey != SelectricLayout.Keybed.isNineKey(oldValue) {
                superview?.setNeedsLayout()
            }
        }
    }

    public var onKey: ((String) -> Void)?
    /// Shift 键按住（true）与松开。slidToLetter：手指从 Shift 滑到了字母键上。
    var onShiftHold: ((_ held: Bool, _ slidToLetter: Bool) -> Void)?
    public var onStrike: ((String) -> Void)?
    /// 手指落在键上时回调一次（滑动、程序补打与重放不回调），在行程开始之前。
    public var onKeyContact: ((String) -> Void)?
    /// 程序补打与重放在触底时的声音回调；真实手指的触底不走这里。
    var onProgrammaticStrike: ((String) -> Void)?
    var onMechanism: ((SelectricSound) -> Void)? {
        didSet { selectricElement.onSound = onMechanism }
    }
    /// 长按退格连删脉冲，参数为手指已按住秒数。
    public var onDeleteRepeat: ((TimeInterval) -> Void)?
    public var onStrokeBegan: ((String) -> Void)?
    public var onManualTouch: (() -> Void)?
    public var onLetterContact: ((String, String?) -> Void)?
    public var onCursorMode: ((Bool) -> Void)?
    public var onCursorStep: ((Int) -> Void)?
    /// 原生二维浮点光标模式下的连续手指位移（pt）；仅在 `usesContinuousCursorDrag` 为真时触发。
    public var onCursorDrag: ((CGVector) -> Void)?
    /// 为真时非删除光标拖动走连续 `onCursorDrag`，跳过 12 pt 离散步进（主 App 试打页）。
    var usesContinuousCursorDrag = false
    /// R63 删除模式进出；模式里字球的每一步走 onEraseStep（负删、正放回），不走光标回调。
    public var onEraseMode: ((Bool) -> Void)?
    public var onEraseStep: ((Int) -> Void)?
    /// R68 越出滑轨端点按住时的删字/放回：方向与从第一步算起的停留时间，一次几个字由控制器定。
    public var onEraseHold: ((_ direction: Int, _ heldFor: TimeInterval) -> Void)?
    private(set) var isErasing = false
    static let eraseTapDuration: TimeInterval = 0.25
    static let eraseTapGap: TimeInterval = 0.3
    var eraseIdleDelay: TimeInterval = 3
    /// 够格当第一下的那次单点抬起的时间。
    private var eraseTapAt: TimeInterval?
    private var eraseIdleTimer: Timer?
    /// R28 长按字母输入符号（设置开关）：开着时字母键面带小提示。
    var holdForSymbols = false { didSet { if holdForSymbols != oldValue { configureKeys() } } }
    var numberHintsOnly = false { didSet { if numberHintsOnly != oldValue { configureKeys() } } }
    var showsLoupe: Bool {
        get { selectric.showsLoupe }
        set { selectric.showsLoupe = newValue }
    }
    func trimWheels() { selectric.trimWheels() }
    func releaseTravelFrames() { selectric.releaseTravelFrames() }
    var compactLandscape: Bool? {
        get { selectric.compactLandscape }
        set { selectric.compactLandscape = newValue }
    }
    var onSymbolHold: (() -> Void)?
    /// R29 在 ⌫ 上左滑：选中几个词；结束时删掉（true）或放弃。
    var onWordDelete: ((Int) -> Void)?
    var onWordDeleteEnd: ((Bool) -> Void)?
    /// R69：'1'…'9' → 球该转到的字符；没给时 '1' 不动球，其余用组内第二个字母。
    var onPredict: ((Character) -> Character?)?
    /// R69：首行 4 个键就是九宫格，识别方法同 secondRowCount。
    var nineKey: Bool { SelectricLayout.Keybed.isNineKey(rows) }

    /// 按键预览（R20）是否可以出现：设置开关与密码框，接触时询问。
    var allowsKeyPreview: () -> Bool = { true }
    var isSecureField = false {
        didSet {
            guard oldValue != isSecureField else { return }
            selectricElement.secure = isSecureField
            rebuildAccessibilityElements()
            if isSecureField { hideKeyPreviews() } else { updateVisibleKeyPreviews() }
        }
    }
    /// 读屏激活会合成一次触摸，那时不出预览。
    var assistiveTouchRunning: () -> Bool = { UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning }
    /// 复用的预览板；两根拇指两块，更多手指时才再添。
    private(set) var keyPreviews: [KeyPreviewView] = []

    /// R24 长按中/英键切换系统输入法；宿主不提供（试打页）就没有长按。
    var onLanguageLongPress: (() -> Void)? {
        didSet { rebuildAccessibilityElements() }
    }

    public let inputModeButton = UIButton(type: .custom)

    private var sideKey = SelectricSideKey.globe
    private var language = InputLanguage.english
    private var returnLegend = "⏎"

    func setReturnLegend(_ label: String) {
        guard returnLegend != label else { return }
        returnLegend = label
        configureKeys()
    }

    func setSideKey(_ key: SelectricSideKey) {
        guard sideKey != key else { return }
        sideKey = key
        if key != .globe { releaseInputMode() }
        inputModeButton.isHidden = key != .globe
        selectric.sideKey = key
        configureKeys()
        setNeedsLayout()
    }

    func setLanguage(_ language: InputLanguage) {
        guard self.language != language else { return }
        self.language = language
        configureKeys()
    }

    // The language key is an ordinary key standing in the globe's slot, so
    // hit testing, travel and accessibility need no special case for it.
    private func configureKeys() {
        guard !rows.isEmpty else { return }
        var next = rows.flatMap { $0 }
        if sideKey == .language, let slot = next.firstIndex(where: { $0.id == FunctionKeyID.nextKeyboard }) {
            next[slot] = (FunctionKeyID.language, language == .chinese ? "En" : String(localized: "中"))
        }
        // 空格键面写当前语言（R26.2）；其余键面由 rows 给出，与 id 一致。
        next = next.map { $0.id == FunctionKeyID.space ? ($0.id, language == .chinese ? String(localized: "中文") : String(localized: "英文")) : $0 }
        next = next.map { $0.id == FunctionKeyID.return ? ($0.id, returnLegend) : $0 }
        let nextHints: [String: String]
        if !holdForSymbols {
            nextHints = [:]
        } else if numberHintsOnly {
            nextHints = KeyboardLayout.holdSymbols(language: language).filter {
                $0.value.count == 1 && $0.value.first?.isNumber == true
            }
        } else {
            nextHints = KeyboardLayout.holdSymbols(language: language)
        }
        let secondRowCount = SelectricLayout.Keybed.secondRowCount(for: rows)
        let nineKey = self.nineKey
        let unchanged = next.count == flatKeys.count
            && secondRowCount == selectric.secondRowCount
            && nineKey == selectric.nineKey
            && zip(next, flatKeys).allSatisfy { $0.id == $1.id && $0.label == $1.label }
            && nextHints == selectric.hints
        flatKeys = next
        selectric.hints = nextHints
        guard !unchanged else { return }
        selectric.configure(flatKeys, secondRowCount: secondRowCount, nineKey: nineKey)
        rebuildAccessibilityElements()
    }

    public var hasPendingReplayImpact: Bool {
        activeStrokes.contains { $0.impact != nil && !$0.strikeFired }
    }

    // MARK: - Rendering State

    private var currentPage = KeyboardPage.letters
    private var currentWheel: TypeWheel?
    private var flatKeys: [(id: String, label: String)] = []

    private let selectric = SelectricKeybedView()
    private var selectricElement: SelectricElement { selectric.element }
    private var caretFraction: CGFloat = 0
    private var shiftState: ShiftState = .off

    func setShiftState(_ state: ShiftState) {
        guard shiftState != state else { return }
        shiftState = state
        selectric.setShiftState(state)
        rebuildAccessibilityElements()
    }

    // MARK: - Interaction & Animation State

    private final class KeyStroke {
        let slot: Int
        let keyID: String
        var depth: CGFloat = 0
        var travelProgress: Double = 0
        var releaseOrigin: CGFloat?
        var target: CGFloat = 1
        var released = false
        var strikeFired = false
        var ballKey: String
        var selectsDie = true
        var keyCommitted = false
        var repeatFired = false
        var isProgrammatic = false
        var speed: Double = 1.0
        var impact: (() -> Void)?
        var repeatTimer: Timer?
        let beganAt: CFTimeInterval = CACurrentMediaTime()
        var cursorTimer: Timer?
        var inCursorMode = false
        var lastCursorX: CGFloat = 0
        var lastCursorY: CGFloat = 0
        var lastCursorTime: TimeInterval = 0
        var cursorRemainder: CGFloat = 0
        var neighborID: String?
        /// This finger has already pressed Shift; sliding back must not press it again.
        var pressedShift = false
        var holdsShift = false
        var preview: KeyPreviewView?
        /// A held Shift may still slide to another key until a second finger lands.
        var slidable = false
        var holdTimer: Timer?
        /// 按下事件的时间。
        var pressedAt: TimeInterval = 0
        /// 长按到时间后，抬起时代替字母上屏的符号。
        var symbol: String?
        /// R69：球上有这根手指的预览（字符，或长按出的符号），抬起时要收掉。
        var showsOnBall: Bool { ballKey.count == 1 || symbol != nil }
        /// 手指直接落在这个键上，不是从别处滑来。
        var startedByTouch = false
        /// R29 已进入按词删除时选中的词数。
        var wordDelete: Int?
        /// 球头拖拽移光标：记录起点以让 carriage 1:1 跟手。
        var dragsTypeball = false
        var dragStartX: CGFloat = 0
        var dragStartFraction: CGFloat = 0
        /// R69.5：左列键没有槽（slot -1）：下沉的是这个帽；读法没有球上的字，抬手做这个动作。
        var cap: SelectricKeycapView?
        var action: (() -> Void)?
        /// 越出滑轨端点的方向：-1 左、+1 右、0 在滑轨内；非 0 时按这里复用 holdTimer 做光标连步。
        var overdragDirection = 0
        /// R68 越出端点后第一步的时刻，之后的停留时间从这里算。
        var overdragFirstStepAt: CFTimeInterval = 0
        /// R63：这根手指在删字；进入模式的那一下；走过格。
        var erases = false
        var entersErase = false
        var stepped = false

        init(slot: Int, keyID: String, ballKey: String? = nil) {
            self.slot = slot
            self.keyID = keyID
            self.ballKey = ballKey ?? keyID
            // 补打与重放给的球字（大写、换行）只给球看；走格仍按键 id。
            ballIsGiven = ballKey != nil
        }
        let ballIsGiven: Bool

        func cancelTimers() {
            repeatTimer?.invalidate()
            repeatTimer = nil
            cursorTimer?.invalidate()
            cursorTimer = nil
            holdTimer?.invalidate()
            holdTimer = nil
        }
    }

    private var activeStrokes: [KeyStroke] = []
    private weak var inputModeStroke: KeyStroke?
    private var touchStrokes: [ObjectIdentifier: KeyStroke] = [:]
    private var displayLink: CADisplayLink?
    private var touchPendingFirstFrame = false
    private var lastTick: CFTimeInterval = 0

    private static let pressDuration: CFTimeInterval = 0.055
    private static let releaseDuration: CFTimeInterval = 0.075
    private static let selectricReturnDuration: CFTimeInterval = 0.166
    private static let deleteRepeatDelay: TimeInterval = 0.42
    private static let deleteRepeatInterval: TimeInterval = 0.085
    private static let cursorHoldDelay: TimeInterval = 0.34
    private static let languageHoldDelay: TimeInterval = 0.5
    private static let cursorStepPoints: CGFloat = 12
    private static let overdragRepeatDelay: TimeInterval = 0.26
    private static let overdragRepeatInterval: TimeInterval = 0.05
    private static let symbolHoldDelay: TimeInterval = 0.4
    private static let wordDeleteSlop: CGFloat = 8

    // MARK: - Init

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        isOpaque = false
        backgroundColor = .clear
        isAccessibilityElement = false

        selectric.followCaret(caretFraction, animated: false)
        addSubview(selectric)

        inputModeButton.accessibilityLabel = String(localized: "切换键盘")
        inputModeButton.accessibilityIdentifier = "mechanical.key.nextKeyboard"
        inputModeButton.backgroundColor = .clear
        inputModeButton.addTarget(self, action: #selector(contactInputMode), for: .touchDown)
        inputModeButton.addTarget(self, action: #selector(pressInputMode), for: [.touchDown, .touchDragEnter])
        inputModeButton.addTarget(self, action: #selector(releaseInputMode),
                                  for: [.touchUpInside, .touchUpOutside, .touchDragExit, .touchCancel])
        addSubview(inputModeButton)
        // 在字球、键帽之上；候选网格和设置面板盖在整个键区之上。
        keyPreviews = [KeyPreviewView(), KeyPreviewView()]
        keyPreviews.forEach(addSubview)

        selectric.configure(flatKeys, secondRowCount: SelectricLayout.Keybed.secondRowCount(for: rows))
    }

    public required init?(coder: NSCoder) { fatalError() }

    deinit {
        displayLink?.invalidate()
        for stroke in activeStrokes { stroke.cancelTimers() }
    }

    // MARK: - Layout

    public override func layoutSubviews() {
        super.layoutSubviews()
        selectric.frame = bounds
        selectric.layoutIfNeeded()

        // R69.12：侧键（地球 / 中英）在九宫格里是底行第 4 键。
        if let sideRect = slotRect(at: selectric.layout.sideKeySlot) {
            inputModeButton.frame = sideRect
        }
        rebuildAccessibilityElements()
        // 尺寸没变就不重排浮窗：字车移动不动它（R57）。
        if bounds.size != laidOutSize {
            laidOutSize = bounds.size
            updateVisibleKeyPreviews()
        }
    }
    private var laidOutSize = CGSize.zero

    /// 测试观察字球的位置（R34）。
    var onFollowCaret: ((CGFloat) -> Void)?
    private var displayedCaretFraction: CGFloat = 0

    func followCaret(_ fraction: CGFloat, animated: Bool) {
        onFollowCaret?(fraction)
        caretFraction = min(1, max(0, fraction))
        // 手指拖着球头时 carriage 跟手走，只记录控制器回报的目标比例，不抢走球头。
        guard !touchStrokes.values.contains(where: { $0.dragsTypeball }) else { return }
        displayedCaretFraction = caretFraction
        selectric.followCaret(caretFraction, animated: animated)
        if selectric.isAnimating { startDisplayLink() }
    }

    private func moveCarriageWithFinger(_ fraction: CGFloat) {
        displayedCaretFraction = min(1, max(0, fraction))
        selectric.followDragFraction(displayedCaretFraction)
    }

    var paneBounds: CGRect { selectric.paneBounds }
    var loupeBounds: CGRect { selectric.loupeBounds }
    var railTrack: CGFloat { selectric.layout.carriage(at: 1).midX - selectric.layout.carriage(at: 0).midX }

    func clearPrintedDie() {
        selectricElement.clearPrintedDie(at: CACurrentMediaTime())
        startDisplayLink()
    }

    /// 测试观察拖动时字球指向的文字（R62）。
    var onCursorCharacter: ((String?) -> Void)?
    /// 键帽要的那只球；自动大写会换它。
    var ballWheel: TypeWheel { selectricElement.pageWheel }

    func showCursorCharacter(context: String?) {
        onCursorCharacter?(context)
        selectricElement.showCursorCharacter(context: context, at: CACurrentMediaTime())
        startDisplayLink()
    }

    /// 球头可抓取热区：球体外沿略外扩并限制在球头槽内，不抢占首行键位。
    private var typeballGrabRect: CGRect {
        let rect = selectric.loupeBounds.insetBy(dx: -6, dy: -4)
        let bay = selectric.layout.bay
        let x = max(rect.minX, bay.minX), y = max(rect.minY, bay.minY)
        let w = min(rect.maxX, bay.maxX) - x, h = min(rect.maxY, bay.maxY) - y
        return w > 0 && h > 0 ? CGRect(x: x, y: y, width: w, height: h) : .zero
    }

    /// 测试观察字球的退格调用（R33）。
    var onBackspace: ((String?) -> Void)?

    func backspace(context: String?) {
        onBackspace?(context)
        selectric.element.backspace(context: context, at: CACurrentMediaTime())
        startDisplayLink()
    }

    // MARK: - Coordinate Mapping

    private func slotRect(at slot: Int) -> CGRect? {
        let keys = selectric.layout.keys
        return keys.indices.contains(slot) ? keys[slot] : nil
    }

    private func hitTestSlot(at point: CGPoint) -> (slot: Int, neighbor: String?)? {
        guard let slot = selectric.layout.hit(point) else { return nil }
        return (slot, neighbor(for: slot, x: point.x))
    }

    private static func isLetterKey(_ id: String) -> Bool {
        id.count == 1 && id.first.map { $0.isASCII && $0.isLetter } == true
    }

    /// R69：九宫格的字母键滑键时与字母同样对待（给按住的 Shift）；邻键纠错仍只算 a–z。
    private static func typesLetter(_ id: String) -> Bool {
        isLetterKey(id) || NineKey.digit(id).map { $0 > "1" } == true
    }

    /// R69：这个键落指时字球转到的字符；单字符键是自己，'1' 由试算给出（顿号或隔音符）。
    private func ballCharacter(for keyID: String) -> String? {
        guard let digit = NineKey.digit(keyID) else { return keyID.count == 1 ? keyID : nil }
        if let predicted = onPredict?(digit) { return String(predicted) }
        return NineKey.groups[digit].flatMap { $0.count > 1 ? String($0[$0.index(after: $0.startIndex)]) : nil }
    }

    private func neighbor(for slot: Int, x: CGFloat) -> String? {
        guard flatKeys.indices.contains(slot), let face = slotRect(at: slot),
              Self.isLetterKey(flatKeys[slot].id) else { return nil }
        let offset = (x - face.midX) / max(1, face.width / 2)
        guard abs(offset) > 0.45,
              let row = selectric.layout.slotRanges.first(where: { $0.contains(slot) }),
              let index = row.firstIndex(of: slot),
              row.indices.contains(index + (offset < 0 ? -1 : 1)) else { return nil }
        let adjacent = row[index + (offset < 0 ? -1 : 1)]
        guard flatKeys.indices.contains(adjacent), Self.isLetterKey(flatKeys[adjacent].id) else { return nil }
        return flatKeys[adjacent].id
    }

    // MARK: - Programmatic Playback & Completion

    func animateCompletionCharacter(_ character: Character) {
        let keyID: String
        if character.isNewline { keyID = FunctionKeyID.return }
        else if character == " " { keyID = FunctionKeyID.space }
        else { keyID = String(character).lowercased() }
        animateKey(keyID, ballKey: String(character), impact: {})
    }

    func animateKey(_ id: String, ballKey: String? = nil, speed: Double = 1.0, impact: @escaping () -> Void) {
        // R69：九宫格里字母所在的键（空格上屏后敲的那个）：这页上没有这个键就走它那一组的键。
        let slot = flatKeys.firstIndex { $0.id == id } ?? groupSlot(id)
        guard let slot else {
            onStrokeBegan?(id)
            onProgrammaticStrike?(id)
            onStrike?(id)
            impact()
            return
        }
        // R69：九宫格的键转到的字符由试算给出，不是键 id。
        let stroke = KeyStroke(slot: slot, keyID: id, ballKey: ballKey ?? ballCharacter(for: id) ?? id)
        stroke.isProgrammatic = true
        stroke.speed = max(0.25, speed)
        stroke.impact = impact
        beginStroke(stroke)
    }

    /// R69：字母 id 在九宫格里所在的键的槽；这页上没有那个键返回 nil。
    private func groupSlot(_ id: String) -> Int? {
        guard id.count == 1, let letter = id.lowercased().first,
              let key = NineKey.groups.first(where: { $0.value.contains(letter) })?.key else { return nil }
        return flatKeys.firstIndex { $0.id == NineKey.id(key) }
    }

    /// R69.5：左列键落指。标点当作 26 键的同一个标点键（接触、转球、击打、onKey）；有 action 的是读法：
    /// 只下沉和出接触声，抬手才做。返回的闭包抬手（true）或取消（false）；已经作废的不再理会。
    func pressStripKey(_ cap: SelectricKeycapView, id: String, sound: String? = nil,
                       action: (() -> Void)? = nil) -> (Bool) -> Void {
        let now = CACurrentMediaTime()
        onManualTouch?()
        commitHeldStrokes(at: now)
        endErase()
        let stroke = KeyStroke(slot: -1, keyID: id, ballKey: action == nil ? id : "")
        stroke.cap = cap
        stroke.action = action
        stroke.strikeFired = action != nil
        stroke.pressedAt = now
        onKeyContact?(sound ?? id)
        beginStroke(stroke)
        return { [weak self, weak stroke] commit in
            guard let self, let stroke, !stroke.released else { return }
            releaseStroke(stroke, commit: commit)
        }
    }

    func makeStripCap() -> SelectricKeycapView { selectric.makeStripCap() }

    private func beginStroke(_ stroke: KeyStroke) {
        activeStrokes.append(stroke)
        onStrokeBegan?(stroke.keyID)
        if stroke.isProgrammatic {
            stroke.selectsDie = selectricElement.select(stroke.ballKey, at: CACurrentMediaTime(), speed: stroke.speed)
        } else if stroke.ballKey.count == 1 {
            // R69.5：左列的 ：； 不在九宫格球上，换到带它的球；下一个字母键的预览自会换回。
            selectricElement.preview(stroke.ballKey, at: CACurrentMediaTime(), speed: stroke.speed,
                                     anyWheel: stroke.cap != nil)
            stroke.selectsDie = true
        } else {
            stroke.selectsDie = false
        }
        if !stroke.isProgrammatic {
            showKeyPreview(stroke)
            if stroke.keyID == FunctionKeyID.delete { scheduleDeleteRepeat(for: stroke) }
            if stroke.keyID == FunctionKeyID.space { scheduleCursorMode(for: stroke) }
            if stroke.keyID == FunctionKeyID.language, onLanguageLongPress != nil { scheduleLanguageHold(for: stroke) }
            if holdForSymbols, stroke.cap == nil, let symbol = KeyboardLayout.holdSymbols(language: language)[stroke.keyID] {
                scheduleSymbolHold(symbol, for: stroke)
            }
        }
        startDisplayLink()
    }

    func cancelPlayback() {
        var changed = false
        for stroke in activeStrokes where stroke.isProgrammatic {
            stroke.impact = nil
            stroke.target = 0
            stroke.released = true
            changed = true
        }
        if changed { startDisplayLink() }
    }

    // MARK: - 按键预览（R20）

    /// 只给打出一个可见字符的键；内容就是此刻键面上的字。
    /// R69.6：九宫格的板子大字是字球为这根手指转到的字母（大写），下方小字是整组；长按出的符号顶替它。
    private func plate(for stroke: KeyStroke) -> (text: String, group: String?)? {
        guard flatKeys.indices.contains(stroke.slot) else { return nil }
        let key = flatKeys[stroke.slot]
        if let symbol = stroke.symbol { return (symbol, nil) }
        guard NineKey.digit(key.id) != nil else { return key.id.count == 1 ? (key.label, nil) : nil }
        guard stroke.ballKey.count == 1, let ball = stroke.ballKey.first else { return nil }
        // '1' 只有大字。
        return (String(ball).uppercased(), NineKey.digit(key.id) == "1" ? nil : key.label)
    }

    private func showKeyPreview(_ stroke: KeyStroke) {
        guard let plate = plate(for: stroke) else { return }
        presentKeyPreview(plate.text, group: plate.group, for: stroke)
    }

    private func presentKeyPreview(_ text: String, group: String?, for stroke: KeyStroke) {
        // R69.6：九宫格横屏不出预览板。
        guard !isSecureField, !(nineKey && selectric.layout.compactLandscape), flatKeys.indices.contains(stroke.slot),
              let face = slotRect(at: stroke.slot), allowsKeyPreview(), !assistiveTouchRunning() else { return }
        let preview: KeyPreviewView
        if let free = keyPreviews.first(where: \.isHidden) {
            preview = free
        } else {
            preview = KeyPreviewView()
            keyPreviews.append(preview)
            addSubview(preview)
        }
        preview.show(text, group: group, in: keyPlate(over: face))
        stroke.preview = preview
    }

    /// 键区与容器同宽，顶边就是候选栏下沿。避让字车终点处的玻璃窗（R57）。
    private func keyPlate(over face: CGRect) -> CGRect {
        SelectricLayout.keyPreviewFrame(key: face, containerWidth: bounds.width, barBottom: 0,
                                        pane: showsLoupe ? selectric.finalPaneBounds : .null)
    }

    /// 只在键区尺寸或安全状态变化时重排；字车移动不动浮窗。
    private func updateVisibleKeyPreviews() {
        guard !isSecureField else { return }
        for stroke in activeStrokes {
            guard let preview = stroke.preview, !preview.isHidden,
                  flatKeys.indices.contains(stroke.slot), let face = slotRect(at: stroke.slot) else { continue }
            preview.show(preview.label.text ?? flatKeys[stroke.slot].label, group: preview.group.text,
                         in: keyPlate(over: face))
        }
    }

    private func hideKeyPreview(_ stroke: KeyStroke) {
        stroke.preview?.isHidden = true
        stroke.preview = nil
    }

    /// 键盘收起、换页、键区被盖住时。手指仍按着，抬起照常处理。
    func hideKeyPreviews() {
        activeStrokes.forEach(hideKeyPreview)
    }

    public override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            endErase()
            hideKeyPreviews()
        }
    }

    // MARK: - Touch Handling

    /// 键区被别的界面盖住：按着的手指作废，之后抬起不再打字。
    func cancelTouches() {
        endErase()
        for stroke in touchStrokes.values { liftStroke(stroke, commit: false) }
        touchStrokes.removeAll()
    }

    /// 手指离开或作废：光标模式先退出，且不打字。
    private func liftStroke(_ stroke: KeyStroke, commit: Bool) {
        // 先在 touchStrokes 之外判断剩余球头拖拽：调用方随后才移除字典项。
        let otherBallDrags = touchStrokes.values.contains { $0 !== stroke && $0.dragsTypeball }
        if stroke.dragsTypeball, !otherBallDrags {
            stroke.dragsTypeball = false
            // 正常松手停在手指对应的滑轨位置，取消才回控制器光标位置。
            let target = commit ? displayedCaretFraction : caretFraction
            displayedCaretFraction = target
            selectric.followCaret(target, animated: true)
            if selectric.isAnimating { startDisplayLink() }
        }
        let cursor = stroke.inCursorMode
        if cursor {
            stroke.inCursorMode = false
            if !stroke.erases { onCursorMode?(false) }
        }
        releaseStroke(stroke, commit: commit && !cursor)
    }

    // MARK: R63 删除模式

    /// 唯一的出口：玻璃窗边、计时器、按着的手指和控制器一起复原。
    public func endErase() {
        eraseTapAt = nil
        guard isErasing else { return }
        isErasing = false
        eraseIdleTimer?.invalidate()
        eraseIdleTimer = nil
        // 还按着字球的手指到抬起前不再起作用。
        for stroke in touchStrokes.values where stroke.erases {
            stroke.cancelTimers()
            stroke.inCursorMode = false
            if stroke.dragsTypeball {
                stroke.dragsTypeball = false
                displayedCaretFraction = caretFraction
                selectric.followCaret(caretFraction, animated: true)
                startDisplayLink()
            }
        }
        selectric.erasing = false
        onEraseMode?(false)
    }

    private func ballStep(_ stroke: KeyStroke, _ steps: Int) {
        stroke.stepped = true
        (stroke.erases ? onEraseStep : onCursorStep)?(steps)
    }

    /// 字球上的手指抬起（未作废）：单点备作第一下；删除模式里决定退出还是等 3 s。
    private func ballLifted(_ stroke: KeyStroke, at time: TimeInterval) {
        let tap = !stroke.stepped && time - stroke.pressedAt <= Self.eraseTapDuration
        guard stroke.erases else {
            if tap, touchStrokes.isEmpty, inputModeStroke == nil { eraseTapAt = time }
            return
        }
        guard isErasing else { return }
        if stroke.stepped || (tap && !stroke.entersErase) { return endErase() }
        eraseIdleTimer = Self.commonTimer(eraseIdleDelay) { [weak self] _ in
            self?.endErase()
        }
    }

    @objc private func contactInputMode() {
        onKeyContact?(FunctionKeyID.nextKeyboard)
    }

    // The host handles the keyboard switch. Only animate the cap here.
    @objc private func pressInputMode(_ sender: UIControl, event: UIEvent?) {
        guard inputModeStroke == nil,
              let slot = flatKeys.firstIndex(where: { $0.id == FunctionKeyID.nextKeyboard }) else { return }
        let stroke = KeyStroke(slot: slot, keyID: FunctionKeyID.nextKeyboard)
        stroke.keyCommitted = true
        stroke.strikeFired = true
        endErase()
        commitHeldStrokes(at: event?.timestamp ?? CACurrentMediaTime())
        inputModeStroke = stroke
        activeStrokes.append(stroke)
        startDisplayLink()
    }

    @objc private func releaseInputMode() {
        guard let stroke = inputModeStroke else { return }
        inputModeStroke = nil
        releaseStroke(stroke, commit: false)
    }

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        onManualTouch?()
        // The set is unordered; fingers that arrive together go by time, then left to right.
        let ordered = touches.sorted {
            ($0.timestamp, $0.location(in: self).x) < ($1.timestamp, $1.location(in: self).x)
        }
        for touch in ordered {
            // Committing may change the page, so hit testing comes after it.
            commitHeldStrokes(at: touch.timestamp)
            let pt = touch.location(in: self)
            if typeballGrabRect.contains(pt) {
                // 拖拽球头移光标：不进 activeStrokes、不出预览也不击字，直接走光标步进管线。
                let stroke = KeyStroke(slot: 0, keyID: "typeballCursor")
                stroke.keyCommitted = true
                stroke.strikeFired = true
                stroke.inCursorMode = true
                stroke.dragsTypeball = true
                stroke.dragStartX = pt.x
                stroke.dragStartFraction = displayedCaretFraction
                stroke.lastCursorX = pt.x
                stroke.lastCursorY = pt.y
                stroke.lastCursorTime = touch.timestamp
                stroke.pressedAt = touch.timestamp
                let alone = touchStrokes.isEmpty && inputModeStroke == nil
                if !alone { endErase() }
                // R63.1：单点抬起后 0.3 s 内再按，按下即进入。
                if alone, !isErasing, let tap = eraseTapAt, touch.timestamp - tap <= Self.eraseTapGap {
                    stroke.entersErase = true
                }
                eraseTapAt = nil
                stroke.erases = isErasing || stroke.entersErase
                touchStrokes[ObjectIdentifier(touch)] = stroke
                selectric.followDragFraction(displayedCaretFraction)
                if !stroke.erases {
                    onCursorMode?(true)
                    continue
                }
                eraseIdleTimer?.invalidate()
                eraseIdleTimer = nil
                if stroke.entersErase {
                    isErasing = true
                    selectric.erasing = true
                    onEraseMode?(true)
                }
                continue
            }
            guard let hit = hitTestSlot(at: pt), flatKeys.indices.contains(hit.slot) else { continue }
            let key = flatKeys[hit.slot]
            if key.id == FunctionKeyID.nextKeyboard { continue }
            endErase()

            let stroke = KeyStroke(slot: hit.slot, keyID: key.id, ballKey: ballCharacter(for: key.id) ?? key.id)
            stroke.neighborID = hit.neighbor
            stroke.lastCursorX = pt.x
            stroke.lastCursorY = pt.y
            stroke.lastCursorTime = touch.timestamp
            stroke.startedByTouch = true
            stroke.pressedAt = touch.timestamp
            touchStrokes[ObjectIdentifier(touch)] = stroke
            KeyboardPerfTrace.shared.mark(.touch)
            touchPendingFirstFrame = true
            onKeyContact?(key.id)
            beginStroke(stroke)
            if stroke.keyID == FunctionKeyID.shift {
                stroke.slidable = true
                pressShift(stroke)
            }
        }
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let tid = ObjectIdentifier(touch)
            guard let stroke = touchStrokes[tid] else { continue }
            let pt = touch.location(in: self)

            // 删除模式中途结束后，字球上的手指不再起作用。
            if stroke.erases && !stroke.inCursorMode { continue }
            if stroke.inCursorMode {
                let dx = pt.x - stroke.lastCursorX
                let dy = pt.y - stroke.lastCursorY
                let dt = touch.timestamp - stroke.lastCursorTime
                stroke.lastCursorX = pt.x
                stroke.lastCursorY = pt.y
                stroke.lastCursorTime = touch.timestamp
                if !stroke.erases && usesContinuousCursorDrag {
                    if dx != 0 || dy != 0 {
                        stroke.stepped = true
                        onCursorDrag?(CGVector(dx: dx, dy: dy))
                    }
                } else if stroke.erases {
                    stroke.cursorRemainder += dx
                    let steps = Int((stroke.cursorRemainder / Self.cursorStepPoints).rounded(.toNearestOrEven))
                    if steps != 0 {
                        stroke.cursorRemainder -= CGFloat(steps) * Self.cursorStepPoints
                        ballStep(stroke, steps)
                    }
                } else {
                    // 键盘扩展横向拖动：慢拖 12 pt 精准逐字，快拖平滑加速（最高 2.5 倍）。
                    let gainX: CGFloat
                    if dt > 0.002 && dt < 0.15 {
                        let speed = abs(dx) / CGFloat(dt)
                        let ramp = min(1, max(0, (speed - 220) / 680))
                        gainX = 1 + 1.5 * ramp
                    } else {
                        gainX = 1
                    }
                    stroke.cursorRemainder += dx * gainX
                    // Keep the fractional displacement so a 32 pt drag snaps to the
                    // nearest of the 12 pt caret stops, regardless of event frequency.
                    let steps = Int((stroke.cursorRemainder / Self.cursorStepPoints).rounded(.toNearestOrEven))
                    if steps != 0 {
                        stroke.cursorRemainder -= CGFloat(steps) * Self.cursorStepPoints
                        ballStep(stroke, steps)
                    }
                }
                if stroke.dragsTypeball {
                    let track = max(1, railTrack)
                    let raw = stroke.dragStartFraction + (pt.x - stroke.dragStartX) / track
                    // R48 行程由滑动玻璃窗定：端点硬停；越过端点按住仍继续移动光标。
                    moveCarriageWithFinger(raw)
                    updateOverdragRepeat(stroke, direction: raw > 1 ? 1 : (raw < 0 ? -1 : 0))
                }
                continue
            }

            // A Shift that is modifying another finger's letters stays held wherever it drifts.
            if stroke.holdsShift && !stroke.slidable { continue }

            // R29：连删开始前从 ⌫ 向左滑出容差，就按词选择；之后不再换键。
            if stroke.keyID == FunctionKeyID.delete, stroke.startedByTouch, !stroke.repeatFired,
               let face = slotRect(at: stroke.slot) {
                let past = face.minX - Self.wordDeleteSlop - pt.x
                if past > 0, !stroke.keyCommitted {
                    stroke.cancelTimers()
                    stroke.keyCommitted = true
                    stroke.wordDelete = 0
                }
                if let old = stroke.wordDelete {
                    let count = SelectricLayout.wordDeleteCount(past: past)
                    if count != old {
                        stroke.wordDelete = count
                        onWordDelete?(count)
                    }
                    continue
                }
            }

            // 8 pt 容差内留在原键；滑出左、右、下沿保留最后的键，向上进球头区才取消。
            if selectric.layout.holds(stroke.slot, at: pt) {
                if stroke.keyID == FunctionKeyID.space {
                    stroke.lastCursorX = pt.x
                    stroke.lastCursorY = pt.y
                    stroke.lastCursorTime = touch.timestamp
                }
                continue
            }
            let targetSlot: Int
            if let slot = selectric.layout.hit(pt), flatKeys.indices.contains(slot) {
                targetSlot = slot
            } else if pt.y >= selectric.layout.bay.maxY {
                continue
            } else {
                releaseStroke(stroke, commit: false)
                touchStrokes.removeValue(forKey: tid)
                continue
            }

            if targetSlot != stroke.slot && (!stroke.keyCommitted || stroke.slidable) {
                // Retarget to neighbor key
                let key = flatKeys[targetSlot]
                releaseStroke(stroke, commit: false, slidToLetter: Self.typesLetter(key.id))
                if key.id == FunctionKeyID.nextKeyboard {
                    touchStrokes.removeValue(forKey: tid)
                    continue
                }
                let next = KeyStroke(slot: targetSlot, keyID: key.id, ballKey: ballCharacter(for: key.id) ?? key.id)
                next.neighborID = neighbor(for: targetSlot, x: pt.x)
                next.lastCursorX = pt.x
                next.lastCursorY = pt.y
                next.lastCursorTime = touch.timestamp
                next.pressedAt = touch.timestamp
                touchStrokes[tid] = next
                beginStroke(next)
                next.pressedShift = stroke.pressedShift
                if next.pressedShift && next.keyID == FunctionKeyID.shift {
                    next.keyCommitted = true
                    next.holdsShift = true
                    next.slidable = true
                    onShiftHold?(true, false)
                }
            }
        }
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let stroke = touchStrokes.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            dropEarlySymbol(stroke, at: touch.timestamp)
            let ball = stroke.keyID == "typeballCursor" && stroke.inCursorMode
            liftStroke(stroke, commit: !stroke.repeatFired)
            if ball { ballLifted(stroke, at: touch.timestamp) }
        }
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        endErase()
        for touch in touches {
            guard let stroke = touchStrokes.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            liftStroke(stroke, commit: false)
        }
    }

    private func fireStrike(_ stroke: KeyStroke, at now: CFTimeInterval) {
        stroke.strikeFired = true
        // R69：九宫格的键球上有字时，同打印键一样走格。
        selectric.prepareFeed(for: stroke.ballIsGiven ? stroke.keyID
                                                      : (stroke.ballKey.count == 1 ? stroke.ballKey : stroke.keyID))
        if stroke.isProgrammatic { onProgrammaticStrike?(stroke.keyID) }
        onStrike?(stroke.keyID)
        if stroke.selectsDie { selectricElement.strike(at: now) }
    }

    private func commitKey(_ stroke: KeyStroke) {
        stroke.keyCommitted = true
        if stroke.showsOnBall { selectricElement.finishPreview(commit: true, at: CACurrentMediaTime()) }
        if let action = stroke.action {
            action()
            return
        }
        if stroke.keyID == FunctionKeyID.return {
            selectricElement.select(stroke.keyID, at: CACurrentMediaTime())
        }
        if let symbol = stroke.symbol {
            selectric.prepareFeed(for: symbol)
            selectricElement.strike(at: CACurrentMediaTime())
            onKey?(symbol)
            return
        }
        if Self.isLetterKey(stroke.keyID) {
            onLetterContact?(stroke.keyID, stroke.neighborID)
        }
        onKey?(stroke.keyID)
    }

    private func pressShift(_ stroke: KeyStroke) {
        stroke.pressedShift = true
        stroke.holdsShift = true
        commitKey(stroke)
        onShiftHold?(true, false)
    }

    private func endWordDelete(_ stroke: KeyStroke, commit: Bool) {
        guard stroke.wordDelete != nil else { return }
        stroke.wordDelete = nil
        onWordDeleteEnd?(commit)
    }

    /// 有球带这个符号才转过去（必要时换球）敲；没有就保持原样。
    private func strikeSymbol(_ symbol: String) {
        let now = CACurrentMediaTime()
        guard selectricElement.select(symbol, at: now, anyWheel: true) else { return }
        selectric.prepareFeed(for: symbol)
        selectricElement.strike(at: now)
        startDisplayLink()
    }

    private func scheduleSymbolHold(_ symbol: String, for stroke: KeyStroke) {
        stroke.holdTimer = Self.commonTimer(Self.symbolHoldDelay) { [weak self, weak stroke] _ in
            guard let self, let stroke, !stroke.released else { return }
            if let preview = stroke.preview { preview.show(symbol, in: preview.frame) }
            else if NineKey.digit(stroke.keyID) != nil {
                // R69：'1' 落指时可能还没有板子（没有试算结果），长按出数字时才有一块。
                presentKeyPreview(symbol, group: nil, for: stroke)
            }
            onSymbolHold?()
            if !stroke.keyCommitted {
                selectricElement.preview(symbol, at: CACurrentMediaTime(), anyWheel: true)
                stroke.symbol = symbol
                startDisplayLink()
            }
        }
    }

    /// R28：主线程晚到时定时器可能先走；按事件时间还不到长按时限的，仍打字母。
    private func dropEarlySymbol(_ stroke: KeyStroke, at time: TimeInterval) {
        guard stroke.symbol != nil, time - stroke.pressedAt < Self.symbolHoldDelay else { return }
        stroke.symbol = nil
        // R69：回到这根手指的字符；'1' 没有就把球交还。
        if stroke.ballKey.count == 1 {
            selectricElement.preview(stroke.ballKey, at: CACurrentMediaTime())
        } else {
            selectricElement.finishPreview(commit: false, at: CACurrentMediaTime())
        }
        startDisplayLink()
        // 预览里已经换成符号；第二指可能没按中任何键，这里要自己换回。
        let plate = plate(for: stroke)
        if let plate, let preview = stroke.preview {
            preview.show(plate.text, group: plate.group, in: preview.frame)
        } else if plate == nil {
            // R69：'1' 没有自己的字，板子收掉，不留一个不会上屏的数字。
            hideKeyPreview(stroke)
        }
    }

    /// Another key is going down: keys still under earlier fingers are typed first,
    /// in press order (the order of `activeStrokes`). Their caps stay down.
    private func commitHeldStrokes(at time: TimeInterval) {
        for stroke in activeStrokes where !stroke.released && !stroke.isProgrammatic {
            stroke.slidable = false
            endWordDelete(stroke, commit: false)
            if stroke.inCursorMode || stroke.repeatFired { continue }
            stroke.cancelTimers()
            if stroke.keyCommitted { continue }
            dropEarlySymbol(stroke, at: time)
            if !stroke.strikeFired { fireStrike(stroke, at: CACurrentMediaTime()) }
            if stroke.keyID == FunctionKeyID.shift { pressShift(stroke) } else { commitKey(stroke) }
        }
    }

    private func releaseStroke(_ stroke: KeyStroke, commit: Bool, slidToLetter: Bool = false) {
        stroke.cancelTimers()
        endWordDelete(stroke, commit: commit)
        hideKeyPreview(stroke)
        stroke.released = true
        stroke.target = 0

        if !commit, !stroke.keyCommitted, stroke.showsOnBall {
            selectricElement.finishPreview(commit: false, at: CACurrentMediaTime())
        }
        if commit {
            // A tap shorter than one display interval still depresses the face.
            if !stroke.strikeFired {
                stroke.depth = 1
                fireStrike(stroke, at: CACurrentMediaTime())
            } else if stroke.depth == 0 {
                stroke.depth = 1
            }
            if !stroke.keyCommitted { commitKey(stroke) }
        }
        if stroke.holdsShift {
            stroke.holdsShift = false
            if !activeStrokes.contains(where: \.holdsShift) { onShiftHold?(false, slidToLetter) }
        }
        startDisplayLink()
    }

    private func scheduleLanguageHold(for stroke: KeyStroke) {
        stroke.repeatTimer = Self.commonTimer(Self.languageHoldDelay) { [weak self, weak stroke] _ in
            guard let self, let stroke, !stroke.released, !stroke.keyCommitted else { return }
            // 记为已提交：抬起、滑走、另一指落下都不再切中英文。
            stroke.keyCommitted = true
            stroke.slidable = false
            self.onLanguageLongPress?()
        }
    }

    private func scheduleDeleteRepeat(for stroke: KeyStroke) {
        stroke.repeatTimer = Self.commonTimer(Self.deleteRepeatDelay) { [weak self, weak stroke] _ in
            guard let self, let stroke, !stroke.released else { return }
            stroke.repeatFired = true
            self.onDeleteRepeat?(CACurrentMediaTime() - stroke.beganAt)
            stroke.repeatTimer = Self.commonTimer(Self.deleteRepeatInterval, repeats: true) { [weak self, weak stroke] t in
                guard let self, let stroke, !stroke.released else { t.invalidate(); return }
                self.onDeleteRepeat?(CACurrentMediaTime() - stroke.beganAt)
            }
        }
    }

    /// R68.1 越出端点后每次移光标的格数：停留从第一步算起，不满 1 s 一格，不满 2 s 两格，之后四格。
    static func overdragCursorSteps(heldFor: TimeInterval) -> Int {
        heldFor < 1 ? 1 : heldFor < 2 ? 2 : 4
    }

    /// 手指越出滑轨端点并保持不动时，光标继续连步；方向切换重新计首次延迟，回到滑轨内即停。
    private func updateOverdragRepeat(_ stroke: KeyStroke, direction: Int) {
        guard direction != stroke.overdragDirection else { return }
        stroke.holdTimer?.invalidate()
        stroke.holdTimer = nil
        stroke.overdragDirection = direction
        guard direction != 0 else { return }
        stroke.holdTimer = Self.commonTimer(Self.overdragRepeatDelay) { [weak self, weak stroke] timer in
            guard let self, let stroke, !stroke.released, stroke.inCursorMode, stroke.overdragDirection != 0 else {
                timer.invalidate()
                return
            }
            // R68.1 停留时间从第一步算起。
            stroke.overdragFirstStepAt = CACurrentMediaTime()
            self.overdragStep(stroke)
            // R63.4：删字用退格连删的节奏。
            let interval = stroke.erases ? Self.deleteRepeatInterval : Self.overdragRepeatInterval
            stroke.holdTimer = Self.commonTimer(interval, repeats: true) { [weak self, weak stroke] t in
                guard let self, let stroke, !stroke.released, stroke.inCursorMode, stroke.overdragDirection != 0 else {
                    t.invalidate()
                    return
                }
                self.overdragStep(stroke)
            }
        }
    }

    /// R68 端点外的每一步：移光标按停留时间自己定量；删字只给方向和时间，几个字由控制器定。
    private func overdragStep(_ stroke: KeyStroke) {
        let heldFor = max(0, CACurrentMediaTime() - stroke.overdragFirstStepAt)
        stroke.stepped = true
        if stroke.erases { onEraseHold?(stroke.overdragDirection, heldFor) }
        else { onCursorStep?(stroke.overdragDirection * Self.overdragCursorSteps(heldFor: heldFor)) }
    }

    private func scheduleCursorMode(for stroke: KeyStroke) {
        stroke.cursorTimer = Self.commonTimer(Self.cursorHoldDelay) { [weak self, weak stroke] _ in
            guard let self, let stroke, !stroke.released else { return }
            stroke.inCursorMode = true
            self.onCursorMode?(true)
        }
    }

    private static func commonTimer(_ interval: TimeInterval, repeats: Bool = false,
                                    _ fire: @escaping @Sendable (Timer) -> Void) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: repeats, block: fire)
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    // MARK: - DisplayLink Animation Loop

    private func startDisplayLink() {
        guard displayLink == nil else { return }
        lastTick = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = min(max(now - lastTick, 1.0 / 240.0), 1.0 / 20.0)
        lastTick = now

        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        let pressDur = reduceMotion ? 0.02 : Self.pressDuration
        let releaseDur = reduceMotion ? 0.03 : Self.releaseDuration

        for stroke in activeStrokes {
            if !reduceMotion {
                if stroke.released {
                    // Slide-off and cancelled touches can return from part travel.
                    if stroke.releaseOrigin == nil {
                        stroke.releaseOrigin = stroke.depth
                        stroke.travelProgress = 0
                    }
                    let duration = stroke.keyID == FunctionKeyID.return ? 0.23 : Self.selectricReturnDuration
                    stroke.travelProgress += dt * stroke.speed / duration
                    stroke.depth = (stroke.releaseOrigin ?? 0) * SelectricMotion.release(stroke.travelProgress)
                } else {
                    stroke.travelProgress = min(1, stroke.travelProgress + dt * stroke.speed / pressDur)
                    stroke.depth = SelectricMotion.ease(stroke.travelProgress)
                }
            } else {
                let dur = (stroke.target > stroke.depth ? pressDur : releaseDur) / stroke.speed
                let step = CGFloat(dt / dur)
                if stroke.depth < stroke.target {
                    stroke.depth = min(stroke.target, stroke.depth + step)
                } else if stroke.depth > stroke.target {
                    stroke.depth = max(stroke.target, stroke.depth - step)
                }
            }

            if stroke.depth >= 0.96, !stroke.strikeFired {
                fireStrike(stroke, at: now)
                if let impact = stroke.impact {
                    stroke.impact = nil
                    impact()
                }
                if stroke.isProgrammatic {
                    stroke.released = true
                    stroke.target = 0
                }
            }
        }

        let spring = !reduceMotion
        activeStrokes.removeAll { stroke in
            guard stroke.released,
                  spring ? stroke.releaseOrigin != nil && stroke.travelProgress >= 1 : stroke.depth <= 0.001
            else { return false }
            stroke.cap?.press(0)
            return true
        }
        // 同一个帽上新的一下排在后面，盖过还在回弹的旧的。
        for stroke in activeStrokes { stroke.cap?.press(stroke.depth) }

        selectric.render(depths: Dictionary(activeStrokes.map { ($0.slot, $0.depth) }, uniquingKeysWith: max), at: now)
        if touchPendingFirstFrame {
            touchPendingFirstFrame = false
            KeyboardPerfTrace.shared.mark(.keyDownFirstFrame)
        }

        // Held keys stay at the lower stop. Release, repeat and caret events
        // wake the link again when there is something to draw.
        let traveling = activeStrokes.contains { $0.released || $0.depth < 1 }
        if !traveling && !selectric.isAnimating {
            stopDisplayLink()
        }
    }

    // MARK: - Accessibility

    private func rebuildAccessibilityElements() {
        var elements: [Any] = []
        let visualSlots = SelectricLayout.Keybed.slotRanges(secondRowCount: selectric.secondRowCount, nineKey: nineKey)
            .flatMap { $0 }
        for slot in visualSlots where flatKeys.indices.contains(slot) {
            let key = flatKeys[slot]
            if key.id == FunctionKeyID.nextKeyboard {
                if !inputModeButton.isHidden { elements.append(inputModeButton) }
                continue
            }
            guard let rect = slotRect(at: slot), rect.width > 0 else { continue }
            let elem = UIAccessibilityElement(accessibilityContainer: self)
            elem.accessibilityFrameInContainerSpace = rect
            elem.accessibilityIdentifier = "mechanical.key.\(key.id)"
            elem.accessibilityLabel = key.label.isEmpty ? key.id : key.label
            elem.accessibilityTraits = .button
            switch key.id {
            case FunctionKeyID.shift: elem.accessibilityLabel = String(localized: "大写")
            case FunctionKeyID.delete:
                elem.accessibilityLabel = String(localized: "删除")
                if !isSecureField {
                    elem.accessibilityCustomActions = [UIAccessibilityCustomAction(name: String(localized: "删除前一个词")) { [weak self] _ in
                        guard let self else { return false }
                        self.onManualTouch?()
                        self.onWordDelete?(1)
                        self.onWordDeleteEnd?(true)
                        return true
                    }]
                }
            case FunctionKeyID.return: elem.accessibilityLabel = key.label == "⏎" ? String(localized: "换行") : key.label
            case FunctionKeyID.space:
                elem.accessibilityLabel = String(localized: "空格")
                elem.accessibilityCustomActions = [
                    cursorAction(String(localized: "光标左移一字"), step: -1),
                    cursorAction(String(localized: "光标右移一字"), step: 1)
                ]
            case FunctionKeyID.numbers: elem.accessibilityLabel = String(localized: "数字")
            case FunctionKeyID.letters: elem.accessibilityLabel = String(localized: "字母")
            case FunctionKeyID.symbols: elem.accessibilityLabel = String(localized: "符号")
            case FunctionKeyID.clear: elem.accessibilityLabel = String(localized: "清除拼音，重输")
            // R69：念键面（如 ABC）；'1' 的键面随组词变，给它一个固定的名字。
            case NineKey.id("1"): elem.accessibilityLabel = String(localized: "顿号，或分词")
            case FunctionKeyID.language:
                elem.accessibilityLabel = String(localized: "切换中英文")
                elem.accessibilityValue = language == .chinese ? String(localized: "中文") : String(localized: "英文")
                if onLanguageLongPress != nil {
                    elem.accessibilityCustomActions = [UIAccessibilityCustomAction(name: String(localized: "切换键盘")) { [weak self] _ in
                        guard let action = self?.onLanguageLongPress else { return false }
                        action()
                        return true
                    }]
                }
            default:
                if holdForSymbols, let symbol = KeyboardLayout.holdSymbols(language: language)[key.id] {
                    elem.accessibilityCustomActions = [UIAccessibilityCustomAction(name: String(localized: "输入 \(symbol)")) { [weak self] _ in
                        guard let self else { return false }
                        self.onKeyContact?(symbol)
                        self.strikeSymbol(symbol)
                        self.onKey?(symbol)
                        return true
                    }]
                }
            }
            if key.id == FunctionKeyID.shift, shiftState != .off {
                elem.accessibilityTraits.insert(.selected)
                elem.accessibilityValue = shiftState == .locked ? String(localized: "已锁定") : String(localized: "已开启")
            }
            elements.append(elem)
        }
        accessibilityElements = elements
    }

    private func cursorAction(_ name: String, step: Int) -> UIAccessibilityCustomAction {
        UIAccessibilityCustomAction(name: name) { [weak self] _ in
            guard let self else { return false }
            self.onManualTouch?()
            self.onCursorMode?(true)
            self.onCursorStep?(step)
            self.onCursorMode?(false)
            return true
        }
    }

    // MARK: - Helpers

    private static func wheel(for rows: [[(id: String, label: String)]]) -> TypeWheel {
        guard let first = rows.first?.first else { return .lowercase }
        switch first.id {
        case "1": return .numbers
        case "q": return first.label.first?.isUppercase == true ? .letters : .lowercase
        case NineKey.id("1"): return .nineKey
        default: return .symbols
        }
    }
}

/// 手指上方的小板（R20/R57），键帽材质。不收触摸，读屏看不到。
final class KeyPreviewView: UIView {
    let label = UILabel()
    /// R69.6：九宫格字母下方的小字整组；别的时候藏着。
    let group = UILabel()

    init() {
        super.init(frame: .zero)
        isHidden = true
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        layer.shadowColor = UIColor(red: 40 / 255, green: 30 / 255, blue: 18 / 255, alpha: 1).cgColor
        layer.shadowOffset = CGSize(width: 0, height: 3.5)
        layer.shadowRadius = 4.5
        colorShadow()
        label.textAlignment = .center
        label.textColor = KeyboardColor.previewInk
        label.font = .systemFont(ofSize: 30, weight: .medium)
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.5
        label.baselineAdjustment = .alignCenters
        addSubview(label)
        group.textAlignment = .center
        group.textColor = KeyboardColor.previewGroupInk
        group.font = .systemFont(ofSize: 10.5, weight: .medium)
        group.adjustsFontSizeToFitWidth = true
        group.minimumScaleFactor = 0.5
        group.baselineAdjustment = .alignCenters
        group.isHidden = true
        addSubview(group)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func colorShadow() {
        layer.shadowOpacity = traitCollection.userInterfaceStyle == .dark ? 0.75 : 0.45
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previous) {
            colorShadow()
            setNeedsDisplay()
        }
    }

    /// 裙边、键面、顶边高光。大小固定，只在换外观时重画。
    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let dark = traitCollection.userInterfaceStyle == .dark
        func rgb(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
            UIColor(red: CGFloat(hex >> 16 & 0xff) / 255, green: CGFloat(hex >> 8 & 0xff) / 255,
                    blue: CGFloat(hex & 0xff) / 255, alpha: alpha).cgColor
        }
        let face = dark ? [rgb(0x4c5357), rgb(0x575e62)] : [rgb(0xddd8ce), rgb(0xe9e5dc)]
        let skirt = dark ? [rgb(0x788085), rgb(0x2b3033)] : [rgb(0xf0ece3), rgb(0xb3a999)]
        func fill(_ path: UIBezierPath, _ colors: [CGColor], _ stops: [CGFloat], from top: CGFloat, to bottom: CGFloat) {
            guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                            colors: colors as CFArray, locations: stops) else { return }
            context.saveGState()
            path.addClip()
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            context.restoreGState()
        }
        let body = bounds
        fill(UIBezierPath(roundedRect: body, cornerRadius: 8.5),
             [skirt[0], face[1], face[0], skirt[1]], [0, 0.2, 0.75, 1], from: body.minY, to: body.maxY)
        let top = CGRect(x: 3.2, y: 2.6, width: body.width - 6.4, height: body.height - 8)
        let cap = UIBezierPath(roundedRect: top, cornerRadius: 6.3)
        fill(cap, face, [0, 1], from: top.minY, to: top.maxY)
        let line = cap.cgPath.copy(strokingWithWidth: 0.7, lineCap: .butt, lineJoin: .round, miterLimit: 4)
        fill(UIBezierPath(cgPath: line), [rgb(0xffffff, dark ? 0.35 : 0.95), rgb(0xffffff, 0)], [0, 1],
             from: body.minY, to: body.midY)
    }

    /// `group`：九宫格的小字整组，在大字下面一行。
    func show(_ text: String, group: String? = nil, in rect: CGRect) {
        let twoLines = group != nil
        if bounds.size != rect.size || twoLines != !self.group.isHidden {
            if twoLines {
                // R69.6：大字、小字各以字墨中心落在板的 0.37、0.74 处，都在裙边（离底 5.4）之上，互不相压。
                label.frame = CGRect(x: 3, y: 0, width: rect.width - 6, height: rect.height * 0.74)
                self.group.frame = CGRect(x: 3, y: rect.height * 0.48, width: rect.width - 6, height: rect.height * 0.52)
            } else {
                label.frame = CGRect(x: 3, y: 0, width: rect.width - 6, height: rect.height - 6)
            }
            layer.shadowPath = UIBezierPath(roundedRect: CGRect(origin: .zero, size: rect.size), cornerRadius: 8.5).cgPath
            setNeedsDisplay()
        }
        frame = rect
        label.text = text
        self.group.text = group
        self.group.isHidden = !twoLines
        isHidden = false
    }
}
