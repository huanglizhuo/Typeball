import UIKit
import MetalKit

/// `.bin`：UInt32 顶点数 + 32 字节顶点（位置、法线、uv）+ UInt16 索引，整个文件就是一个缓冲。
struct TypeballMesh {
    let buffer: MTLBuffer
    let indexOffset, indexCount: Int
}

struct TypeWheelAssets {
    let mesh: TypeballMesh?
    let occlusion: MTLTexture?
}

/// 一只球在这一帧里的样子。
struct TypeballBall {
    let mesh: TypeballMesh
    let occlusion: MTLTexture
    let yaw, pitch: Float
    let offset: SIMD3<Float>
    let scale: Float
    let slot: Int
    let ink: Float
}

/// 网格和贴图跟随一个 SelectricElement 释放。
final class TypeballAssets {
    let preloadQueue = DispatchQueue(label: "com.clothpath.typeball.wheel-preload", qos: .userInitiated)
    /// 球壳和共用贴图；缺一样就画不了球。贴图顺序即着色器的纹理序号。
    let body: (shell: TypeballMesh, maps: [MTLTexture])?
    private var wheels: [TypeWheel: TypeWheelAssets] = [:]
    private let lock = NSLock()

    init() {
        // Cycles captures use the same area lights and AgX transform as the Blender preview.
        let maps = [("grain", false), ("satin", true), ("face", true), ("edge", true)]
            .compactMap { Self.texture($0.0, color: $0.1) }
        if maps.count == 4, let shell = Self.mesh("shell") {
            body = (shell, maps)
        } else {
            body = nil
        }
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return wheels.count
    }

    func preloadAll() {
        for wheel in TypeWheel.allCases { _ = wheelAssets(for: wheel) }
    }

    func wheelAssets(for wheel: TypeWheel) -> TypeWheelAssets {
        // 加载也在锁内：一只球约 10 ms，等后台预载做完比两边各载一份划算。
        lock.lock()
        defer { lock.unlock() }
        if let cached = wheels[wheel] { return cached }
        // The occlusion atlas stores linear visibility data, not colors.
        let made = TypeWheelAssets(mesh: Self.mesh(wheel.rawValue),
                                   occlusion: Self.texture(wheel.rawValue + "-occlusion", color: false))
        wheels[wheel] = made
        return made
    }

    /// 直接映射文件给 GPU：干净的文件页不计入扩展的内存。
    private static func mesh(_ name: String) -> TypeballMesh? {
        guard let device = TypeballRenderer.shared?.device,
              let url = TypewriterSkin.artwork("typeball-" + name, extension: "bin") else { return nil }
        let file = open(url.path, O_RDONLY)
        guard file >= 0 else { return nil }
        defer { close(file) }
        var info = stat()
        guard fstat(file, &info) == 0, info.st_size >= 4 else { return nil }
        let size = Int(info.st_size)
        // bytesNoCopy 要求起点和长度都按页对齐；末页多出的部分读出来是 0。
        let page = Int(getpagesize())
        let length = (size + page - 1) / page * page
        guard let map = mmap(nil, length, PROT_READ, MAP_PRIVATE, file, 0), map != MAP_FAILED else { return nil }
        let count = Int(map.load(as: UInt32.self).littleEndian)
        let start = 4 + count * 32
        guard count > 0, count <= Int(UInt16.max), start < size, (size - start).isMultiple(of: 6) else {
            munmap(map, length)
            return nil
        }
        var buffer = device.makeBuffer(bytesNoCopy: map, length: length, options: .storageModeShared,
                                       deallocator: { pointer, length in munmap(pointer, length) })
        if buffer == nil {
            buffer = device.makeBuffer(bytes: map, length: size, options: .storageModeShared)
            munmap(map, length)
        }
        return buffer.map { TypeballMesh(buffer: $0, indexOffset: start, indexCount: (size - start) / 2) }
    }

    private static func texture(_ name: String, color: Bool) -> MTLTexture? {
        guard let device = TypeballRenderer.shared?.device,
              let url = TypewriterSkin.artwork("typeball-" + name, extension: "png") else { return nil }
        // 每次新建 loader：后台预载和主线程各用各的。
        return try? MTKTextureLoader(device: device).newTexture(URL: url, options: [
            .SRGB: color, .origin: MTKTextureLoader.Origin.topLeft,
            .generateMipmaps: !color,
            .textureStorageMode: MTLStorageMode.private.rawValue
        ])
    }
}

/// 设备、队列和管线整个进程一份。
final class TypeballRenderer {
    static let shared = TypeballRenderer()

    static let colorFormat = MTLPixelFormat.bgra8Unorm_srgb
    static let depthFormat = MTLPixelFormat.depth32Float
    static let sampleCount = 4
    private static let cameraDistance: Float = 8.22

    /// 与 Typeball.metal 的 Uniforms 逐字段对应。
    private struct Uniforms {
        var modelView, projection: simd_float4x4
        var pose: SIMD4<Float>
        var selectedSlot, inkAmount, lensRadius: Float
    }

    let device: MTLDevice
    let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let depth: MTLDepthStencilState

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              // App、扩展、单元测试各自编译一份着色器库。
              let library = try? device.makeDefaultLibrary(bundle: Bundle(for: SelectricElement.self)) else { return nil }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "typeballVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "typeballFragment")
        descriptor.rasterSampleCount = Self.sampleCount
        descriptor.colorAttachments[0].pixelFormat = Self.colorFormat
        descriptor.depthAttachmentPixelFormat = Self.depthFormat
        let depthDescriptor = MTLDepthStencilDescriptor()
        depthDescriptor.depthCompareFunction = .less
        depthDescriptor.isDepthWriteEnabled = true
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor),
              let depth = device.makeDepthStencilState(descriptor: depthDescriptor) else { return nil }
        self.device = device
        self.queue = queue
        self.pipeline = pipeline
        self.depth = depth
    }

    /// 4x 多重采样和深度只在一帧内用：真机上 memoryless 不占内存（模拟器不支持）。
    /// MTKView 自建的多重采样缓冲是 private 的，所以自己建。
    func attachments(width: Int, height: Int) -> (color: MTLTexture, depth: MTLTexture)? {
        func make(_ format: MTLPixelFormat) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: width, height: height, mipmapped: false)
            descriptor.textureType = .type2DMultisample
            descriptor.sampleCount = Self.sampleCount
            descriptor.usage = .renderTarget
            #if targetEnvironment(simulator)
            descriptor.storageMode = .private
            #else
            descriptor.storageMode = .memoryless
            #endif
            return device.makeTexture(descriptor: descriptor)
        }
        guard let color = make(Self.colorFormat), let depth = make(Self.depthFormat) else { return nil }
        return (color, depth)
    }

    /// 清成透明，解析到 `target`。
    func pass(into target: MTLTexture, attachments: (color: MTLTexture, depth: MTLTexture)) -> MTLRenderPassDescriptor {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = attachments.color
        pass.colorAttachments[0].resolveTexture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.depthAttachment.texture = attachments.depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare
        return pass
    }

    /// 视图和测试都走这里。`lensRadius` 为 0 表示不放大。
    func encode(_ balls: [TypeballBall], body: (shell: TypeballMesh, maps: [MTLTexture]), lensRadius: Float,
                into pass: MTLRenderPassDescriptor, commandBuffer: MTLCommandBuffer) {
        guard let target = pass.colorAttachments[0].resolveTexture,
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depth)
        encoder.setFrontFacing(.counterClockwise)
        encoder.setCullMode(.back)
        encoder.setFragmentTextures(body.maps, range: 0..<body.maps.count)

        // Orthographic, looking down -z; leave room for raised type at the silhouette.
        let half = Float(SelectricLayout.Keybed.cameraSpan) / 2
        let near: Float = 0.5, far: Float = 20
        var projection = simd_float4x4(diagonal: [Float(target.height) / (half * Float(target.width)), 1 / half,
                                                  -1 / (far - near), 1])
        projection.columns.3.z = -near / (far - near)

        for ball in balls {
            // 字车：先平移再俯仰；球绕自己的极轴自转。
            var modelView = simd_float4x4(simd_quatf(angle: ball.pitch, axis: [1, 0, 0]))
                * simd_float4x4(simd_quatf(angle: ball.yaw, axis: [0, 1, 0]))
                * simd_float4x4(diagonal: [ball.scale, ball.scale, ball.scale, 1])
            modelView.columns.3 = [ball.offset.x, ball.offset.y, ball.offset.z - Self.cameraDistance, 1]
            var uniforms = Uniforms(
                modelView: modelView, projection: projection,
                pose: [ball.yaw, ball.pitch, -ball.offset.y, Self.cameraDistance - ball.offset.z],
                selectedSlot: Float(ball.slot), inkAmount: ball.ink, lensRadius: lensRadius)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
            encoder.setFragmentTexture(ball.occlusion, index: 4)
            for mesh in [body.shell, ball.mesh] {
                encoder.setVertexBuffer(mesh.buffer, offset: 4, index: 0)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: mesh.indexCount, indexType: .uint16,
                                              indexBuffer: mesh.buffer, indexBufferOffset: mesh.indexOffset)
            }
        }
        encoder.endEncoding()
    }
}
