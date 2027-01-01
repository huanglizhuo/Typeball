import UIKit
import SceneKit
import MetalKit

private struct WheelAssets {
    let mesh: SCNGeometry?
    let occlusion: MTLTexture?
}

private final class TypeWheelAssetCache {
    let preloadQueue = DispatchQueue(label: "com.clothpath.typeball.wheel-preload", qos: .userInitiated)
    private var assets: [TypeWheel: WheelAssets] = [:]
    private let lock = NSLock()

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return assets.count
    }

    func preloadAll(loader: MTKTextureLoader?) {
        for wheel in TypeWheel.allCases { _ = wheelAssets(for: wheel, loader: loader) }
    }

    func wheelAssets(for wheel: TypeWheel, loader: MTKTextureLoader?) -> WheelAssets {
        lock.lock()
        if let cached = assets[wheel] { lock.unlock(); return cached }
        lock.unlock()
        let made = WheelAssets(mesh: Self.mesh(wheel.rawValue),
                               occlusion: Self.makeTexture(wheel.rawValue + "-occlusion", color: false, loader: loader))
        lock.lock()
        defer { lock.unlock() }
        if let cached = assets[wheel] { return cached }
        assets[wheel] = made
        return made
    }

    // The shell and each wheel share one indexed draw; vertices are (position, normal, uv).
    static func mesh(_ name: String) -> SCNGeometry? {
        guard let url = TypewriterSkin.artwork("typeball-" + name, extension: "bin"),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              data.count >= 4 else { return nil }
        let count = Int(data.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.littleEndian)
        let stride = 8 * MemoryLayout<Float>.stride
        let start = 4 + count * stride
        guard count > 0, count <= Int(UInt16.max), start < data.count,
              (data.count - start).isMultiple(of: 6) else { return nil }
        func source(_ semantic: SCNGeometrySource.Semantic, _ offset: Int, _ components: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: data, semantic: semantic, vectorCount: count,
                              usesFloatComponents: true, componentsPerVector: components,
                              bytesPerComponent: 4, dataOffset: 4 + offset, dataStride: stride)
        }
        let triangles = SCNGeometryElement(data: data.subdata(in: start..<data.count),
                                           primitiveType: .triangles, primitiveCount: (data.count - start) / 6,
                                           bytesPerIndex: 2)
        return SCNGeometry(sources: [source(.vertex, 0, 3), source(.normal, 12, 3), source(.texcoord, 24, 2)],
                           elements: [triangles])
    }

    // Cycles captures use the same area lights and AgX transform as the Blender
    // preview. The occlusion atlas stores linear visibility data, not colors.
    static func makeTexture(_ name: String, color: Bool, loader: MTKTextureLoader?) -> MTLTexture? {
        guard let loader, let url = TypewriterSkin.artwork("typeball-" + name, extension: "png") else { return nil }
        return try? loader.newTexture(URL: url, options: [
            .SRGB: color, .origin: MTKTextureLoader.Origin.topLeft,
            .generateMipmaps: !color
        ])
    }
}

/// Rotating type element. A view-space nickel finish lights the raised type and
/// machined panels independently of the sphere’s position on the shaft.
final class SelectricElement: UIView {
    private static let cameraDistance: Float = 8.22
    private let scnView = SCNView()
    private lazy var textureLoader = scnView.device.map { MTKTextureLoader(device: $0) }
    private let scene = SCNScene()
    private let carriagePivot = SCNNode()
    private let ballNode = SCNNode()
    private let diesNode = SCNNode()
    private let ballMaterial = SCNMaterial()
    private let lensEdgeView = LensEdgeView()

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

    private let cache = TypeWheelAssetCache()
    private var studioMaps: [String: SCNMaterialProperty] = [:]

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
    /// 离场球的节点，第一次换球才建，不换时隐藏。
    private var ghost: (pivot: SCNNode, ball: SCNNode, dies: SCNNode, material: SCNMaterial)?
    /// 两只球相对窗口中心的纵向位置（球半径）。
    private var mainOffset: Float = 0, ghostOffset: Float = 0
    var ballOffsets: [Float] { exchange == nil ? [mainOffset] : [mainOffset, ghostOffset] }
    var outgoingWheel: TypeWheel? { exchange == nil ? nil : outgoing?.wheel }
    var outgoingInk: (slot: Int, amount: Float)? {
        exchange == nil ? nil : outgoing.map { ($0.slot, $0.ink) }
    }
    var cachedWheelCount: Int { cache.count }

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
    private var materials: [SCNMaterial] { [ballMaterial] }
    var escapementTime: CFTimeInterval? {
        strikes.last { $0.strength == 1 }.map { $0.start + SelectricMotion.escapement }
    }

    var isAnimating: Bool {
        exchange != nil || pendingWheel != nil || waitingForStrike || travelTime > 0 || !strikes.isEmpty
    }

    // MARK: - Init

    init(preloadInBackground: Bool = true) {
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
        setupScene()

        scnView.scene = scene
        scnView.backgroundColor = .clear
        scnView.isOpaque = false
        scnView.antialiasingMode = .multisampling4X
        scnView.rendersContinuously = false
        scnView.autoenablesDefaultLighting = false
        scnView.isUserInteractionEnabled = false
        scnView.frame = bounds
        scnView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(scnView)
        lensEdgeView.frame = bounds
        lensEdgeView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(lensEdgeView)

        installWheel(.letters)
        applyTransforms()
        if preloadInBackground {
            let device = scnView.device
            let queue = cache.preloadQueue
            queue.async { [cache, device] in
                let loader = device.map { MTKTextureLoader(device: $0) }
                for wheel in [TypeWheel.lowercase, .numbers, .symbols] {
                    _ = cache.wheelAssets(for: wheel, loader: loader)
                }
            }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Resolve subpixel serifs and highlights before compositing into the rail.
        let scale = traitCollection.displayScale * 2
        if scale > 0, scnView.contentScaleFactor != scale { scnView.contentScaleFactor = scale }
        let side = min(bounds.width, bounds.height) * 0.9
        fallback.frame = CGRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        fallback.layer.cornerRadius = side / 2
    }

    func preloadAllWheelsNow() {
        cache.preloadAll(loader: textureLoader)
    }

    private func loadMap(_ name: String, as key: String, color: Bool) -> Bool {
        guard let map = TypeWheelAssetCache.makeTexture(name, color: color, loader: textureLoader) else { return false }
        let property = SCNMaterialProperty(contents: map)
        studioMaps[key] = property
        for material in materials { material.setValue(property, forKey: key) }
        return true
    }

    private static let lensRadius: Float = 0.56

    // Fixed plano-convex button ground into the glass: 2x in the middle, squeezed at its rim.
    // Matches Android TypeballRenderer SCENE_VERTEX.
    private static let lensGeometry = """
    #pragma arguments
    float lensEnabled;
    #pragma varyings
    float3 origViewPos;
    #pragma body
    float3 vPos = (scn_node.modelViewTransform * _geometry.position).xyz;
    out.origViewPos = vPos;
    float s = length(vPos.xy) / \(lensRadius);
    // The front half of whichever ball this is: a strike moves its centre back.
    float centreZ = (scn_node.modelViewTransform * float4(0.0, 0.0, 0.0, 1.0)).z;
    if (lensEnabled > 0.0 && s > 0.0 && s < 1.0 && vPos.z > centreZ) {
        float t = 2.05 * s;
        float2 projectedXY = vPos.xy / s * t / pow(1.0 + pow(t, 5.0), 0.2) * pow(1.0 + pow(2.05, 5.0), 0.2) / 2.05;
        float4 worldTarget = scn_frame.inverseViewTransform * float4(projectedXY, vPos.z, 1.0);
        _geometry.position = scn_node.inverseModelTransform * worldTarget;
    }
    """

    // Matches Android TypeballRenderer SCENE_FRAGMENT; output is linear and SceneKit encodes it to sRGB.
    private static let metalFinish = """
    #pragma arguments
    texture2d<float> satinStudio;
    texture2d<float> frostStudio;
    texture2d<float> bevelStudio;
    texture2d<float> dieVisibility;
    texture2d<float> grainField;
    float selectedSlot;
    float inkAmount;
    float4 pose;
    #pragma varyings
    float3 origViewPos;
    #pragma body
    float3 vPos = in.origViewPos;
    constexpr sampler studio(coord::normalized, address::clamp_to_edge, filter::linear);
    constexpr sampler relief(coord::normalized, address::clamp_to_edge, filter::linear, mip_filter::linear);
    constexpr sampler brushed(coord::normalized, address::repeat, filter::linear, mip_filter::linear);
    float2 die = _surface.diffuseTexcoord;
    float3 n = normalize(_surface.normal);

    // Undo the view and carriage transforms so the grain stays on the metal.
    float3 p = vPos + float3(0, pose.z, pose.w);
    float3 north = float3(0, cos(pose.y), sin(pose.y));
    float z = dot(p, float3(0, -north.z, north.y));
    float3 local = float3(p.x * cos(pose.x) - z * sin(pose.x), dot(p, north),
                          p.x * sin(pose.x) + z * cos(pose.x));
    // Two oblique planes avoid a cylindrical seam at the poles. Mip filtering
    // keeps the fine pits stable as the die moves through the highlight.
    float3 grit = grainField.sample(brushed, (local.xy + local.z * float2(0.73, -0.41)) * 2.66).rgb
                + grainField.sample(brushed, (local.yz + local.x * float2(-0.51, 0.68)) * 2.21).rgb - 1.0;
    float3 vis = dieVisibility.sample(relief, die + float2(10, 0)).rgb;
    // View-normal MatCaps from scripts/bake-typeball-metal.py. Keep the
    // surface texture in object space and its reflection in camera space.
    float3 up = normalize(p);
    float3 key = normalize(float3(-0.36, 0.55, 0.76));
    float lean = length(n - up);
    float grain = die.x >= 0.0 ? 0.065 : 0.026;
    float3 micro = normalize(n + grain * grit);
    float2 disc = micro.xy;
    disc *= min(1.0, 0.977 / max(0.001, length(disc)));
    float2 uv = 0.5 + float2(0.48, -0.48) * disc;
    float3 color;
    if (die.x >= 0.0) {
        // A blasted face, polished bevel and occluded foot on the same raised die.
        float3 frost = frostStudio.sample(studio, uv).rgb;
        float3 bevel = bevelStudio.sample(studio, uv).rgb;
        float tall = smoothstep(0.03, 0.92, die.y);
        float shoulder = smoothstep(0.72, 0.90, die.y) * (1.0 - smoothstep(0.94, 1.0, die.y));
        float light = max(0.0, dot(n, key));
        // Dark recessed foot, warm nickel face and a narrow light-facing chamfer.
        float3 wall = bevel * (0.05 + 0.68 * tall) + 0.018 * tall * light;
        wall += shoulder * (0.025 + 0.63 * light * light);
        float face = smoothstep(0.945, 0.998, die.y);
        float3 nickel = frost * (0.92 + 0.15 * light);
        color = mix(wall, nickel, face);
        // The chosen die is ivory and its neighbours recede, so it reads through the lens.
        float ink = (1.0 - step(0.5, abs(die.x - selectedSlot))) * inkAmount;
        float3 ivory = float3(0.86, 0.76, 0.56) * (0.62 + 0.50 * light) + 0.12 * frost;
        color = mix(color, mix(wall * float3(0.95, 0.86, 0.68), ivory, smoothstep(0.90, 0.985, die.y)), ink);
        if (selectedSlot >= 0.0) color *= mix(0.80, 1.0, ink);
    } else if (die.x < -3.5 && die.x > -6.0) {
        color = die.x < -4.5 ? bevelStudio.sample(studio, uv).rgb * 0.68 : float3(0.005);
    } else if (die.x < -2.5 && die.x > -6.0) {
        float r = length(local.xz);
        float3 steel = bevelStudio.sample(studio, uv).rgb;
        // Turned finish: the streak faces the viewer whatever the ball's spin.
        float front = dot(float2(p.x, z), float2(-0.33, 0.944)) / max(0.001, r);
        float streak = pow(max(0.0, front), 3.0) + 0.35 * pow(max(0.0, -front), 4.0);
        steel = (0.22 + 0.25 * steel + 0.79 * streak * smoothstep(0.23, 0.36, r)) * float3(0.79, 0.74, 0.65);
        steel *= 1.0 - 0.84 * smoothstep(0.488, 0.508, r);
        float edge = smoothstep(0.235, 0.25, r) * (1.0 - smoothstep(0.25, 0.268, r));
        color = mix(satinStudio.sample(studio, uv).rgb * 0.48 + 0.008, steel, smoothstep(0.25, 0.26, r)) * (1.0 - 0.6 * edge);
    } else if (die.x < -1.5 && die.x > -6.0) {
        color = satinStudio.sample(studio, uv).rgb
              * mix(0.10, 0.55, smoothstep(0.93, 0.95, -local.y / length(p))) + 0.004;
    } else {
        color = satinStudio.sample(studio, uv).rgb;
        // A shallow rolled lip catches the upper-left softbox. Deep grooves
        // stay dark, without a bright outline on both sides of every seam.
        float roll = dot(n - up, key);
        color += smoothstep(0.07, 0.49, roll) * (color * 0.32 + 0.16);
        color *= 1.0 - 0.76 * smoothstep(0.07, 0.40, lean) * (1.0 - smoothstep(-0.08, 0.10, roll));
        if (die.x < -6.0) {
            float3 east = normalize(cross(north, n));
            float2 light = float2(dot(key, east), dot(key, cross(n, east)));
            float blocked = clamp(vis.r + 1.1 * dot(vis.gb - 0.5, light), 0.0, 1.0);
            color *= 0.16 + 0.84 * pow(1.0 - blocked, 2.1);
        }
    }
    // The lower seat and fork hide part of the light. Stay in carriage
    // space while the engraved panels rotate through the contact area.
    float2 seat = vPos.xy;
    float rim = smoothstep(0.70, 0.99, abs(seat.x)) * (1.0 - smoothstep(-0.36, 0.08, seat.y));
    float base = 1.0 - smoothstep(-0.95, -0.48, seat.y);
    _surface.diffuse.rgb = color * (1.0 - 0.18 * rim - 0.15 * base) * (1.0 + grain * 2.3 * grit.z);
    """

    private func setupScene() {
        scene.background.contents = UIColor.clear

        // Leave room for raised type at the silhouette.
        let camNode = SCNNode()
        let cam = SCNCamera()
        cam.usesOrthographicProjection = true
        // SceneKit takes the half-height of the square viewport.
        cam.orthographicScale = Double(SelectricLayout.Keybed.cameraSpan) / 2
        cam.zNear = 0.5
        cam.zFar = 20
        camNode.camera = cam
        camNode.position = SCNVector3(0, 0, Self.cameraDistance)
        camNode.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(camNode)

        ballMaterial.lightingModel = .constant
        ballMaterial.shaderModifiers = [.geometry: Self.lensGeometry, .surface: Self.metalFinish]
        guard loadMap("grain", as: "grainField", color: false),
              loadMap("satin", as: "satinStudio", color: true),
              loadMap("face", as: "frostStudio", color: true),
              loadMap("edge", as: "bevelStudio", color: true) else { return }
        ballNode.geometry = TypeWheelAssetCache.mesh("shell")
        ballNode.geometry?.materials = [ballMaterial]
        ballNode.addChildNode(diesNode)
        carriagePivot.addChildNode(ballNode)
        scene.rootNode.addChildNode(carriagePivot)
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
    }

    private var currentBall: Ball {
        Ball(wheel: activeWheel, yaw: yaw, tilt: tilt, slot: inkedSlot, ink: visibleInk)
    }

    private func beginExchange(to wheel: TypeWheel, at time: CFTimeInterval) {
        show(outgoing: currentBall)
        pendingWheel = nil
        exchange = Exchange(zero: time)
        travelTime = 0
        installWheel(wheel)
    }

    /// 换回离场的球：两只球对调身份，从当前位置倒着走。
    private func reverse(at now: CFTimeInterval) {
        guard var ex = exchange, let back = outgoing else { return }
        let u = min(1, max(0, ex.progress(at: now)))
        show(outgoing: currentBall)
        travelTime = 0
        installWheel(back.wheel)
        yaw = back.yaw
        tilt = back.tilt
        inkedSlot = back.slot
        inkAmount = back.ink
        for material in materials {
            material.setValue(NSNumber(value: visibleInk), forKey: "inkAmount")
            material.setValue(NSNumber(value: Float(back.slot)), forKey: "selectedSlot")
        }
        ex.backward.toggle()
        ex.zero = ex.backward ? now + u * SelectricMotion.exchangeDuration : now - u * SelectricMotion.exchangeDuration
        exchange = ex
        placeBalls(at: now)
        applyTransforms()
    }

    private func show(outgoing ball: Ball) {
        outgoing = ball
        guard let shell = ballNode.geometry?.copy() as? SCNGeometry,
              let dies = diesNode.geometry?.copy() as? SCNGeometry else { return }
        let parts: (pivot: SCNNode, ball: SCNNode, dies: SCNNode, material: SCNMaterial)
        if let ghost {
            parts = ghost
        } else {
            let material = SCNMaterial()
            material.lightingModel = .constant
            material.shaderModifiers = ballMaterial.shaderModifiers
            for (key, map) in studioMaps { material.setValue(map, forKey: key) }
            parts = (SCNNode(), SCNNode(), SCNNode(), material)
            parts.ball.addChildNode(parts.dies)
            parts.pivot.addChildNode(parts.ball)
            scene.rootNode.addChildNode(parts.pivot)
            ghost = parts
        }
        shell.materials = [parts.material]
        dies.materials = [parts.material]
        parts.ball.geometry = shell
        parts.dies.geometry = dies
        parts.material.setValue(ballMaterial.value(forKey: "dieVisibility"), forKey: "dieVisibility")
        parts.material.setValue(NSNumber(value: Float(ball.slot)), forKey: "selectedSlot")
        parts.material.setValue(NSNumber(value: ball.ink), forKey: "inkAmount")
    }

    private func installWheel(_ wheel: TypeWheel) {
        activeWheel = wheel
        let assets = cache.wheelAssets(for: wheel, loader: textureLoader)
        if let geometry = assets.mesh {
            geometry.materials = [ballMaterial]
        }
        if let occlusion = assets.occlusion {
            let property = SCNMaterialProperty(contents: occlusion)
            for material in materials { material.setValue(property, forKey: "dieVisibility") }
        }
        diesNode.geometry = assets.mesh
        scnView.isHidden = ballNode.geometry == nil || assets.mesh == nil || scnView.device == nil
        fallback.isHidden = !scnView.isHidden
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
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        for material in materials {
            material.setValue(NSNumber(value: visibleInk), forKey: "inkAmount")
            material.setValue(NSNumber(value: Float(slot)), forKey: "selectedSlot")
        }
        SCNTransaction.commit()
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
            if ex.backward ? u <= 0 : u >= 1 { exchange = nil }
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
    var renderedInk: (slot: Int, amount: Float) {
        func value(_ key: String) -> Float { (ballMaterial.value(forKey: key) as? NSNumber)?.floatValue ?? -1 }
        return (Int(value("selectedSlot")), value("inkAmount"))
    }

    private func applyTransforms() {
        let strike = Float(strikeDepth)
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        let lens: Float = showsLoupe ? 1 : 0
        renderedLensEnabled = lens
        // 两只球骑同一个字车：击打和色带一起动，换球只差纵向位置。
        func place(_ pivot: SCNNode, _ ball: SCNNode, _ material: SCNMaterial,
                   yaw: Float, tilt: Float, offsetY: Float, ink: Float) {
            // Orthographic projection needs a visible lift towards the ribbon at impact.
            let offset = SCNVector3(0, strike * 0.048 + Float(ribbonLift) * 0.038 + offsetY, -strike * 0.207)
            pivot.position = offset
            let pitch = tilt - 0.089 * strike
            material.setValue(NSNumber(value: ink), forKey: "inkAmount")
            material.setValue(NSValue(scnVector4: SCNVector4(yaw, pitch, -offset.y, Self.cameraDistance - offset.z)),
                              forKey: "pose")
            material.setValue(NSNumber(value: lens), forKey: "lensEnabled")
            pivot.eulerAngles = SCNVector3(pitch, 0, 0)
            // Ball spins cleanly around its local polar axis (Y)
            ball.eulerAngles = SCNVector3(0, yaw, 0)
            // R55 冲击时放大 5%。
            let scale = 1 + 0.05 * max(0, strike)
            ball.scale = SCNVector3(scale, scale, scale)
        }
        place(carriagePivot, ballNode, ballMaterial, yaw: yaw, tilt: tilt, offsetY: mainOffset, ink: visibleInk)
        if let ghost {
            ghost.pivot.isHidden = exchange == nil
            if exchange != nil, let outgoing {
                place(ghost.pivot, ghost.ball, ghost.material, yaw: outgoing.yaw, tilt: outgoing.tilt,
                      offsetY: ghostOffset, ink: outgoing.ink)
            }
        }
        lensEdgeView.isHidden = !showsLoupe || scnView.isHidden
        SCNTransaction.commit()
        scnView.setNeedsDisplay()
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
        let lensRadius: Float = 0.56
        let px = Float(SelectricLayout.Keybed.cameraSpan) / Float(height)
        let ulx: Float = -0.6, uly: Float = 0.8
        let halfW = Float(width) * 0.5
        let halfH = Float(height) * 0.5
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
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
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(bytes) as CFData),
              let cg = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                               bytesPerRow: width * 4, space: space,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        return UIImage(cgImage: cg, scale: scale, orientation: .up)
    }
}
