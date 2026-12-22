import Foundation
import AVFoundation
import Dispatch

/// Reusable voices with an on-demand PCM cache. All AVAudioEngine
/// operations run on one audio queue; touch handlers only submit commands.
public final class KeyboardSoundBank: @unchecked Sendable {

    // MARK: - Public API

    /// 轻量构造：仅定位样本资源。会话/引擎/解码推迟到 `prepare()` 或首次 `play`。
    public init(sampleDirectory: String = "Samples") {
        resolveSampleURLs(in: sampleDirectory)
    }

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
                  let name = self.soundFileNames[keyID.lowercased()], let buffer = self.bufferFor(fileName: name),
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
        voice.node.volume = 0.82 * volume * min(1, max(0, gain))
        voice.node.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !voice.node.isPlaying { voice.node.play() }
        voice.lastBuffer = buffer
        voice.lastScheduled = CFAbsoluteTimeGetCurrent()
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

    /// Samples 目录是否成功定位（false = 当前 target 未打包 Samples）。
    public var isAvailable: Bool { !sampleURLs.isEmpty }

    /// 总音量 0…1，默认 1。逐键切片已在制作期统一峰值到 −3 dBFS。
    private var level: Float = 1
    public var volume: Float {
        get { stateLock.withLock { level } }
        set { stateLock.withLock { level = newValue } }
    }

    /// 预留并发声部给选字、击打、进位和上一键的余音。
    public let voiceCount = 8

    deinit {
        warnSource?.cancel()
        criticalSource?.cancel()
        #if !os(macOS)
        if let o = interruptionObserver { NotificationCenter.default.removeObserver(o) }
        if let o = routeObserver { NotificationCenter.default.removeObserver(o) }
        #endif
    }

    // MARK: - Key → sample mapping（顺序即预解码顺序）

    private let soundFileNames: [String: String] = {
        var map: [String: String] = [:]
        for (id, name) in KeyboardSoundBank.keySamples { map[id.lowercased()] = name }
        return map
    }()

    /// (keyID, Samples/<name>.wav 资源名)。来源与母带切片见 SOUND-MANIFEST.md。
    private static let keySamples: [(String, String)] = SelectricSound.allCases.map { ($0.sample, $0.sample) } + [
        ("a", "a"),
        ("b", "b"),
        ("c", "c"),
        ("d", "d"),
        ("e", "e"),
        ("f", "f"),
        ("g", "g"),
        ("h", "h"),
        ("i", "i"),
        ("j", "j"),
        ("k", "k"),
        ("l", "l"),
        ("m", "m"),
        ("n", "n"),
        ("o", "o"),
        ("p", "p"),
        ("q", "q"),
        ("r", "r"),
        ("s", "s"),
        ("t", "t"),
        ("u", "u"),
        ("v", "v"),
        ("w", "w"),
        ("x", "x"),
        ("y", "y"),
        ("z", "z"),
        ("space", "space"),
        ("shift", "shift"),
        ("delete", "delete"),
        ("return", "return"),
        ("0", "0"),
        ("1", "1"),
        ("2", "2"),
        ("3", "3"),
        ("4", "4"),
        ("5", "5"),
        ("6", "6"),
        ("7", "7"),
        ("8", "8"),
        ("9", "9"),
        ("-", "hyphen"),
        ("/", "slash"),
        (":", "colon"),
        (";", "semicolon"),
        ("(", "paren-left"),
        (")", "paren-right"),
        ("$", "dollar"),
        ("@", "at"),
        ("\"", "quote"),
        (".", "period"),
        (",", "comma"),
        ("&", "ampersand"),
        ("?", "question"),
        ("!", "exclamation"),
        ("'", "apostrophe"),
        ("’", "curly-apostrophe"),
        ("[", "bracket-left"),
        ("]", "bracket-right"),
        ("{", "brace-left"),
        ("}", "brace-right"),
        ("#", "hash"),
        ("%", "percent"),
        ("^", "caret"),
        ("*", "asterisk"),
        ("+", "plus"),
        ("=", "equal"),
        ("_", "underscore"),
        ("\\", "backslash"),
        ("|", "bar"),
        ("~", "tilde"),
        ("<", "less"),
        (">", "greater"),
        ("€", "euro"),
        ("£", "sterling"),
        ("¥", "yen"),
        ("·", "middot"),
        ("•", "bullet"),
        ("numbers", "numbers"),
        ("letters", "letters"),
        ("symbols", "symbols"),
        ("nextKeyboard", "nextKeyboard"),
        ("settings", "settings"),
        ("bell", "bell")
    ]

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
    private let queue = DispatchQueue(label: "clothtype.kbsound", qos: .userInitiated)
    private var sampleURLs: [String: URL] = [:]
    private var engine: AVAudioEngine?
    private var voices: [VoiceBox] = []
    private var buffers: [String: AVAudioPCMBuffer] = [:]
    private var wantsRunning = false
    private var generation = 0
    private var prefetchGeneration: Int?
    private var currentGeneration: Int { stateLock.withLock { generation } }
    private func invalidatePendingAudio() { stateLock.withLock { generation &+= 1 } }
    private var sessionConfigured = false
    private var observersRegistered = false
    private var warnSource: DispatchSourceMemoryPressure?
    private var criticalSource: DispatchSourceMemoryPressure?
    #if !os(macOS)
    private var interruptionObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?
    #endif

    /// 两个 target 分别打包皮肤音库，一次枚举目录得到所有样本。
    private func resolveSampleURLs(in directory: String) {
        let bundle = Bundle(for: KeyboardSoundBank.self)
        for url in bundle.urls(forResourcesWithExtension: "wav", subdirectory: directory) ?? [] {
            sampleURLs[url.deletingPathExtension().lastPathComponent] = url
        }
    }

    /// 会话/引擎/观察者一次性就绪（音频队列调用）。返回是否可用。
    @discardableResult
    private func ensurePrepared() -> Bool {
        guard !sampleURLs.isEmpty else { return false }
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
        #if !os(macOS)
        guard !sessionConfigured else { return }
        sessionConfigured = true
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.ambient, options: [.mixWithOthers])
        } catch {
            return // 无声环境（如未授权扩展）下属预期，保持静默
        }
        try? session.setPreferredIOBufferDuration(0.006)
        #endif
    }

    // MARK: PCM 解码（有界缓存）

    /// 取或解码一个样本的 PCM 缓冲（首键同步、后台预热复用同一路径）。
    private func bufferFor(fileName: String) -> AVAudioPCMBuffer? {
        if let cached = buffers[fileName] { return cached }
        guard let url = sampleURLs[fileName] else { return nil }
        guard let buffer = Self.decode(url: url) else { return nil }
        buffers[fileName] = buffer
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
        guard index < Self.keySamples.count, currentGeneration == generation else { return }
        queue.async { [weak self] in
            guard let self, self.currentGeneration == generation else { return }
            _ = self.bufferFor(fileName: Self.keySamples[index].1)
            self.prefetch(index: index + 1, generation: generation)
        }
    }

    // MARK: 中断 / 路由 / 内存

    private func registerObservers() {
        guard !observersRegistered else { return }
        observersRegistered = true
        #if !os(macOS)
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
        #endif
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
    }
}
