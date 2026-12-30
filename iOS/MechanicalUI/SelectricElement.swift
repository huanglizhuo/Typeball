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
    private let magMaterial = SCNMaterial()
    private let magPivot = SCNNode()
    private let magBall = SCNNode()
    private let magDies = SCNNode()
    private let loupeMountView = LoupeMountView()

    private let fallback = UILabel()
    private(set) var activeWheel: TypeWheel = .letters
    private(set) var pendingWheel: TypeWheel?
    private var waitingForStrike = false
    private var waitingSince: CFTimeInterval = 0
    private var ink = SelectricInk()

    // MARK: - Wheel Assets

    private let cache = TypeWheelAssetCache()

    // MARK: - Animation State

    private struct Exchange {
        var start, stowed, rise, end: CFTimeInterval
        let from: Float
        let retract: Bool
    }
    private var exchange: Exchange?
    private(set) var dropDepth: Float = 0
    var cachedWheelCount: Int { cache.count }

    private(set) var yaw: Float = 0, tilt: Float = 0
    private var initialYaw: Float = 0, initialTilt: Float = 0
    private var destinationYaw: Float = 0, destinationTilt: Float = 0
    private var startTime: CFTimeInterval = 0, travelTime: CFTimeInterval = 0
    private var sameKeyKick: Float = 0

    private var strikeStart: CFTimeInterval = 0
    private var strikeActive = false
    private var inkAmount: Float = 0
    private var inkedSlot = -1
    /// 选中了但还没击打的字，换球装上也不能先黑。
    private var awaitingStrike = false
    /// 退格没有击打，字球对准时变黑。
    private var inkOnArrival = false
    private(set) var strikeDepth: CGFloat = 0
    private(set) var ribbonLift: CGFloat = 0
    var onSound: ((SelectricSound) -> Void)?
    private(set) var renderedLoupeY: Float?

    // A persistent magnifier must never disclose a password, even on leaving the field.
    var secure = false {
        didSet {
            guard oldValue != secure else { return }
            _ = select(FunctionKeyID.return, at: CACurrentMediaTime(), duration: 0)
            applyTransforms()
        }
    }
    private var materials: [SCNMaterial] { [ballMaterial, magMaterial] }
    var escapementTime: CFTimeInterval? {
        guard strikeActive, strikeStrength == 1 else { return nil }
        return strikeStart + SelectricMotion.escapement
    }
    private var cues = SelectricStrikeCues()
    private var strikeStrength: CGFloat = 1

    var isAnimating: Bool { exchange != nil || waitingForStrike || travelTime > 0 || strikeActive }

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
        loupeMountView.frame = bounds
        loupeMountView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(loupeMountView)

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
        for material in materials { material.setValue(SCNMaterialProperty(contents: map), forKey: key) }
        return true
    }

    private static let magnifyGeometry = """
    #pragma arguments
    float loupeAxisY;
    #pragma varyings
    float2 lensPoint;
    float3 originalViewPos;
    #pragma body
    float3 origView = (scn_node.modelViewTransform * _geometry.position).xyz;
    float2 center = float2(0.0, loupeAxisY);
    float2 ideal = (origView.xy - center) * 2.2 * \(Float(SelectricLayout.Keybed.elementRadius));
    float q = min(length(ideal) / 14.55, 1.056);
    float t = q / (1.0 + 0.056 * q*q*q*q);
    out.lensPoint = ideal / (1.0 + 0.056 * t*t*t*t);
    out.originalViewPos = origView;
    float2 projectedXY = center + out.lensPoint / \(Float(SelectricLayout.Keybed.elementRadius));
    // Keep the view-space depth shift in front of the whole unmagnified depth range.
    float4 worldTarget = scn_frame.inverseViewTransform * float4(projectedXY, origView.z + 3.0, 1.0);
    _geometry.position = scn_node.inverseModelTransform * worldTarget;
    """

    // Based on the Android GLES surface shader; output is linear and SceneKit encodes it to sRGB.
    private static func metalFinish(magnified: Bool) -> String {
        let varyings = magnified ? """
        #pragma varyings
        float2 lensPoint;
        float3 originalViewPos;
        """ : ""
        let locals = magnified
            ? "float2 lensP = in.lensPoint; float3 vPos = in.originalViewPos;"
            : "float2 lensP = float2(0.0); float3 vPos = _surface.position;"
        let cut = magnified
            ? "if (dot(lensP, lensP) > 14.12 * 14.12) { discard_fragment(); }"
            : ""
        let glass = magnified ? """
                float2 glassUV = 0.5 + lensP * float2(1.0, -1.0) / 32.0;
                float3 reflected = glassStudio.sample(studio, glassUV, level(0.0)).rgb;
                float smoothPanel = 1.0 - smoothstep(0.035, 0.26, lean);
                color = mix(color, reflected, smoothPanel * 0.88);
        """ : ""
        return """
        #pragma arguments
        texture2d<float> satinStudio;
        texture2d<float> glassStudio;
        texture2d<float> frostStudio;
        texture2d<float> bevelStudio;
        texture2d<float> dieVisibility;
        texture2d<float> grainField;
        float selectedSlot;
        float inkAmount;
        float4 pose;
        \(varyings)
        #pragma body
        \(locals)
        \(cut)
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
        // Each probe was exposed in the same Cycles rig. Keep the surface
        // texture in object space and its reflection in camera space.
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
            float3 wall = bevel * (0.19 + 0.84 * tall) + 0.035 * tall * light;
            wall += shoulder * (0.10 + 0.28 * light);
            float face = smoothstep(0.945, 0.998, die.y);
            color = mix(wall, frost * (0.87 + 0.16 * light), face);
            // Carbon ink still has a grazing highlight and a raised, bevelled edge.
            float ink = (1.0 - step(0.5, abs(die.x - selectedSlot))) * inkAmount;
            float3 carbon = float3(0.007, 0.006, 0.005) + 0.024 * bevel + shoulder * 0.036 * light;
            color = mix(color, carbon, ink);
        } else if (die.x < -3.5 && die.x > -6.0) {
            color = die.x < -4.5 ? satinStudio.sample(studio, uv).rgb * 0.51 : float3(0.005);
        } else if (die.x < -2.5 && die.x > -6.0) {
            float r = length(local.xz);
            float3 steel = bevelStudio.sample(studio, uv).rgb;
            // Turned finish: the streak faces the viewer whatever the ball's spin.
            float front = z / max(0.001, length(float2(p.x, z)));
            float streak = pow(max(0.0, front), 5.0) + 0.35 * pow(max(0.0, -front), 4.0);
            steel = (0.16 + 0.34 * steel + 0.85 * streak * smoothstep(0.22, 0.46, r)) * float3(0.66, 0.61, 0.545);
            float edge = smoothstep(0.235, 0.25, r) * (1.0 - smoothstep(0.25, 0.268, r));
            color = mix(satinStudio.sample(studio, uv).rgb * float3(0.16, 0.22, 0.32), steel, smoothstep(0.25, 0.26, r)) * (1.0 - 0.6 * edge);
        } else if (die.x < -1.5 && die.x > -6.0) {
            color = satinStudio.sample(studio, uv).rgb * float3(0.56, 0.74, 1.0)
                  * mix(0.10, 0.55, smoothstep(0.93, 0.95, -local.y / length(p))) + 0.004;
        } else {
            color = satinStudio.sample(studio, uv).rgb;
            \(glass)
            // A shallow rolled lip catches the upper-left softbox. Deep grooves
            // stay dark, without a bright outline on both sides of every seam.
            float roll = dot(n - up, key);
            color += smoothstep(0.07, 0.49, roll) * (color * 0.32 + 0.028);
            color *= 1.0 - 0.46 * smoothstep(0.07, 0.40, lean) * (1.0 - smoothstep(-0.08, 0.10, roll));
            if (die.x < -6.0) {
                float3 east = normalize(cross(north, n));
                float2 light = float2(dot(key, east), dot(key, cross(n, east)));
                float blocked = clamp(vis.r + 1.1 * dot(vis.gb - 0.5, light), 0.0, 1.0);
                color *= 0.28 + 0.72 * pow(1.0 - blocked, 1.55);
            }
        }
        // The lower seat and fork hide part of the light. Stay in carriage
        // space while the engraved panels rotate through the contact area.
        float2 seat = vPos.xy;
        float rim = smoothstep(0.70, 0.99, abs(seat.x)) * (1.0 - smoothstep(-0.36, 0.08, seat.y));
        float base = 1.0 - smoothstep(-0.95, -0.48, seat.y);
        _surface.diffuse.rgb = color * (1.0 - 0.15 * rim - 0.12 * base) * (1.0 + grain * 2.3 * grit.z);
        """
    }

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
        ballMaterial.shaderModifiers = [.surface: Self.metalFinish(magnified: false)]
        magMaterial.lightingModel = .constant
        magMaterial.shaderModifiers = [.geometry: Self.magnifyGeometry, .surface: Self.metalFinish(magnified: true)]
        guard loadMap("grain", as: "grainField", color: false),
              loadMap("satin", as: "satinStudio", color: true),
              loadMap("face", as: "frostStudio", color: true),
              loadMap("edge", as: "bevelStudio", color: true),
              loadMap("optic", as: "glassStudio", color: true) else { return }
        ballNode.geometry = TypeWheelAssetCache.mesh("shell")
        ballNode.geometry?.materials = [ballMaterial]
        ballNode.addChildNode(diesNode)
        carriagePivot.addChildNode(ballNode)
        scene.rootNode.addChildNode(carriagePivot)

        // Second pass of the same meshes, projected into the lens aperture.
        magBall.geometry = TypeWheelAssetCache.mesh("shell")
        magBall.geometry?.materials = [magMaterial]
        magBall.renderingOrder = 10
        magDies.renderingOrder = 10
        magBall.addChildNode(magDies)
        magPivot.addChildNode(magBall)
        scene.rootNode.addChildNode(magPivot)
    }

    // MARK: - Wheel Switching & Key Selection

    private static let downDuration: CFTimeInterval = 0.13
    private static let latchDuration: CFTimeInterval = 0.02
    private static let upDuration: CFTimeInterval = 0.16
    /// 击打开始后色带离纸、可以沉球的时点。
    private static let ribbonClear: CFTimeInterval = 0.14

    func setWheel(_ wheel: TypeWheel, animated: Bool) {
        if !animated || UIAccessibility.isReduceMotionEnabled || window == nil {
            let now = CACurrentMediaTime()
            advance(to: now)
            strikeActive = false
            strikeDepth = 0
            ribbonLift = 0
            exchange = nil
            pendingWheel = nil
            waitingForStrike = false
            dropDepth = 0
            installWheel(wheel)
            applyTransforms()
            return
        }
        let now = CACurrentMediaTime()
        advance(to: now)
        if waitingForStrike, wheel == activeWheel {
            pendingWheel = nil
            waitingForStrike = false
            exchange = nil
            return
        }
        // 还没沉到底就切回原球：原地升回，不再换一次。
        if let ex = exchange, !ex.retract, now < ex.stowed, wheel == activeWheel, pendingWheel != nil {
            pendingWheel = nil
            let up = max(0.04, Self.upDuration * Double(dropDepth))
            exchange = Exchange(start: now, stowed: now, rise: now, end: now + up, from: dropDepth, retract: true)
            return
        }
        guard wheel != (pendingWheel ?? activeWheel) else { return }
        pendingWheel = wheel
        if awaitingStrike && !strikeActive {
            waitingForStrike = true
            waitingSince = now
            exchange = nil
        } else {
            let delay = strikeActive ? max(0, strikeStart + Self.ribbonClear - now) : 0
            scheduleExchange(startingAt: now + delay, from: dropDepth)
        }
    }

    private func scheduleExchange(startingAt start: CFTimeInterval, from: Float, budget: CFTimeInterval? = nil) {
        var down = Self.downDuration * Double(max(0, 1 - from))
        var latch = Self.latchDuration
        var up = Self.upDuration
        if let budget, budget > 0 {
            let total = down + latch + up
            let scale = min(1, budget / total)
            down *= scale
            latch *= scale
            up *= scale
        }
        let stowed = start + down
        let rise = stowed + latch
        exchange = Exchange(start: start, stowed: stowed, rise: rise, end: rise + up, from: from, retract: false)
    }

    private func installWheel(_ wheel: TypeWheel) {
        activeWheel = wheel
        let assets = cache.wheelAssets(for: wheel, loader: textureLoader)
        if let geometry = assets.mesh {
            geometry.materials = [ballMaterial]
            magDies.geometry = geometry.copy() as? SCNGeometry
            magDies.geometry?.materials = [magMaterial]
        }
        if let occlusion = assets.occlusion {
            let property = SCNMaterialProperty(contents: occlusion)
            for material in materials { material.setValue(property, forKey: "dieVisibility") }
        }
        diesNode.geometry = assets.mesh
        scnView.isHidden = ballNode.geometry == nil || assets.mesh == nil || scnView.device == nil
        fallback.isHidden = !scnView.isHidden
        // 换球途中已有新键在转：保留它的转动与目标字模，不抢回首页字。
        guard travelTime == 0 else {
            if awaitingStrike { inkAmount = 0 }
            for material in materials { material.setValue(NSNumber(value: inkAmount), forKey: "inkAmount") }
            return
        }
        let selected = ink.cell(on: wheel)
        if let cell = selected ?? SelectricCharacterMap(wheel.home, on: wheel) {
            yaw = cell.yaw
            tilt = cell.tilt
            let printed = selected != nil && !awaitingStrike && !(strikeActive && strikeStrength == 1)
            inkAmount = printed ? 1 : 0
            highlight(cell, inked: selected != nil, resetInk: false)
        }
        applyTransforms()
    }

    private func highlight(_ cell: SelectricCharacterMap, inked: Bool = true, resetInk: Bool = true) {
        fallback.text = cell.glyph
        let slot = inked ? cell.slot : -1
        // 同一个字再打，一直是黑的。
        if resetInk, slot != inkedSlot { inkAmount = 0 }
        inkedSlot = slot
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        for material in materials {
            material.setValue(NSNumber(value: inkAmount), forKey: "inkAmount")
            material.setValue(NSNumber(value: Float(slot)), forKey: "selectedSlot")
        }
        SCNTransaction.commit()
    }

    /// 返回字球是否有这个字。
    @discardableResult
    func select(_ key: String, at now: CFTimeInterval, duration: CFTimeInterval) -> Bool {
        let wheel = pendingWheel ?? activeWheel
        if key == FunctionKeyID.return {
            ink = SelectricInk()
            if let home = SelectricCharacterMap(wheel.home, on: wheel) {
                aim(at: home, inked: false, now: now, duration: duration * 2.6)
            }
            return false
        }
        if secure { return false }
        guard let angles = ink.select(key, on: wheel) else { return false }
        awaitingStrike = duration > 0
        aim(at: angles, inked: true, now: now, duration: duration, audible: true)
        return true
    }

    func backspace(context: String?, at now: CFTimeInterval) {
        let wheel = pendingWheel ?? activeWheel
        onSound?(.reverse)
        let restored = ink.restore(before: secure ? nil : context, on: wheel)
        awaitingStrike = false
        guard let angles = restored ?? SelectricCharacterMap(wheel.home, on: wheel) else { return }
        let reduced = UIAccessibility.isReduceMotionEnabled
        aim(at: angles, inked: restored != nil, now: now, duration: reduced ? 0 : 0.086)
        inkOnArrival = restored != nil && !reduced
        if !reduced {
            // A short take-up impulse, with no second print action.
            strikeStart = now
            strikeStrength = 0.44
            strikeActive = true
        }
    }

    private func aim(at angles: SelectricCharacterMap, inked: Bool, now: CFTimeInterval, duration: CFTimeInterval, audible: Bool = false) {
        advance(to: now)
        inkOnArrival = false
        if waitingForStrike || exchange != nil {
            if duration <= 0 {
                settleExchange()
            } else if let ex = exchange, !ex.retract, now >= ex.stowed, dropDepth > 0,
                      (pendingWheel ?? activeWheel) == activeWheel {
                let up = max(0.001, min(duration, Self.upDuration * Double(dropDepth)))
                exchange = Exchange(start: now, stowed: now, rise: now, end: now + up, from: dropDepth, retract: true)
                pendingWheel = nil
                waitingForStrike = false
            } else if let target = pendingWheel, target != activeWheel || dropDepth > 0.001 {
                scheduleExchange(startingAt: now, from: dropDepth, budget: duration)
                waitingForStrike = false
            } else {
                waitingForStrike = false
                exchange = nil
                pendingWheel = nil
                dropDepth = 0
            }
        }
        strikeActive = false
        strikeDepth = 0
        ribbonLift = 0
        highlight(angles, inked: inked)
        initialYaw = yaw
        initialTilt = tilt
        // Shortest angular path within ±π
        let delta = angles.yaw - yaw
        let wrapped = atan2(sin(delta), cos(delta))
        destinationYaw = yaw + wrapped
        destinationTilt = angles.tilt
        let turn = SelectricSound.rotation(yaw: wrapped, tilt: destinationTilt - initialTilt)
        sameKeyKick = turn == nil ? 0.16 : 0
        if audible, duration > 0, let turn { onSound?(turn) }
        // Allow the selector to pass its detent slightly, then settle at impact.
        travelTime = duration
        startTime = now
        if duration == 0 {
            // 没有击打动画（减弱动态效果），立即是黑的。
            if inked { inkAmount = 1 }
            yaw = destinationYaw
            tilt = destinationTilt
            applyTransforms()
        }
    }

    private func settleExchange() {
        if let pendingWheel { installWheel(pendingWheel) }
        exchange = nil
        pendingWheel = nil
        waitingForStrike = false
        dropDepth = 0
    }

    func strike(at now: CFTimeInterval) {
        guard !secure, !UIAccessibility.isReduceMotionEnabled else { return }
        // Input stays immediate. The die must be aligned at contact and after the wheel swap.
        let alignment = startTime + travelTime
        strikeStrength = 1
        strikeStart = max(now, max(alignment, exchange?.end ?? now) - SelectricMotion.contact)
        cues = SelectricStrikeCues()
        strikeActive = true
        awaitingStrike = false
        strikeDepth = 0
        ribbonLift = 0
    }

    func advance(to time: CFTimeInterval) {
        var needsRender = false
        if waitingForStrike {
            if strikeActive {
                waitingForStrike = false
                scheduleExchange(startingAt: max(time, strikeStart + Self.ribbonClear), from: dropDepth)
            } else if time - waitingSince > 0.3, pendingWheel != nil {
                // 选字后一直没有击打（例如滑动取消）：兜底照常换球。
                waitingForStrike = false
                scheduleExchange(startingAt: time, from: dropDepth)
            }
            needsRender = true
        }
        if let ex = exchange {
            if ex.retract {
                let t = min(1, max(0, (time - ex.start) / max(0.0001, ex.end - ex.start)))
                dropDepth = ex.from * Float((1 - t) * (1 - t))
                if time >= ex.end {
                    exchange = nil
                    pendingWheel = nil
                    dropDepth = 0
                }
            } else {
                if time < ex.start {
                    dropDepth = ex.from
                } else if time < ex.stowed {
                    let u = (time - ex.start) / max(0.0001, ex.stowed - ex.start)
                    // 下沉先慢后快（平方）。
                    dropDepth = ex.from + (1 - ex.from) * Float(u * u)
                } else {
                    if let next = pendingWheel, activeWheel != next {
                        installWheel(next)
                    }
                    if time < ex.rise {
                        dropDepth = 1
                    } else if time < ex.end {
                        let u = (time - ex.rise) / max(0.0001, ex.end - ex.rise)
                        // 上升先快后慢（平方）。
                        dropDepth = Float((1 - u) * (1 - u))
                    } else {
                        exchange = nil
                        pendingWheel = nil
                        dropDepth = 0
                    }
                }
            }
            needsRender = true
        }

        if strikeActive {
            let elapsed = time - strikeStart
            if strikeStrength == 1, let sound = cues.advance(to: elapsed) { onSound?(sound) }
            strikeDepth = strikeStrength * SelectricMotion.strike(elapsed)
            ribbonLift = strikeStrength == 1 ? SelectricMotion.ribbon(elapsed) : 0
            // 只增不减：回格的短冲程不动墨色。
            if strikeStrength == 1, inkedSlot >= 0 { inkAmount = max(inkAmount, Float(SelectricMotion.ink(elapsed))) }
            if elapsed >= 0.212 { strikeActive = false }
            needsRender = true
        }

        if travelTime > 0 {
            let t = Float(min(1, max(0, (time - startTime) / travelTime)))
            let k = Float(SelectricMotion.turn(Double(t)))
            let kick = sameKeyKick * sin(.pi * t) * (1 - t)
            yaw = initialYaw + (destinationYaw - initialYaw) * k + kick
            tilt = initialTilt + (destinationTilt - initialTilt) * k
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
        // Orthographic projection needs a visible lift towards the ribbon at impact.
        let offset = SCNVector3(0, strike * 0.048 + Float(ribbonLift) * 0.038 - dropDepth * 2.25, -strike * 0.207)
        carriagePivot.position = offset
        let pitch = tilt - 0.089 * strike
        let spin = yaw
        let pose = SCNVector4(spin, pitch, -offset.y, Self.cameraDistance - offset.z)
        for material in materials {
            material.setValue(NSNumber(value: inkAmount), forKey: "inkAmount")
            material.setValue(NSValue(scnVector4: pose), forKey: "pose")
        }
        carriagePivot.eulerAngles = SCNVector3(pitch, 0, 0)
        // Ball spins cleanly around its local polar axis (Y)
        ballNode.eulerAngles = SCNVector3(0, spin, 0)
        // The lens follows the face of the die through the strike, but never spins.
        let loupeY: Float? = secure ? nil : offset.y + sin(0.089 * strike)
        renderedLoupeY = loupeY
        magPivot.isHidden = loupeY == nil
        magPivot.position = offset
        magPivot.eulerAngles = SCNVector3(pitch, 0, 0)
        magBall.eulerAngles = SCNVector3(0, spin, 0)
        magMaterial.setValue(NSNumber(value: loupeY ?? 0), forKey: "loupeAxisY")
        loupeMountView.isHidden = loupeY == nil || scnView.isHidden
        loupeMountView.loupeY = loupeY
        SCNTransaction.commit()
        scnView.setNeedsDisplay()
    }
}

/// Premultiplied overlay of the Blender lens mount in display space, matching Android's downsample pass.
private final class LoupeMountView: UIView {
    var loupeY: Float? { didSet { setNeedsDisplay() } }
    private var image: CGImage?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        if let url = TypewriterSkin.artwork("typeball-loupe", extension: "png") {
            image = UIImage(contentsOfFile: url.path)?.cgImage
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    private static func smoothstep(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat {
        let t = min(1, max(0, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    override func draw(_ rect: CGRect) {
        guard let loupeY, let image, bounds.width > 0, bounds.height > 0 else { return }
        let h = bounds.height
        let scalePt = h / SelectricLayout.Keybed.cameraSpan
        let elementRadius = SelectricLayout.Keybed.elementRadius
        let kPt = scalePt / elementRadius
        let cx = bounds.width / 2
        let cy = bounds.height / 2 - CGFloat(loupeY) * scalePt
        let deltaP = max(CGFloat(loupeY), 0) * elementRadius
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.interpolationQuality = .high

        func drawSlice(px0: CGFloat, px1: CGFloat) {
            let clipX0 = max(px0, -30.5), clipX1 = min(px1, 30.5)
            guard clipX1 > clipX0 else { return }
            let shift = kPt * deltaP * Self.smoothstep(16.5, 25.0, abs((px0 + px1) / 2))
            let full = CGRect(x: cx - 32 * kPt, y: cy - 20 * kPt + shift, width: 64 * kPt, height: 40 * kPt)
            let clip = CGRect(x: cx + clipX0 * kPt, y: cy - 17.3 * kPt + shift,
                              width: (clipX1 - clipX0) * kPt, height: 34.6 * kPt).intersection(bounds)
            guard !clip.isNull, !clip.isEmpty else { return }
            ctx.saveGState()
            ctx.clip(to: clip)
            ctx.draw(image, in: full)
            ctx.restoreGState()
        }

        if deltaP == 0 {
            drawSlice(px0: -32, px1: 32)
        } else {
            let strips = 64, step = 64.0 / CGFloat(strips)
            for i in 0..<strips {
                let x0 = -32 + CGFloat(i) * step
                drawSlice(px0: x0, px1: x0 + step)
            }
        }
    }
}
