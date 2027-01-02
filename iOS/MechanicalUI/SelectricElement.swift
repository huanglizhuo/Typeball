import UIKit
import Metal
import QuartzCore

/// Lightweight CAMetalLayer-backed view replacing MTKView so we don't pull in MetalKit.
private final class TypeballMetalView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    var metalLayer: CAMetalLayer { layer as! CAMetalLayer }
    var onDraw: ((CAMetalDrawable) -> Void)?
    private var needsRender = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        metalLayer.device = TypeballRenderer.shared?.device
        metalLayer.pixelFormat = TypeballRenderer.colorFormat
        metalLayer.isOpaque = false
        metalLayer.framebufferOnly = true
        metalLayer.maximumDrawableCount = 2
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateDrawableSize()
    }

    func updateDrawableSize() {
        let scale = max(1, contentScaleFactor)
        metalLayer.contentsScale = scale
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        if size.width > 0, size.height > 0, metalLayer.drawableSize != size {
            metalLayer.drawableSize = size
            requestDraw()
        }
    }

    func requestDraw() {
        guard !isHidden, window != nil, metalLayer.drawableSize.width > 0, metalLayer.drawableSize.height > 0 else {
            return
        }
        guard !needsRender else { return }
        needsRender = true
        metalLayer.setNeedsDisplay()
    }

    override func display(_ layer: CALayer) {
        needsRender = false
        guard !isHidden, window != nil, metalLayer.drawableSize.width > 0, metalLayer.drawableSize.height > 0,
              let drawable = metalLayer.nextDrawable() else { return }
        onDraw?(drawable)
    }
}

/// Rotating type element. A view-space nickel finish lights the raised type and
/// machined panels independently of the sphere’s position on the shaft.
final class SelectricElement: UIView {
    private let metalView = TypeballMetalView(frame: .zero)
    private let lensEdgeView = LensEdgeView()
    private static let isAppExtension = Bundle.main.bundleURL.pathExtension == "appex"

    private let fallback = UILabel()
    /// 主球上装着的球：换球时就是进来的那只。
    private(set) var activeWheel: TypeWheel = .letters
    /// 还没开始换的球（等色带离纸，或第三只球排队）。
    private(set) var pendingWheel: TypeWheel?
    /// 键盘页面的球；长按可暂时换走。
    private(set) var pageWheel: TypeWheel = .letters
    private var swapAt: CFTimeInterval = 0
    private var waitingForStrike = false
    private var waitingSince: CFTimeInterval = 0
    private var ink = SelectricInk()
    /// 只有一指手动按键未确认；第二指落下会先提交第一指。
    private var previousInk: SelectricInk?
    private var visibleInk: Float { previousInk == nil ? inkAmount : 0 }
    private var hasSelection = true

    /// R48.6 “显示放大镜”开关同时控制玻璃窗和固定透镜。
    var showsLoupe = true {
        didSet {
            guard oldValue != showsLoupe else { return }
            applyTransforms()
        }
    }

    // MARK: - Wheel Assets

    private let assets = TypeballAssets()
    private var attachments: (color: MTLTexture, depth: MTLTexture)?

    // MARK: - Animation State

    /// R58 两球首尾相接。主球总是目的球；倒着走时主球走旧球那条线。
    private struct Exchange {
        /// u == 0 的时刻。
        var zero: CFTimeInterval
        var backward = false
        func progress(at time: CFTimeInterval) -> Double {
            (backward ? zero - time : time - zero) / SelectricMotion.exchangeDuration
        }
        var end: CFTimeInterval { backward ? zero : zero + SelectricMotion.exchangeDuration }
    }
    private var exchange: Exchange?
    private struct Ball {
        let wheel: TypeWheel
        let yaw, tilt: Float
        let slot: Int
        let ink: Float
    }
    private var outgoing: Ball?
    /// 两只球相对窗口中心的纵向位置（球半径）。
    private var mainOffset: Float = 0, ghostOffset: Float = 0
    var ballOffsets: [Float] { exchange == nil ? [mainOffset] : [mainOffset, ghostOffset] }
    var outgoingWheel: TypeWheel? { exchange == nil ? nil : outgoing?.wheel }
    var outgoingInk: (slot: Int, amount: Float)? {
        exchange == nil ? nil : outgoing.map { ($0.slot, $0.ink) }
    }
    var cachedWheelCount: Int { assets.count }

    private(set) var yaw: Float = 0, tilt: Float = 0
    private var initialYaw: Float = 0, initialTilt: Float = 0
    private var destinationYaw: Float = 0, destinationTilt: Float = 0
    private var startTime: CFTimeInterval = 0, travelTime: CFTimeInterval = 0
    private var sameKeyKick: Float = 0
    /// 打断转动时带过来的 v0·D。
    private var carryYaw: Float = 0, carryTilt: Float = 0

    /// R55 改目标不清掉进行中的击打；合成 = 各正值最大 + 各负值最小。
    private struct Strike {
        let start: CFTimeInterval
        let strength: CGFloat
        /// 这一击给哪个字模上墨。
        let slot: Int
        var cues = SelectricStrikeCues()
    }
    private var strikes: [Strike] = []
    private var inkAmount: Float = 0
    private var inkedSlot = -1
    /// 选中了但还没击打的字，换球装上也不能先黑。
    private var awaitingStrike = false
    /// 退格没有击打，字球对准时变黑。
    private var inkOnArrival = false
    private(set) var strikeDepth: CGFloat = 0
    private(set) var ribbonLift: CGFloat = 0
    var onSound: ((SelectricSound) -> Void)?
    private(set) var renderedLensEnabled: Float = 1
    /// 交给渲染器的主球墨色。
    private var renderedSlot = -1, renderedAmount: Float = 0

    // The lens is part of the glass and stays. A password is safe because no die is selected:
    // the ball stays parked, and parks again on leaving the field.
    var secure = false {
        didSet {
            guard oldValue != secure else { return }
            previousInk = nil
            _ = select(FunctionKeyID.return, at: CACurrentMediaTime(), duration: 0)
            applyTransforms()
        }
    }
    var escapementTime: CFTimeInterval? {
        strikes.last { $0.strength == 1 }.map { $0.start + SelectricMotion.escapement }
    }

    var isAnimating: Bool {
        exchange != nil || pendingWheel != nil || waitingForStrike || travelTime > 0 || !strikes.isEmpty
    }

    // MARK: - Init

    init(preloadInBackground: Bool = !SelectricElement.isAppExtension) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear

        fallback.isHidden = true
        fallback.backgroundColor = UIColor(white: 0.8, alpha: 1)
        fallback.textColor = .black
        fallback.clipsToBounds = true
        fallback.textAlignment = .center
        fallback.font = .boldSystemFont(ofSize: 18)
        addSubview(fallback)
        setupMetalView()
        lensEdgeView.frame = bounds
        lensEdgeView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(lensEdgeView)

        // 只定位初始姿态，不在 init 里强制加载 .letters 网格与贴图：
        // rows 随附着立刻设到实际需要的球（例如 .lowercase / .nineKey），避免冷启动多载一只球。
        activeWheel = .letters
        metalView.isHidden = assets.body == nil
        fallback.isHidden = !metalView.isHidden
        if let cell = SelectricCharacterMap(activeWheel.home, on: activeWheel) {
            yaw = cell.yaw
            tilt = cell.tilt
            inkAmount = 0
            inkOnArrival = false
            highlight(cell, inked: false, resetInk: false)
        }
        applyTransforms()
        if preloadInBackground {
            assets.preloadQueue.async { [assets] in _ = assets.wheelAssets(for: .lowercase) }
        }
        // 后台时画的帧会被系统丢掉，回到前台补画。扩展里只有后一个通知。
        for name in [UIApplication.didBecomeActiveNotification, .NSExtensionHostDidBecomeActive] {
            NotificationCenter.default.addObserver(self, selector: #selector(redraw), name: name, object: nil)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        // 4× MSAA already resolves subpixel serifs smoothly; match screen scale to cut drawable memory 4×.
        let scale = max(1, traitCollection.displayScale)
        if metalView.contentScaleFactor != scale { metalView.contentScaleFactor = scale }
        metalView.updateDrawableSize()
        let side = min(bounds.width, bounds.height) * 0.9
        fallback.frame = CGRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        fallback.layer.cornerRadius = side / 2
    }

    func preloadAllWheelsNow() {
        assets.preloadAll()
    }

    func trimWheels(keeping extra: Set<TypeWheel> = []) {
        var keep = extra
        keep.insert(activeWheel)
        if exchange != nil, let out = outgoing?.wheel { keep.insert(out) }
        assets.trimWheels(keeping: keep)
        attachments = nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        redraw()
    }

    @objc private func redraw() {
        metalView.requestDraw()
    }

    fileprivate static let lensRadius: Float = 0.56

    private func setupMetalView() {
        metalView.frame = bounds
        metalView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        metalView.onDraw = { [weak self] drawable in
            guard let self, let commandBuffer = TypeballRenderer.shared?.queue.makeCommandBuffer() else { return }
            self.encode(into: drawable.texture, commandBuffer: commandBuffer)
            commandBuffer.present(drawable)
            commandBuffer.commit()
        }
        addSubview(metalView)
    }

    /// 把当前的球画进 `target`：视图和测试走同一条路。
    func encode(into target: MTLTexture, commandBuffer: MTLCommandBuffer) {
        guard let renderer = TypeballRenderer.shared, let body = assets.body else { return }
        if attachments?.color.width != target.width || attachments?.color.height != target.height {
            attachments = renderer.attachments(width: target.width, height: target.height)
        }
        guard let attachments else { return }
        var balls = [ball(activeWheel, yaw: yaw, tilt: tilt, offsetY: mainOffset,
                          slot: renderedSlot, ink: renderedAmount)]
        if exchange != nil, let outgoing {
            balls.append(ball(outgoing.wheel, yaw: outgoing.yaw, tilt: outgoing.tilt, offsetY: ghostOffset,
                              slot: outgoing.slot, ink: outgoing.ink))
        }
        renderer.encode(balls.compactMap { $0 }, body: body,
                        lensRadius: renderedLensEnabled > 0 ? Self.lensRadius : 0,
                        into: renderer.pass(into: target, attachments: attachments), commandBuffer: commandBuffer)
    }

    /// 两只球骑同一个字车：击打和色带一起动，换球只差纵向位置。
    private func ball(_ wheel: TypeWheel, yaw: Float, tilt: Float, offsetY: Float,
                      slot: Int, ink: Float) -> TypeballBall? {
        let parts = assets.wheelAssets(for: wheel)
        guard let mesh = parts.mesh, let occlusion = parts.occlusion else { return nil }
        let strike = Float(strikeDepth)
        // Orthographic projection needs a visible lift towards the ribbon at impact.
        return TypeballBall(
            mesh: mesh, occlusion: occlusion, yaw: yaw, pitch: tilt - 0.089 * strike,
            offset: [0, strike * 0.048 + Float(ribbonLift) * 0.038 + offsetY, -strike * 0.207],
            // R55 冲击时放大 5%。
            scale: 1 + 0.05 * max(0, strike), slot: slot, ink: ink)
    }

    // MARK: - Wheel Switching & Key Selection

    /// 击打开始后色带离纸、可以换球的时点。
    private static let ribbonClear: CFTimeInterval = 0.116

    private var targetWheel: TypeWheel { pendingWheel ?? activeWheel }

    /// 键盘页面换球。
    func setWheel(_ wheel: TypeWheel, animated: Bool, at now: CFTimeInterval = CACurrentMediaTime()) {
        pageWheel = wheel
        request(wheel, animated: animated, at: now)
    }

    private func request(_ wheel: TypeWheel, animated: Bool = true, at now: CFTimeInterval) {
        advance(to: now)
        if !animated || UIAccessibility.isReduceMotionEnabled || window == nil {
            guard !animated || wheel != targetWheel || exchange != nil else { return }
            if !animated {
                strikes = []
                strikeDepth = 0
                ribbonLift = 0
            }
            settle(on: wheel)
            return
        }
        guard wheel != targetWheel else { return }
        if wheel == activeWheel {
            pendingWheel = nil
            waitingForStrike = false
        } else if exchange != nil, wheel == outgoing?.wheel {
            pendingWheel = nil
            reverse(at: now)
        } else {
            pendingWheel = wheel
            waitingForStrike = exchange == nil && awaitingStrike && strikes.isEmpty
            waitingSince = now
            swapAt = exchange?.end ?? clearTime(after: now)
            if !waitingForStrike { advance(to: now) }
        }
    }

    /// 色带还压在纸上时，等它离开。
    private func clearTime(after now: CFTimeInterval) -> CFTimeInterval {
        strikes.map { $0.start + Self.ribbonClear }.reduce(now, max)
    }

    private func settle(on wheel: TypeWheel) {
        exchange = nil
        pendingWheel = nil
        waitingForStrike = false
        travelTime = 0
        mainOffset = 0
        installWheel(wheel)
        if Self.isAppExtension { assets.trimWheels(keeping: [wheel]) }
    }

    private var currentBall: Ball {
        Ball(wheel: activeWheel, yaw: yaw, tilt: tilt, slot: inkedSlot, ink: visibleInk)
    }

    private func beginExchange(to wheel: TypeWheel, at time: CFTimeInterval) {
        outgoing = currentBall
        pendingWheel = nil
        exchange = Exchange(zero: time)
        travelTime = 0
        installWheel(wheel)
    }

    /// 换回离场的球：两只球对调身份，从当前位置倒着走。
    private func reverse(at now: CFTimeInterval) {
        guard var ex = exchange, let back = outgoing else { return }
        let u = min(1, max(0, ex.progress(at: now)))
        outgoing = currentBall
        travelTime = 0
        installWheel(back.wheel)
        yaw = back.yaw
        tilt = back.tilt
        inkedSlot = back.slot
        inkAmount = back.ink
        renderedAmount = visibleInk
        renderedSlot = back.slot
        ex.backward.toggle()
        ex.zero = ex.backward ? now + u * SelectricMotion.exchangeDuration : now - u * SelectricMotion.exchangeDuration
        exchange = ex
        placeBalls(at: now)
        applyTransforms()
    }

    private func installWheel(_ wheel: TypeWheel) {
        activeWheel = wheel
        let parts = assets.wheelAssets(for: wheel)
        metalView.isHidden = assets.body == nil || parts.mesh == nil || parts.occlusion == nil
        fallback.isHidden = !metalView.isHidden
        let selected = ink.cell(on: wheel)
        let lit = ink.lit(on: wheel)
        if let cell = selected ?? SelectricCharacterMap(wheel.home, on: wheel) {
            yaw = cell.yaw
            tilt = cell.tilt
            let striking = strikes.contains { $0.strength == 1 && $0.slot == cell.slot }
            let printed = lit && !awaitingStrike && !inkOnArrival && !striking
            inkAmount = printed ? 1 : 0
            inkOnArrival = false
            highlight(cell, inked: lit, resetInk: false)
        }
        applyTransforms()
    }

    private func highlight(_ cell: SelectricCharacterMap, inked: Bool = true, resetInk: Bool = true) {
        fallback.text = secure ? "" : cell.glyph
        fallback.alpha = (inked && previousInk == nil) ? 1 : 0.25
        let slot = inked ? cell.slot : -1
        // 同一个字再打，一直是亮的。
        if resetInk, slot != inkedSlot { inkAmount = 0 }
        inkedSlot = slot
        renderedAmount = visibleInk
        renderedSlot = slot
    }

    /// 立即转向目标字符，但在手指确认前不提前亮字。
    /// `anyWheel`（长按符号）：当前页的球上没有，就换到有它的球。
    func preview(_ key: String, at now: CFTimeInterval, duration: CFTimeInterval? = nil,
                 speed: Double = 1, anyWheel: Bool = false) {
        if secure { return }
        if previousInk == nil { previousInk = ink }
        ink = SelectricInk()
        if select(key, at: now, duration: duration, speed: speed, anyWheel: anyWheel) { return }
        // 哪只球上都没有的字（emoji、汉字）：球不动。
        if wheel(having: key) != nil { showRestingDie(at: now) }
    }

    private func wheel(having key: String) -> TypeWheel? {
        ([pageWheel] + TypeWheel.allCases).first { SelectricCharacterMap(key, on: $0) != nil }
    }

    func finishPreview(commit: Bool, at now: CFTimeInterval) {
        guard let previous = previousInk else { return }
        previousInk = nil
        if commit {
            fallback.alpha = inkedSlot >= 0 ? 1 : 0.25
            applyTransforms()
        } else {
            ink = previous
            showRestingDie(at: now)
        }
    }

    func clearPrintedDie(at now: CFTimeInterval) {
        previousInk = nil
        ink = SelectricInk()
        showRestingDie(at: now)
    }

    /// R49 移动光标：不敲击，静默转到光标前字符并点亮。
    func showCursorCharacter(context: String?, at now: CFTimeInterval) {
        previousInk = nil
        ink = SelectricInk()
        if !secure { _ = ink.point(before: context, on: pageWheel, initial: PinyinInitial.of) }
        showRestingDie(at: now)
    }

    private func showRestingDie(at now: CFTimeInterval) {
        request(pageWheel, at: now)
        let wheel = targetWheel
        let restored = ink.cell(on: wheel)
        guard let target = restored ?? SelectricCharacterMap(wheel.home, on: wheel) else { return }
        let lit = ink.lit(on: wheel)
        hasSelection = lit
        awaitingStrike = false
        let duration: CFTimeInterval = UIAccessibility.isReduceMotionEnabled ? 0 : 0.086
        let deferred = aim(at: target, inked: lit, now: now, duration: duration)
        if lit, !deferred, duration > 0 { inkOnArrival = true }
    }

    /// 返回字球是否有这个字。`duration` 为 nil 时按角距离算（R55），`speed` 是连打倍速。
    @discardableResult
    func select(_ key: String, at now: CFTimeInterval, duration: CFTimeInterval? = nil,
                speed: Double = 1, anyWheel: Bool = false) -> Bool {
        if key == FunctionKeyID.return {
            request(pageWheel, animated: duration != 0, at: now)
            let wheel = targetWheel
            ink = SelectricInk()
            awaitingStrike = false
            hasSelection = true
            if let home = SelectricCharacterMap(wheel.home, on: wheel) {
                aim(at: home, inked: false, now: now, duration: duration, speed: speed, stretch: 2.6)
            }
            return false
        }
        if secure {
            hasSelection = false
            return false
        }
        if let destination = anyWheel ? wheel(having: key) : pageWheel {
            request(destination, at: now)
        }
        guard let angles = ink.select(key, on: targetWheel) else {
            hasSelection = false
            return false
        }
        hasSelection = true
        awaitingStrike = duration != 0 && !UIAccessibility.isReduceMotionEnabled
        aim(at: angles, inked: true, now: now, duration: duration, speed: speed, audible: true)
        return true
    }

    func backspace(context: String?, at now: CFTimeInterval) {
        request(pageWheel, at: now)
        let wheel = targetWheel
        onSound?(.reverse)
        let restored = ink.restore(before: secure ? nil : context, on: wheel)
        awaitingStrike = false
        hasSelection = true
        guard let angles = restored ?? SelectricCharacterMap(wheel.home, on: wheel) else { return }
        let reduced = UIAccessibility.isReduceMotionEnabled
        let deferred = aim(at: angles, inked: restored != nil, now: now, duration: reduced ? 0 : 0.086)
        if deferred {
            inkOnArrival = false
            return
        }
        inkOnArrival = restored != nil && !reduced && inkAmount < 1
        if !reduced {
            // A short take-up impulse, with no second print action.
            strikes.append(Strike(start: now, strength: 0.44, slot: -1))
        }
    }

    /// 返回 true：目的球还没装上，装上时直接对准。
    @discardableResult
    private func aim(at angles: SelectricCharacterMap, inked: Bool, now: CFTimeInterval, duration: CFTimeInterval?,
                     speed: Double = 1, stretch: Double = 1, audible: Bool = false) -> Bool {
        advance(to: now)
        inkOnArrival = false
        let snaps = duration == 0 || UIAccessibility.isReduceMotionEnabled
        if snaps, exchange != nil || pendingWheel != nil {
            settle(on: targetWheel)
        } else if pendingWheel != nil {
            if waitingForStrike {
                // 新键来了，不再等上一个字的击打。
                waitingForStrike = false
                swapAt = clearTime(after: now)
                advance(to: now)
            }
            if pendingWheel != nil {
                travelTime = 0
                return true
            }
        }
        // 打断转动时的角速度。
        var yawSpeed = 0.0, tiltSpeed = 0.0
        if travelTime > 0 {
            let u = min(1, max(0, (now - startTime) / travelTime))
            yawSpeed = (SelectricMotion.carriedSlope(u, delta: Double(destinationYaw - initialYaw), carry: Double(carryYaw))
                        + Double(sameKeyKick) * (.pi * cos(.pi * u) * (1 - u) - sin(.pi * u))) / travelTime
            tiltSpeed = SelectricMotion.carriedSlope(u, delta: Double(destinationTilt - initialTilt),
                                                     carry: Double(carryTilt)) / travelTime
        }
        highlight(angles, inked: inked)
        initialYaw = yaw
        initialTilt = tilt
        // Shortest angular path within ±π
        let delta = angles.yaw - yaw
        let wrapped = atan2(sin(delta), cos(delta))
        destinationYaw = yaw + wrapped
        destinationTilt = angles.tilt
        let turn = SelectricSound.rotation(yaw: wrapped, tilt: destinationTilt - initialTilt)
        let time = snaps ? 0 : (duration ?? SelectricMotion.turnDuration(
            Double(hypot(wrapped, destinationTilt - initialTilt))) / speed) * stretch
        sameKeyKick = turn == nil && yawSpeed == 0 ? 0.16 : 0
        carryYaw = Float(min(1, max(-1, yawSpeed * time)))
        carryTilt = Float(min(1, max(-1, tiltSpeed * time)))
        if audible, time > 0, let turn { onSound?(turn) }
        // Allow the selector to pass its detent slightly, then settle at impact.
        travelTime = time
        startTime = now
        if time == 0 {
            if inked { inkAmount = 1 }
            yaw = destinationYaw
            tilt = destinationTilt
            applyTransforms()
        }
        return false
    }

    func strike(at now: CFTimeInterval) {
        guard !secure, hasSelection, !UIAccessibility.isReduceMotionEnabled else { return }
        // Input stays immediate. The die must be aligned at contact and after the wheel swap.
        var arrival = max(startTime + travelTime, exchange?.end ?? now)
        if pendingWheel != nil, !waitingForStrike {
            arrival = max(arrival, max(swapAt, exchange?.end ?? now) + SelectricMotion.exchangeDuration)
        }
        let slot = ink.cell(on: targetWheel)?.slot ?? inkedSlot
        strikes.append(Strike(start: max(now, arrival - SelectricMotion.contact), strength: 1, slot: slot))
        awaitingStrike = false
    }

    private func placeBalls(at time: CFTimeInterval) {
        guard let ex = exchange else {
            mainOffset = 0
            return
        }
        let travel = SelectricMotion.exchange(min(1, max(0, ex.progress(at: time))))
        let leaving = Float(-SelectricMotion.exchangeSpacing * travel)
        let entering = Float(SelectricMotion.exchangeSpacing * (1 - travel))
        mainOffset = ex.backward ? leaving : entering
        ghostOffset = ex.backward ? entering : leaving
    }

    func advance(to time: CFTimeInterval) {
        var needsRender = false
        if waitingForStrike {
            if !strikes.isEmpty {
                waitingForStrike = false
                swapAt = clearTime(after: time)
            } else if time - waitingSince > 0.3 {
                // 选字后一直没有击打（例如滑动取消）：兜底照常换球。
                waitingForStrike = false
                swapAt = time
            }
            needsRender = true
        }
        if let ex = exchange {
            let u = ex.progress(at: time)
            if ex.backward ? u <= 0 : u >= 1 {
                exchange = nil
                if Self.isAppExtension && pendingWheel == nil {
                    assets.trimWheels(keeping: [activeWheel])
                }
            }
            placeBalls(at: time)
            needsRender = true
        }
        if let next = pendingWheel, exchange == nil, !waitingForStrike, time >= swapAt {
            beginExchange(to: next, at: swapAt)
            placeBalls(at: time)
            needsRender = true
        }

        if !strikes.isEmpty {
            var high = 0.0, low = 0.0, lift = 0.0
            for index in strikes.indices {
                let elapsed = time - strikes[index].start
                let strike = strikes[index]
                if strike.strength == 1, let sound = strikes[index].cues.advance(to: elapsed) { onSound?(sound) }
                let depth = Double(strike.strength) * SelectricMotion.strike(elapsed)
                high = max(high, depth)
                low = min(low, depth)
                if strike.strength == 1 {
                    lift = max(lift, SelectricMotion.ribbon(elapsed))
                    // 只增不减：回格的短冲程不动墨色。
                    if inkedSlot >= 0, strike.slot == inkedSlot {
                        inkAmount = max(inkAmount, Float(SelectricMotion.ink(elapsed)))
                    }
                }
            }
            strikeDepth = CGFloat(high + low)
            ribbonLift = CGFloat(lift)
            strikes.removeAll { time - $0.start >= 0.188 }
            needsRender = true
        }

        if travelTime > 0 {
            let t = min(1, max(0, (time - startTime) / travelTime))
            let kick = sameKeyKick * Float(sin(.pi * t) * (1 - t))
            yaw = initialYaw + Float(SelectricMotion.carriedTurn(t, delta: Double(destinationYaw - initialYaw),
                                                                 carry: Double(carryYaw))) + kick
            tilt = initialTilt + Float(SelectricMotion.carriedTurn(t, delta: Double(destinationTilt - initialTilt),
                                                                   carry: Double(carryTilt)))
            if t >= 1 {
                travelTime = 0
                sameKeyKick = 0
                if inkOnArrival { inkAmount = 1; inkOnArrival = false }
            }
            needsRender = true
        }

        if needsRender {
            applyTransforms()
        }
    }

    /// 渲染器实际拿到的墨色：测试读它。
    var renderedInk: (slot: Int, amount: Float) { (renderedSlot, renderedAmount) }

    private func applyTransforms() {
        renderedLensEnabled = showsLoupe ? 1 : 0
        renderedAmount = visibleInk
        lensEdgeView.isHidden = !showsLoupe || metalView.isHidden
        redraw()
    }
}

/// R49 汉字的拼音首字母：用系统 CoreFoundation 拼音转换，不带字典。
enum PinyinInitial {
    static func of(_ scalar: Unicode.Scalar) -> Character? {
        guard scalar.properties.isIdeographic else { return nil }
        let mutable = NSMutableString(string: String(scalar))
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false)
        guard let first = (mutable as String).uppercased().first,
              first.isASCII, ("A"..."Z").contains(first) else { return nil }
        return first
    }
}

/// Premultiplied overlay of the fixed lens's ground edge in display sRGB space,
/// matching Android's DOWNSAMPLE_FRAGMENT pass. Cached per pixel size.
private final class LensEdgeView: UIView {
    private let imageView = UIImageView()
    private var lastSize: (Int, Int)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        imageView.contentMode = .scaleToFill
        addSubview(imageView)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = bounds
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : (window?.screen.scale ?? 2)
        let w = Int((bounds.width * scale).rounded())
        let h = Int((bounds.height * scale).rounded())
        guard w > 0, h > 0 else { return }
        if lastSize?.0 == w, lastSize?.1 == h { return }
        lastSize = (w, h)
        imageView.image = Self.makeImage(width: w, height: h, scale: scale)
    }

    private static func smoothstep(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let t = min(1, max(0, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    static func makeImage(width: Int, height: Int, scale: CGFloat) -> UIImage? {
        let lensRadius = SelectricElement.lensRadius
        let px = Float(SelectricLayout.Keybed.cameraSpan) / Float(height)
        let ulx: Float = -0.6, uly: Float = 0.8
        let halfW = Float(width) * 0.5
        let halfH = Float(height) * 0.5
        var data = Data(count: width * height * 4)
        data.withUnsafeMutableBytes { raw in
            guard let bytes = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            for y in 0..<height {
                // OpenGL gl_FragCoord.y points up; bitmap row 0 is at the top.
                let qy = (halfH - (Float(y) + 0.5)) * px
                for x in 0..<width {
                    let qx = ((Float(x) + 0.5) - halfW) * px
                    let r = sqrt(qx * qx + qy * qy)
                    let invR = 1 / max(r, 0.001)
                    let ul = (qx * ulx + qy * uly) * invR
                    let e = (r - lensRadius) / px
                    let bev = exp(-e * e / 1.1)
                    let inner = exp(-(e + 2.4) * (e + 2.4) / 2.2)
                    let outer = exp(-(e - 2.2) * (e - 2.2) / 3.5)
                    let dark = 0.42 * inner + 0.26 * outer
                    var glow = bev * (0.10 + 0.62 * pow(max(ul, 0), 1.5) + 0.36 * pow(max(-ul, 0), 2.0))
                    let k = r / lensRadius
                    glow += 0.42 * smoothstep(0.80, 0.85, k) * (1 - smoothstep(0.90, 0.94, k)) * smoothstep(0.72, 0.95, ul)
                    glow += 0.16 * smoothstep(0.84, 0.95, k) * (1 - smoothstep(0.95, 1.0, k)) * smoothstep(0.80, 0.97, -ul)
                    glow = min(1, max(0, glow))
                    let alpha = min(1, max(0, glow + dark * (1 - glow)))
                    guard alpha > 0.001 else { continue }
                    let o = (y * width + x) * 4
                    bytes[o] = UInt8((0.88 * glow * 255).rounded())
                    bytes[o + 1] = UInt8((0.94 * glow * 255).rounded())
                    bytes[o + 2] = UInt8((1.00 * glow * 255).rounded())
                    bytes[o + 3] = UInt8((alpha * 255).rounded())
                }
            }
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: data as CFData),
              let cg = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                               bytesPerRow: width * 4, space: space,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        return UIImage(cgImage: cg, scale: scale, orientation: .up)
    }
}
