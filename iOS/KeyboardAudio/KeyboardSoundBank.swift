import Foundation
import AVFoundation
import Dispatch

/// Reusable voices with an on-demand PCM cache. All AVAudioEngine
/// operations run on one audio queue; touch handlers only submit commands.
public final class KeyboardSoundBank: @unchecked Sendable {

    // MARK: - Public API

    /// 轻量构造：不扫描样本目录，零磁盘与路径分配。会话/引擎/解码推迟到 `prepare()` 或首次 `play`。
    public init() {}

    public func prepare() {
        let generation = currentGeneration
        queue.async { [weak self] in
            guard let self, self.currentGeneration == generation, self.ensurePrepared() else { return }
            self.startEngine()
            if self.prefetchGeneration != generation {
                self.prefetchGeneration = generation
                self.prefetch(index: 0, generation: generation)
            }
        }
    }

    public func play(keyID: String, gain: Float = 1) {
        let generation = currentGeneration
        queue.async { [weak self] in
            guard let self, generation == self.currentGeneration,
                  let name = Self.sampleName(for: keyID), let buffer = self.bufferFor(fileName: name),
                  self.ensurePrepared() else { return }
            self.startEngine()
            guard self.engine?.isRunning == true, generation == self.currentGeneration else { return }
            self.schedule(buffer, gain: gain)
        }
    }

    private func schedule(_ buffer: AVAudioPCMBuffer, gain: Float) {
        // 选声部：优先正在播放同一样本的声部（同键切断重触发），
        // 其次空闲声部，否则接管最早使用的声部（固定 8 声部的上界语义）。
        let voice: VoiceBox
        if let v = voices.first(where: { $0.node.isPlaying && $0.lastBuffer === buffer }) {
            voice = v
        } else if let v = voices.first(where: { !$0.node.isPlaying }) {
            voice = v
        } else if let v = voices.min(by: { $0.lastScheduled < $1.lastScheduled }) {
            voice = v
        } else {
            return
        }
        // Leave headroom for overlapping transients during fast typing.
        voice.node.volume = 0.82 * min(1, max(0, gain))
        voice.node.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !voice.node.isPlaying { voice.node.play() }
        voice.lastBuffer = buffer
        voice.lastScheduled = CFAbsoluteTimeGetCurrent()
    }

    /// 释放 PCM 缓存（内存告急时调用）；下次播放按需重建。
    public func releaseCache() {
        queue.async { [weak self] in self?.releasePCMCache() }
    }

    /// 停止全部击键音（键盘收起/失焦/内存告急）。幂等；之后 `play` 可重启。
    public func stop() {
        invalidatePendingAudio()
        queue.async { [self] in
            wantsRunning = false
            for v in voices { v.node.stop() }
            if let e = engine, e.isRunning { e.stop() }
        }
    }

    /// 预留并发声部给选字、击打、进位和上一键的余音。
    public let voiceCount = 6

    deinit {
        warnSource?.cancel()
        criticalSource?.cancel()
        if let o = interruptionObserver { NotificationCenter.default.removeObserver(o) }
        if let o = routeObserver { NotificationCenter.default.removeObserver(o) }
    }

    // MARK: - Key → sample mapping（顺序即预解码顺序）

    /// 没有自己样本的单字符（、“”「」等）用逗号的声音；功能键 id 不止一个字符，不受影响。
    static func sampleName(for keyID: String) -> String? {
        soundFileNames[keyID.lowercased()] ?? (keyID.count == 1 ? soundFileNames[","] : nil)
    }

    private static let soundFileNames = Dictionary(
        KeyboardSoundBank.keySamples.map { ($0.0.lowercased(), $0.1) }, uniquingKeysWith: { $1 })

    /// (keyID, Samples/<name>.wav 资源名)。来源与母带切片见 SOUND-MANIFEST.md。
    private static let keySamples: [(String, String)] = sameName(
        SelectricSound.allCases.map(\.sample) + "abcdefghijklmnopqrstuvwxyz".map(String.init)
            + ["space", "shift", "delete", "return"] + "0123456789".map(String.init))
        + [
            ("-", "hyphen"), ("/", "slash"), (":", "colon"), (";", "semicolon"),
            ("(", "paren-left"), (")", "paren-right"), ("$", "dollar"), ("@", "at"),
            ("\"", "quote"), (".", "period"), (",", "comma"), ("&", "ampersand"),
            ("?", "question"), ("!", "exclamation"), ("'", "apostrophe"), ("’", "curly-apostrophe"),
            ("[", "bracket-left"), ("]", "bracket-right"), ("{", "brace-left"), ("}", "brace-right"),
            ("#", "hash"), ("%", "percent"), ("^", "caret"), ("*", "asterisk"),
            ("+", "plus"), ("=", "equal"), ("_", "underscore"), ("\\", "backslash"),
            ("|", "bar"), ("~", "tilde"), ("<", "less"), (">", "greater"),
            ("€", "euro"), ("£", "sterling"), ("¥", "yen"), ("·", "middot"), ("•", "bullet")
        ]
        + sameName(["numbers", "letters", "symbols", "nextKeyboard", "settings", "bell"])

    private static func sameName(_ ids: [String]) -> [(String, String)] { ids.map { ($0, $0) } }

    // MARK: - Internals

    /// 一个回放声部：固定 8 个，记录最近调度的样本与时间用于同键切断/ LRU。
    private final class VoiceBox {
        let node = AVAudioPlayerNode()
        var lastBuffer: AVAudioPCMBuffer?
        var lastScheduled: CFAbsoluteTime = 0
    }

    /// PCM 缓冲的标准格式（与全部样本一致：48 kHz 单声道 Float32，
    /// 已离线核验；声部以此格式接入主混音器，由混音器完成到硬件格式的转换）。
    private static let pcmFormat: AVAudioFormat =
        AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!

    private let stateLock = NSLock()
    private let queue = DispatchQueue(label: "typeball.kbsound", qos: .userInitiated)
    /// 首次实际使用音频时才扫描一次 Samples 目录，未开启声音或无完全访问时零分配。
    private static let sampleURLs: [String: URL] = {
        var urls: [String: URL] = [:]
        for url in Bundle.keyboardResources.urls(forResourcesWithExtension: "wav", subdirectory: "Samples") ?? [] {
            urls[url.deletingPathExtension().lastPathComponent] = url
        }
        return urls
    }()
    /// 冷启动只预热最常用的 3 个样本，其余按需解码。
    private static let prefetchSamples = ["mech-impact", "mech-spring", "space"]
    private static let maxCachedBuffers = 12

    private var engine: AVAudioEngine?
    private var voices: [VoiceBox] = []
    private var buffers: [String: AVAudioPCMBuffer] = [:]
    private var bufferOrder: [String] = []
    private var wantsRunning = false
    private var generation = 0
    private var prefetchGeneration: Int?
    private var currentGeneration: Int { stateLock.withLock { generation } }
    private func invalidatePendingAudio() { stateLock.withLock { generation &+= 1 } }
    private var sessionConfigured = false
    private var observersRegistered = false
    private var warnSource: DispatchSourceMemoryPressure?
    private var criticalSource: DispatchSourceMemoryPressure?
    private var interruptionObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?

    /// 会话/引擎/观察者一次性就绪（音频队列调用）。返回是否可用。
    @discardableResult
    private func ensurePrepared() -> Bool {
        guard !Self.sampleURLs.isEmpty else { return false }
        configureSession()
        registerObservers()
        startMemoryPressureSources()
        if engine == nil { buildEngine() }
        return engine != nil
    }

    private func startEngine() {
        guard let engine else { return }
        guard !engine.isRunning else { return }
        do { try engine.start() } catch { return }
        // The first play() on a cold node can cost a render quantum.
        // Start empty nodes with the engine so a first strike only schedules PCM.
        for voice in voices where !voice.node.isPlaying { voice.node.play() }
        wantsRunning = true
    }

    /// 构建 1 引擎 + 固定 8 声部，声部以 PCM 格式接入主混音器。
    private func buildEngine() {
        let eng = AVAudioEngine()
        var boxes: [VoiceBox] = []
        for _ in 0..<voiceCount {
            let v = VoiceBox()
            eng.attach(v.node)
            eng.connect(v.node, to: eng.mainMixerNode, format: Self.pcmFormat)
            boxes.append(v)
        }
        engine = eng
        voices = boxes
    }

    /// .ambient + .mixWithOthers：跟随静音开关、不打断宿主音频；
    /// 尽力调小 IO 缓冲以降低击键播出延迟（失败不影响功能）。
    private func configureSession() {
        guard !sessionConfigured else { return }
        sessionConfigured = true
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.ambient, options: [.mixWithOthers])
        } catch {
            return // 无声环境（如未授权扩展）下属预期，保持静默
        }
        try? session.setPreferredIOBufferDuration(0.006)
    }

    // MARK: PCM 解码（有界缓存）

    /// 取或解码一个样本的 PCM 缓冲（首键同步、后台预热复用同一路径），最多保留 24 个 LRU 缓冲。
    private func bufferFor(fileName: String) -> AVAudioPCMBuffer? {
        if let cached = buffers[fileName] {
            if let idx = bufferOrder.firstIndex(of: fileName) {
                bufferOrder.remove(at: idx)
                bufferOrder.append(fileName)
            }
            return cached
        }
        guard let url = Self.sampleURLs[fileName] else { return nil }
        guard let buffer = Self.decode(url: url) else { return nil }
        buffers[fileName] = buffer
        bufferOrder.append(fileName)
        while bufferOrder.count > Self.maxCachedBuffers {
            let evicted = bufferOrder.removeFirst()
            buffers.removeValue(forKey: evicted)
        }
        return buffer
    }

    /// WAV → 标准格式 PCM 缓冲。全部样本已核验为 48 kHz/mono/16-bit，
    /// 其余格式经 `AVAudioConverter` 转换（防御路径）。
    private static func decode(url: URL) -> AVAudioPCMBuffer? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let total = AVAudioFrameCount(file.length)
        guard total > 0,
              let src = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: total) else {
            return nil
        }
        do { try file.read(into: src) } catch { return nil }
        guard src.frameLength > 0 else { return nil }
        if file.processingFormat == pcmFormat { return src }
        guard let out = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: total + 4096),
              let converter = AVAudioConverter(from: file.processingFormat, to: pcmFormat) else {
            return nil
        }
        var fed = false
        var conversionError: NSError?
        let status = converter.convert(to: out, error: &conversionError) { _, outStatus in
            if fed {
                outStatus.pointee = .endOfStream
                return nil
            }
            fed = true
            outStatus.pointee = .haveData
            return src
        }
        return status == .error ? nil : out
    }

    private func prefetch(index: Int, generation: Int) {
        guard index < Self.prefetchSamples.count, currentGeneration == generation else { return }
        queue.async { [weak self] in
            guard let self, self.currentGeneration == generation else { return }
            _ = self.bufferFor(fileName: Self.prefetchSamples[index])
            self.prefetch(index: index + 1, generation: generation)
        }
    }

    // MARK: 中断 / 路由 / 内存

    private func registerObservers() {
        guard !observersRegistered else { return }
        observersRegistered = true
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: nil
        ) { [weak self] note in
            guard let self,
                  let info = note.userInfo,
                  let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            self.queue.async {
                if type == .began { self.voices.forEach { $0.node.stop() } }
                else if self.wantsRunning { self.startEngine() }
            }
        }
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.queue.async {
                if self.wantsRunning { self.startEngine() }
            }
        }
    }

    private func startMemoryPressureSources() {
        guard warnSource == nil, criticalSource == nil else { return }
        let warn = DispatchSource.makeMemoryPressureSource(eventMask: .warning, queue: queue)
        warn.setEventHandler { [weak self] in self?.releasePCMCache() }
        warn.resume()
        warnSource = warn
        let critical = DispatchSource.makeMemoryPressureSource(eventMask: .critical, queue: queue)
        critical.setEventHandler { [weak self] in self?.teardown() }
        critical.resume()
        criticalSource = critical
    }

    /// warning：停止播放并释放全部 PCM 缓存（约 2 MiB，最大头），下次按键按需重建。
    private func releasePCMCache() {
        invalidatePendingAudio()
        wantsRunning = false
        for v in voices { v.node.stop() }
        if let e = engine, e.isRunning { e.stop() }
        buffers.removeAll()
        bufferOrder.removeAll()
    }

    /// critical：连引擎与声部一并释放；之后首次 play 全量重建。
    private func teardown() {
        invalidatePendingAudio()
        wantsRunning = false
        for v in voices { v.node.stop() }
        if let e = engine { e.stop() }
        engine = nil
        voices = []
        buffers.removeAll()
        bufferOrder.removeAll()
    }
}
