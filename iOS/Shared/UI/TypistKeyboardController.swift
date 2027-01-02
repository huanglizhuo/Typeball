import UIKit

private actor PredictionWorker {
    func lookup(_ context: String, after: String?, correcting: Bool, nearbyKeys: [Int: String],
                keeping kept: [String], using engine: CandidateEngine)
        -> (items: [CandidateItem], strong: Int?) {
        guard !Task.isCancelled else { return ([], nil) }
        let correction = correcting ? engine.correction(before: context, after: after, nearbyKeys: nearbyKeys, keeping: kept) : nil
        return CandidateEngine.showing(correction, in: engine.candidates(contextBefore: context, nearbyKeys: nearbyKeys))
    }
}

/// 把 MechanicalKeyboardView、输入状态机、候选引擎、设置与音效接成完整键盘。
/// 键盘扩展（textDocumentProxy）与主 App 试打页（UITextView）共用同一套逻辑。
public final class TypistKeyboardController: NSObject {

    public enum Host {
        /// 键盘扩展进程。
        case keyboardExtension
        /// 主 App 试打页（无沙盒限制，可自由发声）。
        case inAppDemo
    }

    public let host: Host
    public let engine = KeyboardInputEngine()
    private var _candidates: CandidateEngine?
    /// 与 PredictionWorker 共享同一份按需打开的 CandidateEngine（单一 english.sqlite 连接）。
    public var candidates: CandidateEngine {
        if let _candidates { return _candidates }
        let made = CandidateEngine()
        _candidates = made
        return made
    }
    private let predictions = PredictionWorker()
    private var predictionTask: Task<Void, Never>?
    var willPerformKey: ((String) -> Void)?
    var didPerformKey: (() -> Void)?
    private var lastNumeric: Bool?
    private var candidatePage: KeyboardPage?
    public private(set) var settings: KeyboardSettings

    /// 音效引擎（KeyboardAudio 交付，按约定接口使用）。
    private let soundBank: KeyboardSoundBank
    private lazy var hapticGenerator = UIImpactFeedbackGenerator(style: .light)
    /// 测试注入的震动闭包；nil 时使用 `hapticGenerator`。
    var hapticFeedback: (() -> Void)?
    private var audioActive = false
    private var spaceShortcut = SpaceShortcut()
    private var lastKeyboardType: UIKeyboardType?
    private weak var container: TypistKeyboardContainerView?
    /// 强持有：TextBuffer/TextViewProxy/DocumentProxy 都是轻量适配器，
    /// 生命周期随控制器（DocumentProxy 内部弱引用扩展控制器，无环）。
    private var proxy: TypistTextProxy?

    /// 扩展传入 { hasFullAccess }；nil 或 App 场景视为不限制。
    public var fullAccessProvider: (() -> Bool)?

    /// 定时器工厂（供光标校准与合并发送使用），测试可注入可控时钟。
    var completionTicker: (TimeInterval, @escaping () -> Void) -> (() -> Void) = { interval, action in
        let timer = Timer(timeInterval: interval, repeats: true) { _ in action() }
        timer.fireDate = Date(timeIntervalSinceNow: timer.timeInterval)
        RunLoop.main.add(timer, forMode: .common)
        return { timer.invalidate() }
    }
    private var addsSpaceAtEnd = false
    private var automaticBoundary: (context: String, document: UUID?)?
    private var isEditingCandidate = false

    private struct CandidateUndo {
        var original: String
        var inserted: String
        var before: String
        var after: String?
        var document: UUID?
        var isCorrection = false
        var isPaste = false
        /// R43：非空时撤销的是拼音上屏，original 是拼音，回到组合里而不是正文。
        /// R69：raw 是交给引擎的原文，original 是候选栏所示的字母。
        var pinyin: (neighbors: [Character?], mark: Int, learned: Bool, raw: String)?
    }
    /// R41：数字后先上半角的标点和当时的光标前文。
    private struct DigitMark {
        let mark: String
        let context: String
        let document: UUID?
    }
    private var digitMark: DigitMark?
    private var undo: CandidateUndo?
    /// R30.6 紧接着按 ⌫ 可以撤回的纠错；撤销按钮过期了也还在。
    private var pendingCorrection: CandidateUndo?
    /// 撤回过纠错的位置：同一处的同一个词不再纠。
    private var rejectedCorrection: (context: String, document: UUID?)?
    /// 打拼音时栏里的候选：中文带 librime 下标，英文为 nil（R31）；邻键纠错另带 correction（R21）。
    private typealias PinyinChoice = (word: String, index: Int?, correction: PinyinEngine.Correction?)
    private var pinyinShown: [PinyinChoice] = []
    /// R21：组合里每个字母落点偏向的邻键；删掉的尾部留着不管，用时按拼音长度截取。
    private var pinyinNeighbors: [Character?] = []
    private var undoExpiry: Timer?
    private var switchHintExpiry: Timer?
    private var recentDeleteTaps: [TimeInterval] = []
    private var lettersTyped = 0
    private var contact: (key: String, neighbor: String?)?
    private var wordContacts: [Int: String] = [:]
    private var contactContext: String?
    private var contactDocument: UUID?
    private(set) var candidateItems: [CandidateItem] = []
    private let loadEngine: PinyinLoader.Load?
    private var pinyin: PinyinEngine?
    private var isLoadingPinyin = false
    /// 扩展冷启动时把 librime 加载延后到 keyboardWillAppear 之后，避免抢占首帧 CPU 与内存峰值。
    private var pinyinDeferred = false
    private var pinyinLoadWork: DispatchWorkItem?
    private var soundPrepareWork: DispatchWorkItem?
    /// 只对当前输入框生效的语言；nil 时用设置里的选择。
    private var fieldLanguage: InputLanguage?
    /// 网址、邮箱、数字等默认英文的输入框：切成中文也不联想（R44.3）。
    private var isEnglishField = false
    private var compositionStart: (context: String?, document: UUID?)?
    private struct SavedComposition {
        let raw: String
        /// 加载中扣住的键（R42）；非空时 raw 不用。
        var held: [Held] = []
        let before: String?
        let after: String?
        let document: UUID?
        let at: TimeInterval
        let clearedAt: TimeInterval?
        var contextWaitSince: TimeInterval?
    }
    /// 进程内共享的内存快照：扩展收起再弹出时会重建控制器实例，但进程未结束。
    private static var savedComposition: SavedComposition?
    /// 测试可注入的单调时钟（秒）。
    var nowProvider: () -> TimeInterval = { KeyboardInputEngine.currentTime() }
    private var lastCommit = ""
    /// 语言变化（键盘扩展据此更新 primaryLanguage）。
    var onLanguageChanged: ((InputLanguage) -> Void)?
    /// R69.11 九宫格设置决定横屏高度。
    var onNineKeyChanged: (() -> Void)?
    /// 候选生成时的上下文快照；点选时再次比对，防止误删选区/前文。
    private var candidateContextSnapshot: String?

    /// 设置与引擎只在测试时换掉：librime 每个进程只能初始化一个用户目录。
    init(host: Host = .inAppDemo, settings: KeyboardSettings = KeyboardSettings(),
         deferPinyinLoad: Bool = false,
         pinyin: PinyinLoader.Load? = nil) {
        self.host = host
        self.settings = settings
        loadEngine = pinyin
        self.soundBank = KeyboardSoundBank()
        super.init()
        // 扩展收到宿主的通知，App 内试打页收到自己的。
        for name in [Notification.Name.NSExtensionHostWillResignActive, .NSExtensionHostDidEnterBackground,
                     UIApplication.didEnterBackgroundNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(closePinyin), name: name, object: nil)
        }
        if deferPinyinLoad {
            pinyinDeferred = true
        } else {
            loadPinyin()
        }
    }

    /// 挂起时不能持有用户词典的锁；下次按键时引擎自己重开。
    @objc private func closePinyin() { pinyin?.close() }

    /// R24 切到系统的下一个输入法。只有键盘扩展提供，须在 attach 之前设置。
    var switchKeyboard: (() -> Void)?

    /// 连接容器视图与文本代理（可多次调用，例如扩展重新聚焦）。
    public func attach(container: TypistKeyboardContainerView, proxy: TypistTextProxy) {
        isDismissed = false
        stopCompletion()
        // R67.3 重新接入宿主：上一轮未发的步是给旧宿主的，作废；记录也不接着用。
        discardCursorSend()
        dropCursorTrail()
        lastNumeric = nil
        self.container = container
        self.proxy = proxy

        container.keyboardView.onLanguageLongPress = switchKeyboard.map { action in
            { [weak self] in
                self?.vibrateKey()
                // R39 长按过就不再提示。
                self?.settings.switchHintCount = 3
                self?.hideSwitchHint()
                action()
            }
        }
        container.actions.onAutoSpace = { [weak self] in self?.settings.automaticWordSpace = $0 }
        container.actions.onAutoCorrect = { [weak self] in
            self?.settings.autoCorrect = $0
            self?.candidateContextSnapshot = nil
            self?.refreshCandidates()
        }
        container.actions.onMode = { [weak self] in self?.settings.animatesCompletions = $0 }
        container.keyboardView.onManualTouch = { [weak self] in self?.finishPendingCompletion() }
        container.keyboardView.allowsKeyPreview = { [weak self] in
            guard let self else { return false }
            return settings.keyPreviewEnabled && self.proxy?.isSecureTextEntry != true
        }
        container.keyboardView.isSecureField = proxy.isSecureTextEntry == true
        clearUndo()
        container.keyboardView.onLetterContact = { [weak self] in self?.contact = ($0, $1) }
        container.keyboardView.usesContinuousCursorDrag = proxy.supportsFloatingCursor
        var cursorOffset = 0
        var movedCursor = false
        container.keyboardView.onCursorMode = { [weak self] active in
            guard let self else { return }
            self.isCursorDragging = active
            cursorOffset = 0
            movedCursor = false
            if self.proxy?.supportsFloatingCursor == true {
                if active {
                    self.clearUndo()
                    self.forgetTypingContext()
                    self.digitMark = nil
                    self.proxy?.beginFloatingCursor()
                } else {
                    self.proxy?.endFloatingCursor()
                    self.refreshCandidates()
                }
            } else {
                if active { self.startCursorTrail() }
                else {
                    self.releaseCursorTrail()
                    self.refreshCandidates()
                }
            }
            self.container?.candidateBar.showCursorMode(active)
        }
        container.keyboardView.onCursorDrag = { [weak self] delta in
            guard let self, self.proxy?.supportsFloatingCursor == true else { return }
            if !movedCursor {
                if !self.settings.ballHintSeen { self.settings.ballHintSeen = true }
                movedCursor = true
            }
            self.proxy?.updateFloatingCursor(by: delta)
        }
        container.keyboardView.onCursorStep = { [weak self] steps in
            guard let self else { return }
            if self.proxy?.supportsFloatingCursor == true && self.isCursorDragging {
                if !movedCursor {
                    if !self.settings.ballHintSeen { self.settings.ballHintSeen = true }
                    movedCursor = true
                }
                self.proxy?.updateFloatingCursor(by: CGVector(dx: CGFloat(steps) * 14, dy: 0))
                self.showCursor(self.proxy?.contextBefore, onlyIfChanged: true)
                return
            }
            self.isSteppingCursor = true
            defer { self.isSteppingCursor = false }
            let moved = self.dragCursor(by: steps)
            guard moved != 0 else { return }
            if !movedCursor {
                if !self.settings.ballHintSeen { self.settings.ballHintSeen = true }
                movedCursor = true
            }
            cursorOffset += moved
            if self.host == .keyboardExtension {
                self.container?.keyboardView.followCaret(CGFloat(self.column) / 18, animated: true)
            }
            if let before = self.cursorTrail?.before { self.showCursor(before) }
            // R67.4 校准在每次真正发送时安排（shiftCursor），不在每一步。
            self.container?.candidateBar.showCursorOffset(cursorOffset)
        }
        container.keyboardView.endErase()
        container.keyboardView.onEraseMode = { [weak self] active in
            if active { self?.startErasing() } else { self?.finishErasing() }
        }
        container.keyboardView.onEraseStep = { [weak self] in self?.erase(by: $0) }
        container.keyboardView.onEraseHold = { [weak self] in self?.eraseHold($0, heldFor: $1) }
        container.candidateBar.onTouch = { [weak container] in container?.keyboardView.endErase() }
        container.keyboardView.onKey = { [weak self] keyID in self?.handleKey(keyID) }
        container.keyboardView.onShiftHold = { [weak self] in self?.holdShift($0, slidToLetter: $1) }
        container.keyboardView.onKeyContact = { [weak self] keyID in self?.handleKeyContact(keyID) }
        container.keyboardView.onProgrammaticStrike = { [weak self] keyID in self?.playKeySound(keyID) }
        container.keyboardView.onMechanism = { [weak self] sound in
            self?.playStrikeSound(sound.sample, gain: sound.gain)
        }
        // R69.5 落指试算：'1' 组词时是隔音符，否则是顿号；词库没载入时没有结果，视图转组内第二个字母。
        container.keyboardView.onPredict = { [weak self] digit in
            guard let self, self.nineKeyActive else { return nil }
            if digit == "1" { return self.isComposing ? "'" : "、" }
            return self.pinyin?.predict(digit)
        }
        container.keyboardView.onDeleteRepeat = { [weak self] heldFor in self?.handleDeleteRepeat(heldFor: heldFor) }
        container.onCandidateSelected = { [weak self] index in
            self?.container?.keyboardView.endErase()
            self?.selectCandidate(at: index)
        }
        container.onPinyinCandidate = { [weak self] index in
            self?.container?.keyboardView.endErase()
            guard let self, self.pinyinShown.indices.contains(index) else { self?.refreshCandidates(); return }
            let choice = self.pinyinShown[index]
            // R69：letters 是候选栏所示的字母，raw 是交给引擎的原文；全键盘两者相同。
            let raw = self.pinyin?.rawInput ?? "", letters = self.pinyin?.letters ?? "", comment = self.pinyin?.state.comment ?? ""
            let text: String? = if let correction = choice.correction {
                self.pinyin?.select(correction)
            } else if let index = choice.index {
                self.pinyin?.select(index)
            } else {
                choice.word
            }
            guard let text else { self.refreshCandidates(); return }
            self.commitConverted(text, letters: letters, learned: choice.index != nil || choice.correction != nil, raw: raw)
            // R69.5 点首选：不敲，球静默转到末字拼音的首字母；别的候选没有读法，球不动。
            if choice.index == 0, let initial = self.lastSyllableInitial(comment) { self.showCursor(String(initial)) }
        }
        container.actions.onLanguage = { [weak self] in
            // 设置面板改的是长期选择，不只是当前输入框。
            self?.fieldLanguage = nil
            self?.setLanguage($0)
        }
        container.onLoadMore = { [weak self] in self?.loadMoreCandidates() }
        container.onRetryPinyin = { [weak self] in self?.retryPinyin() }
        container.actions.onLearnsWords = { [weak self] in
            self?.settings.learnsWords = $0
            self?.reloadSettings()
        }
        container.actions.onFuzzy = { [weak self] in
            self?.settings.fuzzyPinyin = $0
            self?.reloadSettings()
        }
        container.actions.onNineKey = { [weak self] in
            guard let self else { return }
            // R69：数字和字母对不上，没上屏的拼音先按所示字母上屏，再换键盘。“恢复”存的是旧键盘的原文，一并作废。
            self.container?.keyboardView.endErase()
            self.clearUndo()
            self.commitAsTyped()
            self.settings.nineKey = $0
            self.reloadSettings()
            self.onNineKeyChanged?()
        }
        container.actions.onPinyinScheme = { [weak self] in
            guard let self else { return }
            // 切换全拼/双拼编码不同，未上屏输入先按原文上屏并清除撤销。
            self.container?.keyboardView.endErase()
            self.clearUndo()
            self.commitAsTyped()
            self.settings.pinyinScheme = $0
            self.reloadSettings()
        }
        container.actions.onEmojiSuggestions = { [weak self] in
            guard let self else { return }
            self.settings.emojiSuggestions = $0
            self.configurePinyin()
            self.refreshCandidates()
        }
        container.onReading = { [weak self] index in
            guard let self else { return }
            self.dismissPasteOffer()
            self.container?.keyboardView.endErase()
            self.editPinyin { $0.lock(index) }
            self.refreshCandidates()
            // 锁定后所示字母以 ' 结尾：转到它前面那个字母。
            var letters = self.pinyin?.letters ?? ""
            while letters.hasSuffix("'") { letters.removeLast() }
            self.showCursor(letters.isEmpty ? self.proxy?.contextBefore : letters)
        }
        container.actions.onClearWords = { [weak self] done in
            guard let self else { return done(false) }
            clearLearnedWords(done)
        }
        container.onPasteProviders = { [weak self] in self?.paste($0) }
        container.actions.onClipboardHistory = { [weak self] in self?.setClipboardHistory($0) }
        // 试打页不是键盘自己的私有存储，那里没有剪贴板。
        container.actions.onOpenClipboard = host == .keyboardExtension ? { [weak self] in self?.showClipboard() } : nil
        container.onClipboardPaste = { [weak self] in
            self?.container?.setClipboard(visible: false)
            self?.insertPasted($0)
        }
        container.onClipboardPin = { [weak self] pinned, text in
            self?.updateClipboard { $0.setPinned(pinned, text, now: $1) }
        }
        container.onClipboardDelete = { [weak self] text in self?.updateClipboard { $0.delete(text, now: $1) } }
        container.onClipboardClearAll = { [weak self] in self?.updateClipboard { history, _ in history.clear(); return [] } }
        container.onEnableClipboardHistory = { [weak self] in
            guard let self else { return }
            self.setClipboardHistory(true)
            self.updateClipboard { $0.items(now: $1, offAt: self.settings.clipboardHistoryOffAt) }
        }
        container.onSettingsTap = { [weak self] in self?.toggleSettingsPanel() }
        container.actions.onTheme = { [weak self] theme in
            guard let self else { return }
            self.settings.theme = theme
            self.reloadSettings()
            NotificationCenter.default.post(name: .keyboardAppearanceChanged, object: nil)
        }
        container.actions.onSound = { [weak self] enabled in
            self?.setSoundEnabled(enabled)
        }
        container.actions.onHaptics = { [weak self] in self?.settings.hapticsEnabled = $0 }
        container.actions.onKeyPreview = { [weak self] in self?.settings.keyPreviewEnabled = $0 }
        container.actions.onLoupe = { [weak self] in
            self?.settings.loupeEnabled = $0
            self?.container?.keyboardView.showsLoupe = $0
        }
        container.actions.onHoldForSymbols = { [weak self] in
            self?.settings.holdForSymbols = $0
            self?.container?.keyboardView.holdForSymbols = $0
        }
        container.actions.onNumberHintsOnly = { [weak self] in
            self?.settings.numberHintsOnly = $0
            self?.container?.keyboardView.numberHintsOnly = $0
        }
        container.keyboardView.onSymbolHold = { [weak self] in self?.vibrateKey() }
        container.keyboardView.onWordDelete = { [weak self] in self?.selectWords($0) }
        container.keyboardView.onWordDeleteEnd = { [weak self] in self?.endWordDelete(commit: $0) }
        settings.reload()
        showPage()
        synchronizeField()
        synchronizeReturnFace()
        refreshCandidates()
        reloadSettings()
    }

    private func currentRows() -> [KeyRow] {
        let composing = isChinese && (pinyin?.isComposing == true || !heldLetters.isEmpty)
        return engine.rows(language: language, composing: composing, nineKey: nineKeyActive)
    }

    var inputLanguage: InputLanguage { language }
    func refreshLayoutRows() { showPage() }

    private func showPage() {
        container?.keyboardView.rows = currentRows()
        container?.keyboardView.setShiftState(engine.shift)
    }

    // MARK: - 键事件

    /// MechanicalKeyboardView 抬起提交（onKey）。
    public func handleKey(_ key: String) {
        // R69.4：'1' 不组词时就是左列那样的顿号键。
        let keyID = key == NineKey.id("1") && !isComposing ? "、" : key
        dropCursorTrail()
        container?.keyboardView.endErase()
        defer { showPage() }
        hideSwitchHint()
        if keyID == FunctionKeyID.language {
            setLanguage(language == .chinese ? .english : .chinese)
            offerSwitchHint()
            return
        }
        // R69.4 “重输”不碰正文：走在撤销和补字前面，没有拼音时什么也不做。
        if keyID == FunctionKeyID.clear {
            recentDeleteTaps.removeAll()
            clearComposing()
            return
        }
        if keyID != FunctionKeyID.delete { recentDeleteTaps.removeAll() }
        finishPendingCompletion()
        // R32.1 开始打字就收起粘贴按钮。
        if ![FunctionKeyID.shift, FunctionKeyID.numbers, FunctionKeyID.letters, FunctionKeyID.symbols,
             FunctionKeyID.settings].contains(keyID) { dismissPasteOffer() }
        if keyID == FunctionKeyID.delete, let change = pendingCorrection, matches(change) {
            willPerformKey?(keyID)
            restore(change)
            didPerformKey?()
            container?.keyboardView.backspace(context: proxy?.contextBefore)
            return
        }
        clearUndo()
        Self.savedComposition = nil
        // 宿主回调可能还没到：按键前按当前上下文定大小写。
        syncAutoShift()
        let before = proxy?.contextBefore
        let tapped = contact
        contact = nil
        if before != contactContext || proxy?.documentID != contactDocument {
            wordContacts.removeAll(keepingCapacity: true)
        }
        willPerformKey?(keyID)
        defer { didPerformKey?() }
        defer { if keyID == FunctionKeyID.space { returnToLetters() } }
        let event = nineKeyEvent(keyID) ?? engine.handleKey(keyID)
        if event.insertedText?.first.map({ $0.isASCII && $0.isLetter }) == true { lettersTyped += 1 }
        // R41：改全角要赶在扣住、组词和上屏之前。
        if event.deleteCount > 0 { digitMark = nil }
        settleDigitMark(before: event.insertedText)
        let neighbor = tapped?.key == keyID ? tapped?.neighbor?.first : nil
        if pinyinDeferred { loadPinyin() }
        if isLoadingPinyin, hold(event, keyID: keyID, neighbor: neighbor) { return }
        defer { rememberDigitMark(keyID: keyID) }
        if isChinese, handlePinyin(event, keyID: keyID, neighbor: neighbor) {
            if keyID == FunctionKeyID.delete { recentDeleteTaps.removeAll() }
            return
        }
        inputDirectly(event, keyID: keyID, before: before, tapped: tapped)
        if keyID == FunctionKeyID.delete, event.deleteCount > 0, before != "" {
            recordDeleteTapForWordHint()
        }
    }

    /// R69：九宫格的键。字母键的事件带组内第二个字母（词库没载入时球也转去它），进引擎的却是数字，
    /// 见 handlePinyin；'1' 走到这里都是组词中的分词（不组词时 handleKey 已当顿号）。别的键返回 nil。
    private func nineKeyEvent(_ keyID: String) -> InputEvent? {
        guard let digit = NineKey.digit(keyID) else { return nil }
        if digit > "1", let letter = NineKey.groups[digit]?.dropFirst().first {
            return InputEvent(insertedText: String(letter))
        }
        return InputEvent(insertedText: "'")
    }

    /// 不经拼音的直接输入。
    private func inputDirectly(_ event: InputEvent, keyID: String, before: String?, tapped: (key: String, neighbor: String?)?) {
        if let boundary = automaticBoundary, let proxy, event.insertedText != nil || event.deleteCount > 0 {
            automaticBoundary = nil
            if boundary.context == proxy.contextBefore, boundary.document == proxy.documentID {
                if keyID == FunctionKeyID.space {
                    // This manual press confirms the existing separator; it can now
                    // be the first of two actual spacebar presses for the shortcut.
                    _ = spaceShortcut.shouldInsertPeriod(before: String(boundary.context.dropLast()),
                        at: KeyboardInputEngine.currentTime(), type: proxy.keyboardType)
                    return
                }
                if let text = event.insertedText, [".", ",", "!", "?", ":", ";", "\n", ")", "]"].contains(text) {
                    deleteText(1)
                }
            }
        }
        // R30：只有空格键、只有光标前的这个词。补打扣住的键时不纠错、不出句号：打的是拼音，时间也不是按下的时间。
        let fix = !isReplaying && keyID == FunctionKeyID.space && event.insertedText == " " ? correction() : nil
        let typed = proxy?.contextBefore
        let period: Bool
        if !isReplaying, keyID == FunctionKeyID.space, !isChinese {
            // 连按两次空格出句号：第一下之后正文里是纠正过的词。
            let current = fix.flatMap { fix in typed.map { String($0.dropLast(fix.deleteCount)) + fix.insertText } } ?? typed
            period = spaceShortcut.shouldInsertPeriod(before: current, at: KeyboardInputEngine.currentTime(), type: proxy?.keyboardType ?? .default)
        } else {
            spaceShortcut.reset()
            period = false
        }
        if event.deleteCount > 0 || period {
            deleteText(1)
        }
        if let fix, let typed, let proxy {
            apply(fix, to: typed, proxy: proxy)
        } else if let text = event.insertedText {
            insertText(period ? ". " : text)
        }
        // R33：光标前确认是空的就什么也没删掉，字球不动。
        if !isReplaying, keyID == FunctionKeyID.delete && event.deleteCount > 0, before != "" {
            container?.keyboardView.backspace(context: proxy?.contextBefore)
        }
        if let tapped, tapped.key == keyID, let new = proxy?.contextBefore,
           let prefix = CandidateEngine.currentWord(in: new) {
            if let other = tapped.neighbor { wordContacts[prefix.count-1] = other }
            contactContext = new
            contactDocument = proxy?.documentID
            if !wordContacts.isEmpty { candidateContextSnapshot = nil }
        } else {
            contactContext = nil
            wordContacts.removeAll(keepingCapacity: true)
        }
        if event.pageChanged || event.shiftChanged {
            showPage()
        }
        if event.openSettings {
            toggleSettingsPanel()
        }
        refreshCandidates()
    }

    private var correctionAllowed: Bool {
        guard !isChinese, settings.autoCorrect, let proxy else { return false }
        let type = proxy.keyboardType
        return !proxy.isSecureTextEntry && proxy.autocorrectionType != .no &&
            type.addressShortcuts == nil && !type.prefersNumbers &&
            !(proxy.contextBefore == rejectedCorrection?.context && proxy.documentID == rejectedCorrection?.document)
    }

    private var nearbyKeys: [Int: String] {
        proxy?.contextBefore == contactContext && proxy?.documentID == contactDocument ? wordContacts : [:]
    }

    private func correction() -> CandidateItem? {
        guard correctionAllowed, let proxy else { return nil }
        return candidates.correction(before: proxy.contextBefore, after: proxy.contextAfter, nearbyKeys: nearbyKeys,
                                     keeping: settings.keptWords)
    }

    private func apply(_ fix: CandidateItem, to typed: String, proxy: TypistTextProxy) {
        let original = String(typed.suffix(fix.deleteCount))
        isEditingCandidate = true
        deleteText(fix.deleteCount)
        undo = CandidateUndo(original: original, inserted: "", before: proxy.contextBefore ?? "",
            after: proxy.contextAfter, document: proxy.documentID, isCorrection: true)
        insertText(fix.insertText + " ")
        updateUndo(appending: fix.insertText + " ")
        pendingCorrection = undo
        isEditingCandidate = false
    }

    /// 正文或光标被别处改动：补的空格、连按空格与点触邻键的记录都作废。
    private func forgetTypingContext() {
        automaticBoundary = nil
        spaceShortcut.reset()
        contactContext = nil
    }

    // MARK: - 左滑按词删除（R29）

    private struct WordDeletion {
        /// 组词中：选中的是整个拼音。
        let composing: Bool
        let context: String
        let after: String?
        let document: UUID?
        let steps: [Int]
        var count = 0
        func text(_ words: Int) -> String { String(context.suffix(steps.prefix(words).reduce(0, +))) }
    }
    private var wordDeletion: WordDeletion?

    private func selectWords(_ wanted: Int) {
        if wordDeletion == nil {
            recentDeleteTaps.removeAll()
            finishPendingCompletion()
            clearUndo()
            Self.savedComposition = nil
            forgetTypingContext()
            // 扣着键时能删的只有末尾的拼音：它前面的还没上屏。
            let composing = !held.isEmpty || pinyin?.isComposing == true
            // R69：显示的是所示字母，不是交给引擎的数字。
            let context = !held.isEmpty ? heldLetters : composing ? pinyin?.letters ?? "" : proxy?.contextBefore ?? ""
            wordDeletion = WordDeletion(composing: composing, context: context, after: proxy?.contextAfter,
                document: proxy?.documentID,
                steps: composing ? [context.count].filter { $0 > 0 } : Self.wordDeleteSteps(contextBefore: context))
        }
        guard var deletion = wordDeletion else { return }
        let count = min(wanted, deletion.steps.count)
        guard count != deletion.count else { return }
        deletion.count = count
        wordDeletion = deletion
        vibrateKey()
        let text = deletion.text(count)
        let isPassword = proxy?.isSecureTextEntry == true
        let steps = isPassword || deletion.composing ? 0 : count
        container?.candidateBar.showDeletion(count == 0 ? nil
            : isPassword ? String(repeating: "•", count: text.count) : text, steps: steps)
    }

    private func endWordDelete(commit: Bool) {
        guard let deletion = wordDeletion else { return }
        wordDeletion = nil
        container?.candidateBar.showDeletion(nil)
        guard commit, deletion.count > 0 else { return }
        if deletion.composing {
            if held.isEmpty { editPinyin { $0.reset() } } else { held.append(.erase(deletion.context.count)) }
            refreshCandidates()
            return
        }
        // 宿主在此期间改过正文就什么也不删。
        guard let proxy, proxy.contextBefore == deletion.context, proxy.contextAfter == deletion.after,
              proxy.documentID == deletion.document else { return }
        let removed = deletion.text(deletion.count)
        willPerformKey?(FunctionKeyID.delete)
        isEditingCandidate = true
        deleteText(removed.count)
        if !proxy.isSecureTextEntry {
            undo = CandidateUndo(original: removed, inserted: "", before: "", after: proxy.contextAfter,
                document: proxy.documentID)
            updateUndo(appending: "")
        }
        isEditingCandidate = false
        didPerformKey?()
        candidateContextSnapshot = nil
        container?.keyboardView.backspace(context: proxy.contextBefore)
        syncAutoShift()
        refreshCandidates()
    }

    private func holdShift(_ held: Bool, slidToLetter: Bool = false) {
        guard engine.holdShift(held, slidToLetter: slidToLetter) else { return }
        showPage()
    }

    /// 把当前位置是否需要大写告诉状态机，由它点亮或熄灭 Shift。
    private func syncAutoShift() {
        let context = proxy?.contextBefore
        let type = proxy?.autocapitalizationType ?? .sentences
        // 全大写与正文无关：不需要上下文，位置按打过的字母数算，迟到的上下文不影响。
        let allCaps = type == .allCharacters
        let wanted = !isChinese && proxy?.keyboardType.addressShortcuts == nil && (allCaps || context != nil) &&
            AutoCapitalize.shouldCapitalize(contextBefore: context, type: type)
        let document = proxy?.documentID?.uuidString ?? ""
        let position = allCaps ? "\(document)\u{0}\(lettersTyped)" : context.map {
            "\(document)\u{0}\($0)\u{0}\(proxy?.contextAfter ?? "")"
        }
        if engine.setAutoCapitalize(wanted, at: position) { showPage() }
    }

    /// 数字/符号页打完空格回字母页；数字类输入框除外。
    private func returnToLetters() {
        guard engine.page != .letters, proxy?.keyboardType.prefersNumbers != true else { return }
        _ = engine.handleKey(FunctionKeyID.letters)
        refreshCandidates()
    }

    // MARK: - 剪贴板（R32）

    /// 测试换掉。只问 changeCount 与有没有文字，这两样不弹系统询问；内容只经粘贴按钮到手。
    var pasteboardState: () -> (changeCount: Int, hasText: Bool) = {
        (UIPasteboard.general.changeCount, UIPasteboard.general.hasStrings)
    }
    var clipboardOffer = ClipboardOffer(store: .standard)
    var clipboardHistory = ClipboardHistory.standard
    /// 测试换掉。
    var clipboardNow: () -> TimeInterval = { Date().timeIntervalSince1970 }
    private var clipboardTimer: Timer?
    private(set) var offersPaste = false

    func updatePasteOffer() {
        var offered = false
        // 没有「完全访问」时连剪贴板都不问。
        if host == .keyboardExtension, fullAccessProvider?() == true, proxy?.isSecureTextEntry != true {
            let state = pasteboardState()
            offered = clipboardOffer.offers(changeCount: state.changeCount, hasText: state.hasText, now: clipboardNow())
        }
        offersPaste = offered
        container?.candidateBar.showPaste(offered)
    }

    private func dismissPasteOffer() {
        guard offersPaste else { return }
        clipboardOffer.dismiss()
        updatePasteOffer()
    }

    private func paste(_ providers: [NSItemProvider]) {
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return }
        let sensitive = !ClipboardHistory.sensitiveTypes.isDisjoint(with: provider.registeredTypeIdentifiers)
        let document = proxy?.documentID
        _ = provider.loadObject(ofClass: NSString.self) { [weak self] object, _ in
            guard let text = object as? String else { return }
            DispatchQueue.main.async {
                guard let self, self.proxy?.documentID == document else { return }
                self.pasteOffered(text, sensitive: sensitive)
            }
        }
    }

    /// 点了粘贴按钮拿到的文字：上屏，该留的留进历史。
    func pasteOffered(_ text: String, sensitive: Bool) {
        clipboardOffer.dismiss()
        updatePasteOffer()
        // 不学习的输入框：iOS 没有专门的信号，以关掉自动纠错为准。
        if settings.clipboardHistory, !sensitive, proxy?.isSecureTextEntry != true, proxy?.autocorrectionType != .no {
            clipboardHistory.add(text, now: clipboardNow())
        }
        insertPasted(text)
    }

    /// 整段一次插入，一步可撤销。
    private func insertPasted(_ text: String) {
        guard let proxy, !text.isEmpty else { return }
        container?.keyboardView.endErase()
        finishPendingCompletion()
        clearUndo()
        Self.savedComposition = nil
        forgetTypingContext()
        commitAsTyped()
        willPerformKey?("")
        settleDigitMark(before: text)
        isEditingCandidate = true
        insertText(text)
        undo = CandidateUndo(original: "", inserted: text, before: proxy.contextBefore ?? "",
            after: proxy.contextAfter, document: proxy.documentID, isPaste: true)
        updateUndo(appending: "")
        isEditingCandidate = false
        didPerformKey?()
        candidateContextSnapshot = nil
        refreshCandidates()
    }

    private func showClipboard() {
        guard let container else { return }
        container.keyboardView.endErase()
        finishPendingCompletion()
        commitAsTyped()
        container.setClipboard(visible: true)
        updateClipboard { $0.items(now: $1, offAt: self.settings.clipboardHistoryOffAt) }
    }

    private func updateClipboard(_ change: (ClipboardHistory, TimeInterval) -> [ClipboardHistory.Item]) {
        container?.clipboard.show(change(clipboardHistory, clipboardNow()), history: settings.clipboardHistory)
    }

    private func setClipboardHistory(_ on: Bool) {
        settings.clipboardHistory = on
        purgeClipboard()
    }

    /// 过期的和关掉历史后不该留的，从文件里删掉。
    private func purgeClipboard() {
        guard host == .keyboardExtension else { return }
        clipboardHistory.items(now: clipboardNow(), offAt: settings.clipboardHistoryOffAt)
    }

    // MARK: - 中文

    private var language: InputLanguage { fieldLanguage ?? settings.language }
    /// 加载中的中文还是中文：不出英文候选、不自动大写。
    private var isChinese: Bool { language == .chinese && (pinyin != nil || isLoadingPinyin || pinyinDeferred) }
    /// R69：设置开了、在打中文、输入框不强制英文才是九宫格；引擎的方案和键盘的排版都看它。
    private var nineKeyActive: Bool { isChinese && !isEnglishField && settings.nineKey }
    /// 有未上屏的拼音：引擎在组词，或加载中扣着键。
    private var isComposing: Bool { pinyin?.isComposing == true || !held.isEmpty }

    /// 切换语言：未完成的拼音按字母上屏。网址等强制英文的输入框里只改当前输入框。
    private func setLanguage(_ new: InputLanguage) {
        container?.keyboardView.endErase()
        if new != .chinese { Self.savedComposition = nil }
        finishPendingCompletion()
        clearUndo()
        commitAsTyped()
        digitMark = nil
        if fieldLanguage != nil { fieldLanguage = new } else { settings.language = new }
        automaticBoundary = nil
        spaceShortcut.reset()
        applyLanguage()
        if new == .chinese && pinyinDeferred { loadPinyin() }
    }

    private func applyLanguage() {
        // 按语言键时扣住的字母已经上屏；走到这里还扣着的，是换到了强制英文的输入框。
        if language != .chinese { held = [] }
        if !isChinese { pinyin?.reset() }
        // R69：方案跟着语言、输入框和设置走，先于排版和候选。换了输入框时也到这里，旧拼音不能上屏：
        // 这里不提交，方案真换了就由 configure 丢掉它。英文不换方案（来回换费时间）。
        if isChinese {
            pinyin?.configure(learns: settings.learnsWords, fuzzy: settings.fuzzyPinyin,
                              nineKey: nineKeyActive, scheme: settings.pinyinScheme,
                              emoji: settings.emojiSuggestions)
        }
        container?.keyboardView.setLanguage(language)
        showPage()
        onLanguageChanged?(language)
        lastNumeric = nil
        refreshCandidates()
    }

    /// 拼音组合优先处理按键；返回 false 时走与英文相同的直接输入。
    private func handlePinyin(_ event: InputEvent, keyID: String, neighbor: Character?) -> Bool {
        // 标点转全角用不到引擎。
        guard let pinyin else { return isLoadingPinyin && commitPunctuation(event) }
        let composing = pinyin.isComposing
        if composing, event.deleteCount > 0 {
            editPinyin { $0.deleteBackward() }
            aimBallAfterPinyinDelete()
            if !pinyin.isComposing { deleteRepeatStoppedByPinyin = true }
            refreshCandidates()
            return true
        }
        guard let text = event.insertedText, let character = text.first else { return false }
        let semicolonPinyin = composing && character == ";" && !nineKeyActive &&
            (pinyin.scheme == .ms || pinyin.scheme == .sogou)
        if character.isASCII, character.isLetter || (composing && character == "'") || semicolonPinyin,
           composing || character.isLowercase {
            if !composing { compositionStart = (proxy?.contextBefore, proxy?.documentID) }
            pinyinNeighbors = neighbors(pinyin.rawInput.count) + [neighbor]
            editPinyin { pinyin in
                // R69：九宫格的字母键进引擎的是数字，事件里带的是组内第二个字母；'1' 仍是分词。
                pinyin.type(NineKey.digit(keyID).flatMap { $0 > "1" ? $0 : nil } ?? Character(character.lowercased()))
            }
            refreshCandidates()
            return true
        }
        if composing {
            switch keyID {
            case FunctionKeyID.return: commitPinyin(typedLetters(pinyin.letters))
            default:
                // R69：letters 是候选栏所示的字母，raw 是交给引擎的原文；全键盘两者相同。
                let raw = pinyin.rawInput, letters = pinyin.letters, comment = pinyin.state.comment
                let learned = englishFirst == nil
                let converted = commitFirst()
                let mark = keyID == FunctionKeyID.space ? "" : ChinesePunctuation.convert(text, after: converted)
                commitConverted(converted, letters: letters, mark: mark, learned: learned, raw: raw)
                // R69.5 空格上屏：敲出末字拼音的首字母。全键盘没有注释，不敲。
                if keyID == FunctionKeyID.space, !isReplaying, let initial = lastSyllableInitial(comment) {
                    container?.keyboardView.animateCompletionCharacter(initial)
                }
            }
            return true
        }
        return commitPunctuation(event)
    }

    /// R69.5：首选注释（完整拼音）末一个音节的首字母；没有注释返回 nil。
    private func lastSyllableInitial(_ comment: String) -> Character? {
        comment.split(separator: " ").last?.first
    }

    /// R69.4 “重输”：清掉未上屏的拼音或扣住的键，不碰正文；没有拼音时什么也不做。
    private func clearComposing() {
        if let pinyin, pinyin.isComposing { editPinyin { $0.reset() } }
        else if !held.isEmpty { held = [] }
        else { return }
        refreshCandidates()
        showCursor(proxy?.contextBefore)
    }

    /// 没在组词时的中文标点。
    private func commitPunctuation(_ event: InputEvent) -> Bool {
        guard let text = event.insertedText, text.count == 1, let ch = text.first,
              !ch.isASCII, !ch.isLetter, !ch.isNumber else { return false }
        let punctuation = ChinesePunctuation.convert(text, after: proxy?.contextBefore)
        commitPinyin(punctuation, typing: punctuation)
        return true
    }

    /// 空格取首选：可能是英文词（R31.4）。
    private func commitFirst() -> String {
        englishFirst ?? pinyin?.commitFirst() ?? ""
    }

    private var englishFirst: String? {
        // 没有原候选时纠错会排在最前，空格也不能上它（R21.2）。
        guard let first = pinyinShown.first, first.index == nil, first.correction == nil else { return nil }
        return first.word
    }

    /// 拼音转换上屏，并给出「恢复 <拼音>」（R43）。learned：经 librime 上屏，可能刚记住了词。
    /// R69：letters 是候选栏所示的字母，raw 是交给引擎的原文；全键盘两者相同（nil 即 letters）。
    private func commitConverted(_ converted: String, letters: String, mark: String = "", learned: Bool,
                                 raw: String? = nil) {
        let raw = raw ?? letters
        let kept = neighbors(raw.count)
        if mark.isEmpty { container?.keyboardView.clearPrintedDie() }
        commitPinyin(converted + mark, typing: mark)
        // R43.4 原样上屏的不给恢复；密码框里不把拼音显示出来。
        guard converted != letters, converted != typedLetters(letters), let proxy, !proxy.isSecureTextEntry else { return }
        clearUndo()
        undo = CandidateUndo(original: letters, inserted: "", before: "", after: proxy.contextAfter,
            document: proxy.documentID, pinyin: (kept, mark.count, learned && pinyin?.learns == true, raw))
        updateUndo(appending: converted + mark)
    }

    /// R69：按原文进正文的拼音。问引擎而不问键盘：字母是它给的，九宫格里 ' 是锁定读法时它加的，用户没打过，
    /// 不进正文；全键盘的是用户打的，照留。
    private func typedLetters(_ letters: String) -> String {
        pinyin?.nineKey == true ? letters.replacingOccurrences(of: "'", with: "") : letters
    }

    /// 下一个要写的是数字或空格就保留半角，别的先把标点改成全角（R41）。
    private func settleDigitMark(before next: String?) {
        guard let pending = digitMark, let next = next?.first else { return }
        digitMark = nil
        guard !(next.isASCII && next.isNumber), next != " ", let proxy,
              proxy.contextBefore == pending.context, proxy.documentID == pending.document else { return }
        swapLast(with: Self.fullwidthMark(pending.mark))
    }

    private static func halfwidthMark(for id: String) -> String? {
        switch id {
        case "，": return ","
        case "。": return "."
        case "：": return ":"
        default: return nil
        }
    }

    private static func fullwidthMark(_ half: String) -> String {
        switch half {
        case ",": return "，"
        case ".": return "。"
        default: return "："
        }
    }

    /// R41：键 id 是全角，先写进正文的是半角，按实际写入的半角字符与位置记。
    private func rememberDigitMark(keyID: String) {
        guard isChinese, let half = Self.halfwidthMark(for: keyID),
              let context = proxy?.contextBefore, context.hasSuffix(half) else { return }
        let beforeMark = String(context.dropLast(half.count))
        guard ChinesePunctuation.isRevisable(half, after: beforeMark) else { return }
        digitMark = DigitMark(mark: half, context: context, document: proxy?.documentID)
    }

    /// 换掉光标前的最后一个字。
    private func swapLast(with text: String) {
        isEditingCandidate = true
        deleteText(1)
        insertText(text)
        isEditingCandidate = false
        // 这是自己改的：扣住的键不能当成光标移动过而丢掉。
        if !held.isEmpty { heldStart = (proxy?.contextBefore, proxy?.documentID) }
    }

    private func neighbors(_ count: Int) -> [Character?] {
        Array((pinyinNeighbors + Array(repeating: nil, count: count)).prefix(count))
    }

    private func mixed(_ composition: PinyinEngine.State) -> [PinyinChoice] {
        let letters = pinyin?.rawInput ?? ""
        // 已经选掉一部分（预编辑里有汉字）时不给英文。
        let untouched = !composition.preedit.isEmpty && composition.preedit.allSatisfy(\.isASCII) && !letters.contains("'")
        // R69.9：九宫格打的数字对不出英文词，也不做邻键纠错。
        let shuangpin = !nineKeyActive && pinyin?.scheme != nil && pinyin?.scheme != .full
        let offers = untouched && !nineKeyActive ? candidates.englishOffers(letters) : (nil, nil)
        var shown: [PinyinChoice] = EnglishMix.merge(letters, chinese: composition.candidates, offers: offers, shuangpin: shuangpin)
            .map { ($0.word, $0.index, nil) }
        guard let found = pinyin?.corrections(neighbors: neighbors(letters.count)) else { return shown }
        // 后面同样的原候选（只转换了前几个音节的）不再列一遍。
        shown.removeAll { choice in (choice.index ?? -1) >= found.at && found.items.contains { $0.word == choice.word } }
        // R21.5：排在原有整串候选之后；正好在这个位置的英文词留在前面。
        var place = shown.firstIndex { $0.index == found.at - 1 }.map { $0 + 1 } ?? shown.count
        while place < shown.count, shown[place].index == nil { place += 1 }
        shown.insert(contentsOf: found.items.map { ($0.word, nil, $0) }, at: place)
        return shown
    }

    private func loadMoreCandidates() {
        guard let pinyin, pinyin.state.hasMore else { return }
        pinyin.loadMore()
        refreshCandidates()
    }

    // MARK: - 引擎加载（R42）

    private enum Held {
        case key(InputEvent, id: String, neighbor: Character?)
        /// 长按换符号、左滑删拼音：抹掉末尾这么多个字母。
        case erase(Int)
        case deleteTouch
        case deleteRepeat(heldFor: TimeInterval)
    }
    /// 加载中扣住的按键：从第一个拼音字母起按顺序排队，加载结束后补打。
    private var held: [Held] = []
    private var heldStart: (context: String?, document: UUID?)?
    private var isReplaying = false
    private var isDismissed = false

    private func requestPinyin(_ completion: @escaping (PinyinEngine?) -> Void) {
        if let loadEngine {
            loadEngine(settings.learnsWords, settings.fuzzyPinyin, nineKeyActive, completion)
        } else {
            PinyinLoader.shared.load(learns: settings.learnsWords, fuzzy: settings.fuzzyPinyin,
                                     nineKey: nineKeyActive, scheme: settings.pinyinScheme,
                                     emoji: settings.emojiSuggestions, completion: completion)
        }
    }

    private func loadPinyin() {
        pinyinLoadWork?.cancel()
        pinyinLoadWork = nil
        guard pinyin == nil, !isLoadingPinyin else { return }
        pinyinDeferred = false
        isLoadingPinyin = true
        requestPinyin { [weak self] in self?.pinyinLoaded($0) }
    }

    private func pinyinLoaded(_ engine: PinyinEngine?) {
        isLoadingPinyin = false
        pinyin = engine
        // 引擎早已建好时在 init 里当场回来，这时还没有界面。
        guard container != nil else { return }
        dropHeldIfMoved()
        // 先让引擎跟上设置再补打：关了记词就不能用记词方案组词。
        // 不重跑 applyAppearance，避免异步加载完成时打断当前外观或触发多余重排。
        settings.reload()
        configurePinyin()
        applyLanguage()
        soundPreflight()
        let keys = held
        held = []
        replay(keys, asTyped: engine == nil)
        refreshCandidates()
        if !isDismissed { attemptKeptCompositionRestore() }
    }

    private func retryPinyin() {
        loadPinyin()
        refreshCandidates()
    }

    /// 扣住了就返回 true。不上字也不删字的键（Shift、翻页、设置）照常处理。
    private func hold(_ event: InputEvent, keyID: String, neighbor: Character?) -> Bool {
        guard language == .chinese, event.insertedText != nil || event.deleteCount > 0 else { return false }
        if held.isEmpty {
            guard let first = event.insertedText?.first, first.isASCII, first.isLetter, first.isLowercase else { return false }
            heldStart = (proxy?.contextBefore, proxy?.documentID)
        }
        held.append(.key(event, id: keyID, neighbor: neighbor))
        if event.deleteCount > 0 { container?.keyboardView.backspace(context: heldText) }
        if event.pageChanged || event.shiftChanged { showPage() }
        refreshCandidates()
        return true
    }

    /// 扣住的键打出来的样子，显示在预编辑里。
    private var heldText: String {
        var text = ""
        for key in held {
            switch key {
            case let .key(event, _, _):
                if event.deleteCount > 0 { text = String(text.dropLast()) }
                text += event.insertedText ?? ""
            case let .erase(count): text = String(text.dropLast(count))
            case .deleteRepeat: text = String(text.dropLast())
            case .deleteTouch: break
            }
        }
        return text
    }

    /// heldText 末尾还在组词的那段拼音。
    private var heldLetters: String {
        let allowsSemicolon = !nineKeyActive && (settings.pinyinScheme == .ms || settings.pinyinScheme == .sogou)
        return String(heldText.reversed().prefix {
            $0.isASCII && ($0.isLetter || $0 == "'" || (allowsSemicolon && $0 == ";"))
        }.reversed())
    }

    /// asTyped：没有引擎可用（加载失败，或换语言时还没加载完），按直接输入上屏，一个字母不丢。
    private func replay(_ keys: [Held], asTyped: Bool) {
        guard !keys.isEmpty else { return }
        isReplaying = true
        defer { isReplaying = false }
        for key in keys {
            switch key {
            case let .key(event, id, neighbor):
                clearUndo()
                willPerformKey?(id)
                settleDigitMark(before: event.insertedText)
                didPerformKey?()
                defer { rememberDigitMark(keyID: id) }
                if !asTyped, isChinese, handlePinyin(event, keyID: id, neighbor: neighbor) { continue }
                willPerformKey?(id)
                inputDirectly(event, keyID: id, before: proxy?.contextBefore, tapped: nil)
                didPerformKey?()
            case let .erase(count):
                if !asTyped {
                    editPinyin { pinyin in (0..<count).forEach { _ in pinyin.deleteBackward() } }
                    continue
                }
                willPerformKey?(FunctionKeyID.delete)
                deleteText(count)
                didPerformKey?()
            case .deleteTouch: resetDeleteRepeatHold()
            case let .deleteRepeat(heldFor): handleDeleteRepeat(heldFor: heldFor)
            }
        }
    }

    /// 要在拼音之后放别的东西（换语言、粘贴）：组合按所示字母上屏，扣住的键也是。
    private func commitAsTyped() {
        if let pinyin, pinyin.isComposing { commitPinyin(typedLetters(pinyin.letters)) }
        let keys = held
        held = []
        replay(keys, asTyped: true)
    }

    /// 与组合一样：光标移动或换了输入框就丢掉。
    private func dropHeldIfMoved() {
        if !held.isEmpty, let start = heldStart, !isAnchored(start) { held = [] }
    }

    /// 让引擎跟上设置。切换方案会丢掉组合，所以先把拼音按字母上屏。
    private func configurePinyin() {
        guard let pinyin else {
            // 没有引擎也要跟着清撤销过的词。
            if host == .keyboardExtension { settings.applyPendingClear { false } }
            return
        }
        let learns = settings.learnsWords, fuzzy = settings.fuzzyPinyin
        let scheme = settings.pinyinScheme, emoji = settings.emojiSuggestions
        // 英文时不动九宫格与双拼方案（同 applyLanguage）；回到中文时再换。
        let nineKey = isChinese ? nineKeyActive : pinyin.nineKey
        let targetScheme = isChinese ? scheme : pinyin.scheme
        if pinyin.isComposing, learns != pinyin.learns || fuzzy != pinyin.fuzzy ||
            nineKey != pinyin.nineKey || targetScheme != pinyin.scheme {
            commitPinyin(typedLetters(pinyin.letters))
        }
        pinyin.configure(learns: learns, fuzzy: fuzzy, nineKey: nineKey, scheme: targetScheme, emoji: emoji)
        // App 与键盘各有一份词典：App 里清除过的，键盘在这里跟着清。
        if host == .keyboardExtension { settings.applyPendingClear { pinyin.clearLearnedWords() } }
    }

    /// R42.5 走同一个加载入口；排在本控制器的加载之后，所以扣住的键先补打完。
    private func clearLearnedWords(_ done: @escaping (Bool) -> Void) {
        Self.savedComposition = nil
        settings.forgetKeptWords()
        retryPinyin()
        requestPinyin { [weak self] engine in
            guard let self, engine != nil, let pinyin else { return done(false) }
            if pinyin.isComposing { commitPinyin(typedLetters(pinyin.letters)) }
            let cleared = pinyin.clearLearnedWords()
            if cleared { settings.recordLearnedWordsClear(writable: fullAccessProvider?() ?? true) }
            refreshCandidates()
            done(cleared)
        }
    }

    /// typing：text 里不是由拼音转换来的部分（标点）。拼音字母在敲下时已经计过步。
    private func commitPinyin(_ text: String, typing: String = "") {
        dropCursorTrail()
        pinyin?.reset()
        willPerformKey?("")
        isEditingCandidate = true
        forgetUnknownContext()
        proxy?.insertText(text)
        if !text.isEmpty { KeyboardPerfTrace.shared.mark(.textCommit) }
        countInsert(typing)
        isEditingCandidate = false
        didPerformKey?()
        lastCommit = text
        refreshCandidates()
    }

    /// 光标移动或换了输入框就放弃组合。宿主可能稍后才报告上一次上屏的文字，那不算移动。
    private func discardMovedComposition() {
        dropHeldIfMoved()
        guard let pinyin, pinyin.isComposing, let start = compositionStart else { return }
        if !isAnchored(start) { pinyin.reset() }
    }

    private func isAnchored(_ start: (context: String?, document: UUID?)) -> Bool {
        let context = proxy?.contextBefore
        return proxy?.documentID == start.document &&
            (context == start.context || (!lastCommit.isEmpty && context?.hasSuffix(lastCommit) == true))
    }

    private var lastRepeatExpectedContext: String?
    private var deleteRepeatStoppedByPinyin = false

    private func resetDeleteRepeatHold() {
        lastRepeatExpectedContext = nil
        deleteRepeatStoppedByPinyin = false
    }

    /// MechanicalKeyboardView 长按退格连删（onDeleteRepeat），heldFor 为手指按住时长。
    public func handleDeleteRepeat(heldFor: TimeInterval = 0) {
        pendingCorrection = nil
        digitMark = nil
        clearUndo()
        if !held.isEmpty {
            held.append(.deleteRepeat(heldFor: heldFor))
            vibrateKey()
            container?.keyboardView.backspace(context: heldText)
            refreshCandidates()
            return
        }
        if let pinyin, pinyin.isComposing {
            if !deleteRepeatStoppedByPinyin {
                editPinyin { $0.deleteBackward() }
                vibrateKey()
                aimBallAfterPinyinDelete()
                if !pinyin.isComposing { deleteRepeatStoppedByPinyin = true }
                refreshCandidates()
            }
            return
        }
        // 同一次长按删完拼音后一直停住，不接着删正文。
        if deleteRepeatStoppedByPinyin { return }
        let context = proxy?.contextBefore
        var count = Self.deleteStepLength(contextBefore: context, heldFor: heldFor)
        if let current = context, let expected = lastRepeatExpectedContext,
           !(current == expected || (current.count > expected.count && current.hasSuffix(expected))) {
            // 宿主回报的上下文与上次删除不符（连删太快、上下文迟到）：退回一次只删一字。
            count = 1
        }
        guard count > 0 else { return }
        willPerformKey?(FunctionKeyID.delete)
        defer { didPerformKey?() }
        deleteText(count)
        if context != "" { vibrateKey() }
        lastRepeatExpectedContext = context.map { String($0.dropLast(min(count, $0.count))) }
        if context != "" { container?.keyboardView.backspace(context: proxy?.contextBefore) }
        refreshCandidates()
    }

    /// R33.5 字球对准拼音里剩下的最后一个字母（字球上没有 '）；拼音删完就看正文。
    private func aimBallAfterPinyinDelete() {
        guard let pinyin else { return }
        var letters = pinyin.letters
        while letters.hasSuffix("'") { letters.removeLast() }
        container?.keyboardView.backspace(context: pinyin.isComposing ? letters : proxy?.contextBefore)
    }

    /// R10 长按一步要删的字素数：1 秒前逐字；之后换行单独删，空格连同前面的词一起删（不跨换行），
    /// 标点/符号一次删一个字素；无上下文时一次一字。
    static func deleteStepLength(contextBefore: String?, heldFor: TimeInterval) -> Int {
        guard heldFor >= 1.0 else { return 1 }
        guard let context = contextBefore else { return 1 }
        let chars = Array(context)
        guard !chars.isEmpty else { return 1 }
        if chars.last!.isNewline { return 1 }
        var spaceCount = 0
        while spaceCount < chars.count, !chars[chars.count - 1 - spaceCount].isNewline,
              chars[chars.count - 1 - spaceCount].isWhitespace { spaceCount += 1 }
        let nonSpace = spaceCount == 0 ? context : String(context.dropLast(spaceCount))
        guard let last = nonSpace.last else { return spaceCount }
        if last.isNewline { return max(1, spaceCount) }
        if !last.isLetter && !last.isNumber { return 1 }

        let ns = nonSpace as NSString
        let newline = ns.rangeOfCharacter(from: .newlines, options: .backwards)
        let start = newline.location == NSNotFound ? 0 : NSMaxRange(newline)
        guard ns.length > start else { return 1 }
        let tokenizer = CFStringTokenizerCreate(kCFAllocatorDefault, ns as CFString,
            CFRange(location: start, length: ns.length - start), kCFStringTokenizerUnitWord, nil)
        var lastRange = CFRange(location: kCFNotFound, length: 0)
        while CFStringTokenizerAdvanceToNextToken(tokenizer).rawValue != 0 {
            let range = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            if range.location != kCFNotFound { lastRange = range }
        }
        let lastChar = ns.rangeOfComposedCharacterSequence(at: ns.length - 1)
        let range = NSRange(location: lastRange.location, length: lastRange.length)
        guard lastRange.location != kCFNotFound,
              NSMaxRange(range) == NSMaxRange(lastChar) else { return 1 }
        let wordCount = ns.substring(with: range).count
        return min(chars.count, spaceCount + max(1, wordCount))
    }

    /// R29：左滑按词删除时，依次每一步的字素数，从正文末尾往前，走到给定上下文的开头为止。
    static func wordDeleteSteps(contextBefore: String) -> [Int] {
        var rest = contextBefore
        var steps: [Int] = []
        while !rest.isEmpty {
            let count = min(rest.count, max(1, deleteStepLength(contextBefore: rest, heldFor: 1)))
            steps.append(count)
            rest.removeLast(count)
        }
        return steps
    }

    /// 宿主文本变化（textDidChange、光标移动）→ 旧候选失效，按新上下文重算。
    func synchronizeField(force: Bool = false) {
        container?.keyboardView.isSecureField = proxy?.isSecureTextEntry == true
        let type = proxy?.keyboardType ?? .default
        // 换输入框时标识符会瞬间为 nil，只认两个确定的标识符之间的变化。
        if let document = proxy?.documentID, document != ballDocument {
            if ballDocument != nil { restartBall() }
            ballDocument = document
        }
        guard force || type != lastKeyboardType else { return }
        restartBall()
        automaticBoundary = nil
        lastKeyboardType = type
        isEnglishField = type.prefersNumbers ||
            [.URL, .emailAddress, .asciiCapable, .asciiCapableNumberPad].contains(type)
        fieldLanguage = isEnglishField ? .english : nil
        applyLanguage()
        spaceShortcut.reset()
        engine.reset()
        if type.prefersNumbers { _ = engine.handleKey(FunctionKeyID.numbers) }
        showPage()
        syncAutoShift()
        synchronizeReturnFace()
    }

    func synchronizeReturnFace() {
        container?.keyboardView.setReturnLegend(Self.returnFace(for: proxy?.returnKeyType ?? .default))
    }

    /// R12 回车键面文案；只改显示，不改变按下后的行为。未声明（含换行）显示 ⏎。
    static func returnFace(for type: UIReturnKeyType) -> String {
        switch type {
        case .go: return String(localized: "前往")
        case .search, .google, .yahoo: return String(localized: "搜索")
        case .send: return String(localized: "发送")
        case .next: return String(localized: "下一项")
        case .done: return String(localized: "完成")
        case .join: return String(localized: "加入")
        case .route: return String(localized: "路线")
        case .continue: return String(localized: "继续")
        case .emergencyCall: return String(localized: "呼叫")
        default: return "⏎"
        }
    }

    public func textDidChange() {
        guard !isEditingCandidate else { return }
        // 试打页原生浮点光标拖动中：跳过候选/大小写等重计算，只轻量同步字球朝向，松手时再统一刷新。
        if isCursorDragging && proxy?.supportsFloatingCursor == true {
            showCursor(proxy?.contextBefore, onlyIfChanged: true)
            return
        }
        if undo != nil && !undoMatches { clearUndo() }
        if let pending = digitMark,
           proxy?.contextBefore != pending.context || proxy?.documentID != pending.document { digitMark = nil }
        if let boundary = automaticBoundary,
           proxy?.contextBefore != boundary.context || proxy?.documentID != boundary.document { automaticBoundary = nil }
        synchronizeField()
        synchronizeReturnFace()
        discardMovedComposition()
        // R34.10：宿主清空了输入框。必须是从有字变成没字，迟到的 "" 不算。
        if proxy?.contextBefore == "", lastKnownContext?.isEmpty == false, proxy?.contextAfter?.isEmpty != false,
           pinyin?.isComposing != true { column = 0 }
        refreshCandidates()
        attemptKeptCompositionRestore()
        // 自己走格时调的（试打页在移动里同步回调）不算系统回报。
        if !isSteppingCursor { followCursorReport() }
    }

    // MARK: - 拖动光标（R62）

    /// 系统移光标是异步的：拖动时按记下的前后文字取字。
    private struct CursorTrail {
        /// nil = 没有记录或已超出记录。
        var before: String?
        var after = ""
        var stepped = false
        var releasedAt: TimeInterval?
        /// 字球上次指向的球与字，避免重复转动。
        var shown: String?
        /// R63 删字记录：最后一次改动的时间（nil = 只移过光标）、经过的前文、可放回的字。
        var editedAt: TimeInterval?
        var history: [String] = []
        var erased: [Character] = []
        /// 记录用完、系统又不给前文时，已经试过一次退格。
        var probed = false
    }
    /// R63 删除模式这一次的状态。
    private struct Erasing {
        var count = 0
        var deleted = false
        /// pinyin 为真时这次只删放拼音字母（letters），不碰正文。
        var pinyin = false
        var letters: [String] = []
    }
    private var erasing: Erasing?
    private var cursorTrail: CursorTrail?
    private var cursorSettleCancel: (() -> Void)?
    private var isSteppingCursor = false
    /// 是否正处于字球或空格拖动光标状态（供扩展跳过拖动期间不必要的根视图 relayout）。
    public private(set) var isCursorDragging = false
    /// R67 键盘扩展里拖动攒下、还没发给系统的净步数，以及 40 ms 合并发送的重复计时器。
    static let cursorSendInterval: TimeInterval = 0.04
    private var cursorSendPending = 0
    private var cursorSendCancel: (() -> Void)?
    /// 攒着的步里按当时系统值裁过、预计宿主真会走的净格数：记录未知时数系统值滞后多少用。
    private var cursorSendMoved = 0
    /// R68.4 端点停留一次删放多个字时为真：editErasing 只留记录，反馈整批后做一次。
    private var isErasingBatch = false
    private var eraseBatchEdited = false

    private func startCursorTrail() {
        // 删字还在等系统回报：记录原样留着，单点字球不能把它丢掉。
        if cursorTrail?.editedAt != nil, cursorSettleCancel != nil { return }
        // 上一拖还没校准：系统多半还没跟上，接着用它的记录。
        let pending = cursorSettleCancel == nil ? nil : cursorTrail
        dropCursorTrail()
        if let pending {
            cursorTrail = CursorTrail(before: pending.before, after: pending.after, shown: pending.shown)
        } else {
            cursorTrail = CursorTrail()
            readCursorTrail()
        }
    }

    private func readCursorTrail() {
        cursorTrail?.before = proxy?.contextBefore
        cursorTrail?.after = proxy?.contextAfter ?? ""
    }

    private func releaseCursorTrail() {
        // R67.3 抬手立即发出并停表，下一次拖动的第一步也立即发。
        flushCursorSend()
        if cursorTrail?.stepped == true { cursorTrail?.releasedAt = nowProvider() } else { dropCursorTrail() }
    }

    private func dropCursorTrail() {
        cursorSettleCancel?()
        cursorSettleCancel = nil
        cursorTrail = nil
        // R67.3 编辑之前先发出未发的步；该丢弃的路径（换输入框、收起、重新接入）先调 discardCursorSend()。
        flushCursorSend()
    }

    private func dragCursor(by steps: Int) -> Int {
        if cursorTrail == nil { cursorTrail = CursorTrail() }
        guard var trail = cursorTrail, var before = trail.before else { return markStepped(moveCursor(by: steps)) }
        var count = min(abs(steps), (steps < 0 ? before : trail.after).count)
        let utf16Offset: Int
        if count == 0 {
            // 记录走完了：系统给出确定的边界才算到头（UIKit 会截断上下文）。
            let current = proxy?.contextBefore
            if steps < 0 ? current == "" : current != nil && (proxy?.contextAfter ?? "").isEmpty { return 0 }
            // 有在途的移动、系统只是停在已走过的字里：等校准再定，不当成截断转成未知继续走。
            if cursorSettleCancel != nil, lagsBehindRecord(steps, before: before, after: trail.after) { return 0 }
            trail.before = nil
            count = abs(steps)
            utf16Offset = steps < 0 ? -count : count
        } else if steps < 0 {
            let skipped = before.suffix(count)
            utf16Offset = -skipped.utf16.count
            trail.after = skipped + trail.after
            before.removeLast(count)
            trail.before = before
        } else {
            let skipped = trail.after.prefix(count)
            utf16Offset = skipped.utf16.count
            trail.before = before + skipped
            trail.after.removeFirst(count)
        }
        cursorTrail = trail
        let moved = steps < 0 ? -count : count
        shiftCursor(by: utf16Offset, counting: moved)
        return markStepped(moved)
    }

    /// 记录走完时系统还停在已走过的字里：向左它的前文是我们记录后文的开头，向右它的后文是我们记录前文的结尾。
    private func lagsBehindRecord(_ steps: Int, before: String, after: String) -> Bool {
        if steps < 0 {
            guard let current = proxy?.contextBefore else { return false }
            return !current.isEmpty && after.hasPrefix(current)
        }
        guard let current = proxy?.contextAfter else { return false }
        return !current.isEmpty && before.hasSuffix(current)
    }

    private func markStepped(_ moved: Int) -> Int {
        if moved != 0 {
            cursorTrail?.editedAt = nil
            cursorTrail?.history = []
            cursorTrail?.erased = []
            cursorTrail?.stepped = true
            cursorTrail?.releasedAt = nil
        }
        return moved
    }

    private func showCursor(_ context: String?, onlyIfChanged: Bool = false) {
        let context = proxy?.isSecureTextEntry == true ? nil : context
        let wheel = container.map { "\($0.keyboardView.ballWheel)" } ?? ""
        let aim = wheel + (SelectricInk.aim(before: context).map { " \($0.lit) \($0.scalar)" } ?? "")
        if onlyIfChanged, aim == cursorTrail?.shown { return }
        cursorTrail?.shown = aim
        container?.keyboardView.showCursorCharacter(context: context)
    }

    private func scheduleCursorSettle() {
        // 成对符号后退一格这类移动没有记录，不用校准。
        guard cursorTrail != nil else { return }
        cursorSettleCancel?()
        cursorSettleCancel = completionTicker(0.15) { [weak self] in self?.settleCursor(fromTimer: true) }
    }

    /// R62.3 读系统真实值校准。
    private func settleCursor(fromTimer: Bool = false) {
        if cursorTrail?.editedAt != nil { return settleErase(fromTimer: fromTimer) }
        // R67.4 还有未发的步（计时器抖动才会撞上）：先发出，150 ms 重新计时，不校准。
        if cursorSendPending != 0 { return sendPendingCursor() }
        cursorSettleCancel?()
        cursorSettleCancel = nil
        guard cursorTrail != nil, let before = proxy?.contextBefore else { return }
        readCursorTrail()
        if before.isEmpty {
            column = 0
            if host == .keyboardExtension { container?.keyboardView.followCaret(0, animated: true) }
        }
        showCursor(before, onlyIfChanged: true)
    }

    private func followCursorReport() {
        guard let trail = cursorTrail else { return }
        if let released = trail.releasedAt, nowProvider() - released > 1 { return dropCursorTrail() }
        if trail.editedAt != nil { return settleErase() }
        // 还没走格：只更新记录，不转字球（R34.4）。
        if !trail.stepped { return readCursorTrail() }
        // 宿主已回报上一批移动：若拖动中还有攒着的步，不等计时器直接提前发出以压低延迟。
        if isCursorDragging, cursorSendPending != 0 {
            sendPendingCursor()
            restartCursorSendTimer()
        }
        // 没有待校准就没有在途的移动，回报即真值。
        if cursorSettleCancel == nil { return settleCursor() }
        // 在途时不让回报改字；换了球才重新对准。
        if let before = trail.before ?? proxy?.contextBefore { showCursor(before, onlyIfChanged: true) }
    }

    // MARK: - 双击字球删除（R63）

    private func startErasing() {
        finishPendingCompletion()
        startCursorTrail()
        cursorTrail?.releasedAt = nil
        cursorTrail?.erased = []
        erasing = Erasing()
        vibrateKey()
        showEraseBar()
    }

    /// 任何方式退出都到这里。删过正文的留着记录，等系统值一致再给撤销。
    private func finishErasing() {
        guard erasing != nil else { return }
        erasing = nil
        container?.candidateBar.showCursorMode(false)
        guard cursorTrail?.editedAt != nil else { return dropCursorTrail() }
        cursorTrail?.releasedAt = nowProvider()
        settleErase()
    }

    private func showEraseBar() {
        let count = proxy?.isSecureTextEntry == true ? 0 : erasing?.count ?? 0
        container?.candidateBar.showEraseMode(deleted: count)
    }

    private func erase(by steps: Int) { erase(steps, accelerating: false) }

    /// R68 手指停在滑轨端点外：视图只给方向和从第一步算起的停留时间，几个字在这里定。
    private func eraseHold(_ direction: Int, heldFor: TimeInterval) {
        let count: Int
        if erasing?.pinyin == true { count = 1 }
        else if direction > 0 { count = heldFor >= 1 ? 3 : 1 }
        else { count = eraseWordStep(heldFor: heldFor) }
        erase(direction * count, accelerating: true)
    }

    /// R68.2 一个词按 R10 的规则、按键盘自己的记录算；没有记录、有选区、正在组拼音时始终一字。
    private func eraseWordStep(heldFor: TimeInterval) -> Int {
        guard heldFor >= 1, let proxy, !proxy.hasSelection, pinyin?.isComposing != true,
              let before = cursorTrail?.before else { return 1 }
        return Self.deleteStepLength(contextBefore: before, heldFor: heldFor)
    }

    private func erase(_ steps: Int, accelerating: Bool) {
        // 扣着的键还没进引擎：拖动无效。
        guard erasing != nil, held.isEmpty else { return }
        isSteppingCursor = true
        isErasingBatch = accelerating
        eraseBatchEdited = false
        defer {
            isErasingBatch = false
            isSteppingCursor = false
        }
        var done = 0
        for _ in 0..<abs(steps) {
            guard steps < 0 ? eraseBackward() : putBack() else { break }
            erasing?.count += steps < 0 ? 1 : -1
            done += 1
            if !accelerating { vibrateKey() }
        }
        // R68.4 端点一次多字：只报一次 did、刷新一次候选和字球、安排一次校准；一个都没动就不震。
        if eraseBatchEdited {
            eraseBatchEdited = false
            finishEraseStep()
        }
        if accelerating, done > 0 { vibrateKey() }
        showEraseBar()
    }

    private func eraseBackward() -> Bool {
        if let pinyin, pinyin.isComposing {
            erasing?.pinyin = true
            let old = pinyin.rawInput
            editPinyin { $0.deleteBackward() }
            erasing?.letters.append(String(old.dropFirst(pinyin.rawInput.count)))
            showPinyinErase()
            return true
        }
        guard erasing?.pinyin == false, let proxy else { return false }
        if cursorTrail == nil {
            cursorTrail = CursorTrail()
            readCursorTrail()
        }
        // 有选区：删的是选区，记录作废，等校准后接手系统值（R63.5）。
        if proxy.hasSelection {
            cursorTrail?.before = nil
            cursorTrail?.erased = []
            cursorTrail?.history = []
        }
        // 记录非空就信记录（段首系统可能给 nil 或 ""）；没有记录才是普通退格。
        if cursorTrail?.before == "" {
            // 记录用完：系统说空就是到头；还有改动在途（整批里已删过）就等校准。
            if proxy.contextBefore == "" || cursorSettleCancel != nil || eraseBatchEdited { return false }
            if proxy.contextBefore != nil {
                readCursorTrail()
            } else if cursorTrail?.probed == true {
                return false
            } else {
                // 没确认到头：退一次格试试，不记录，也不连着试。
                cursorTrail?.probed = true
            }
        }
        if erasing?.deleted == false {
            erasing?.deleted = true
            clearUndo()
            Self.savedComposition = nil
            forgetTypingContext()
            digitMark = nil
        }
        if let character = cursorTrail?.before?.popLast() {
            cursorTrail?.erased.append(character)
            cursorTrail?.probed = false
        }
        editErasing {
            proxy.deleteBackward()
            step(-1)
            if proxy.contextBefore == "" { column = 0 }
        }
        return true
    }

    private func putBack() -> Bool {
        if erasing?.pinyin == true {
            guard let pinyin, let letters = erasing?.letters.popLast() else { return false }
            editPinyin { $0.restore($0.rawInput + letters) }
            showPinyinErase()
            return true
        }
        guard let character = cursorTrail?.erased.popLast() else { return false }
        cursorTrail?.before?.append(character)
        editErasing {
            proxy?.insertText(String(character))
            countInsert(String(character))
        }
        return true
    }

    private func editErasing(_ edit: () -> Void) {
        // 历次状态里要有改动前的那个：迟到的回报就靠它认出来。
        if let before = cursorTrail?.before, cursorTrail?.history.isEmpty == true {
            var old = before
            if let last = cursorTrail?.erased.last { old.append(last) }
            cursorTrail?.history = [old]
        }
        cursorTrail?.editedAt = nowProvider()
        cursorTrail?.stepped = true
        if let before = cursorTrail?.before { cursorTrail?.history.append(before) }
        // R68.4 端点一次多字只反馈一次：记录仍逐字留；will 只报第一字，did 和其余在 erase 里整批后做。
        if isErasingBatch {
            if !eraseBatchEdited { willPerformKey?(FunctionKeyID.delete) }
            eraseBatchEdited = true
        } else {
            willPerformKey?(FunctionKeyID.delete)
        }
        isEditingCandidate = true
        forgetUnknownContext()
        edit()
        isEditingCandidate = false
        if !isErasingBatch { finishEraseStep() }
    }

    private func finishEraseStep() {
        didPerformKey?()
        candidateContextSnapshot = nil
        refreshCandidates()
        showCursor(cursorTrail?.before ?? proxy?.contextBefore)
        scheduleCursorSettle()
    }

    private func showPinyinErase() {
        var letters = pinyin?.letters ?? ""
        while letters.hasSuffix("'") { letters.removeLast() }
        refreshCandidates()
        showCursor(letters.isEmpty ? proxy?.contextBefore : letters)
    }

    /// R63.10 系统值与记录对账：一致就续用，较早状态算迟到（最多 1 s），其余算应用改了字。
    private func settleErase(fromTimer: Bool = false) {
        guard var trail = cursorTrail, let editedAt = trail.editedAt else { return }
        let system = proxy?.contextBefore
        // 一方因截短只是另一方的末尾也算一致；系统为 "" 只认记录也空。
        func agrees(_ record: String) -> Bool {
            guard let system else { return record.isEmpty }
            return system == record || !system.isEmpty && (system.hasSuffix(record) || record.hasSuffix(system))
        }
        var paragraph = false
        if let record = trail.before {
            // 记录停在换行后、系统给 nil 或 ""：是段首，不是应用改了字。
            paragraph = system?.isEmpty != false && record.hasSuffix("\n")
            let older = system != record && system.map(trail.history.contains) == true
            if paragraph || !older && (record.isEmpty || agrees(record)) {
                if let system, system.count > record.count { trail.before = system }
            } else {
                // system 为 nil 时可能只是迟到。
                let late = older || system == nil || trail.history.contains(where: agrees)
                if late, nowProvider() - editedAt < 1 { return }
                trail.before = system
                trail.history = []
                trail.erased = []
            }
        } else {
            // 没有记录：只在 150 ms 计时到了才接手系统值；还没落地就接着等（计时器是重复的），最多 1 s。
            if cursorSettleCancel != nil, !fromTimer { return }
            if let system, proxy?.hasSelection != true {
                trail.before = system
            } else if nowProvider() - editedAt < 1 {
                return
            }
        }
        cursorSettleCancel?()
        cursorSettleCancel = nil
        cursorTrail = trail
        if system == "" {
            column = 0
            if host == .keyboardExtension { container?.keyboardView.followCaret(0, animated: true) }
        }
        showCursor(paragraph ? trail.before : system, onlyIfChanged: true)
        if trail.releasedAt != nil { offerEraseUndo() }
    }

    /// R63.7 一次恢复全部；校验与删词撤销相同。
    private func offerEraseUndo() {
        guard let erased = cursorTrail?.erased else { return }
        dropCursorTrail()
        guard !erased.isEmpty, let proxy, !proxy.isSecureTextEntry else { return }
        undo = CandidateUndo(original: String(erased.reversed()), inserted: "", before: "",
            after: proxy.contextAfter, document: proxy.documentID)
        updateUndo(appending: "")
    }

    // MARK: - 字球计步（R34）

    /// 字球所在的格子，0...18。只由键盘自己的编辑推动，不按正文重新数。
    private var column = 0
    private var lastKnownContext: String?
    private var ballDocument: UUID?

    private func restartBall() {
        // R67.3 换输入框：未发的步是给上一个输入框的，作废。
        discardCursorSend()
        dropCursorTrail()
        container?.keyboardView.endErase()
        column = 0
        lastKnownContext = nil
    }

    private func step(_ count: Int) {
        column = ((column + count) % 19 + 19) % 19
    }

    /// 盖掉选区（或正文本来就未知）时，先前看到的文字不再作数。
    private func forgetUnknownContext() {
        if proxy?.contextBefore == nil { lastKnownContext = nil }
    }

    private func insertText(_ text: String) {
        dropCursorTrail()
        forgetUnknownContext()
        proxy?.insertText(text)
        if !text.isEmpty { KeyboardPerfTrace.shared.mark(.textCommit) }
        countInsert(text)
    }

    private func countInsert(_ text: String) {
        if let newline = text.lastIndex(where: \.isNewline) {
            column = text[text.index(after: newline)...].count % 19
        } else {
            step(text.count)
        }
    }

    /// 删之前就确认是空的没删到东西；删完确认是空的回到最左；否则退这么多格。
    private func deleteText(_ count: Int) {
        dropCursorTrail()
        let empty = proxy?.contextBefore == ""
        for _ in 0..<count { proxy?.deleteBackward() }
        if empty { return }
        if proxy?.contextBefore == "" { column = 0 } else { step(-count) }
    }

    private func editPinyin(_ edit: (PinyinEngine) -> Void) {
        guard let pinyin else { return }
        let old = pinyin.rawInput.count
        edit(pinyin)
        step(pinyin.rawInput.count - old)
    }

    @discardableResult
    private func moveCursor(by steps: Int) -> Int {
        // 文末的 UIKit 通常给 nil 而不是 ""：光标前已知时，后面的 nil 就是没有字。
        let before = proxy?.contextBefore
        let known = steps < 0 ? before : proxy?.contextAfter ?? before.map { _ in "" }
        // R67 攒着没发的步宿主还没应用：系统值差这些，数能走几格时先补上。
        let reached = known.map { $0.count + (steps < 0 ? cursorSendMoved : -cursorSendMoved) }
        let count = min(abs(steps), max(0, reached ?? abs(steps)))
        // 按住字球或顶着边界拖动不算编辑，不清空撤销。
        guard count > 0 else { return 0 }
        let moved = steps < 0 ? -count : count
        shiftCursor(by: steps, counting: moved)
        return moved
    }

    private func shiftCursor(by steps: Int, counting moved: Int) {
        clearUndo()
        forgetTypingContext()
        digitMark = nil
        step(moved)
        // R67.1 键盘扩展里拖动（字球、长按空格）走出的格合并发送；其余（试打页、成对符号后退一格）立即发。
        if isSteppingCursor, host == .keyboardExtension { accumulateCursorSend(steps, moved: moved) }
        else { sendCursorMove(steps) }
        if steps < 0, (cursorTrail?.before ?? proxy?.contextBefore) == "" { column = 0 }
    }

    private func sendCursorMove(_ steps: Int) {
        cursorSendMoved = 0
        proxy?.moveCursor(by: steps)
        scheduleCursorSettle()
    }

    /// R67.1 第一步立即发；之后 40 ms 内的步累加，到点或宿主提前回报时合成一次；没有新步就停表。
    private func accumulateCursorSend(_ steps: Int, moved: Int) {
        // R67.5 记录未知时反向：越界的步可能被宿主裁掉，先发出旧的，不让它们抵掉真实的步。
        if cursorSendPending != 0, (cursorSendPending < 0) != (steps < 0), cursorTrail?.before == nil {
            sendPendingCursor()
        }
        guard cursorSendCancel == nil else {
            cursorSendPending += steps
            cursorSendMoved += moved
            return
        }
        sendCursorMove(steps)
        restartCursorSendTimer()
    }

    private func restartCursorSendTimer() {
        cursorSendCancel?()
        cursorSendCancel = completionTicker(Self.cursorSendInterval) { [weak self] in self?.cursorSendTick() }
    }

    private func cursorSendTick() {
        guard cursorSendPending != 0 else { return discardCursorSend() }
        sendPendingCursor()
    }

    private func sendPendingCursor() {
        guard cursorSendPending != 0 else { return }
        let steps = cursorSendPending
        cursorSendPending = 0
        sendCursorMove(steps)
    }

    /// R67.3 抬手与任何编辑之前：立即发出未发的并停表。
    private func flushCursorSend() {
        sendPendingCursor()
        discardCursorSend()
    }

    /// 换输入框、收起键盘、重新接入宿主：未发的步作废。
    private func discardCursorSend() {
        cursorSendCancel?()
        cursorSendCancel = nil
        cursorSendPending = 0
        cursorSendMoved = 0
    }

    // MARK: - 候选

    private func refreshCandidates() {
        KeyboardPerfTrace.shared.measure(.candidatesRefresh) { refreshCandidatesBody() }
        if host == .inAppDemo, !isReplaying, proxy?.isSecureTextEntry != true, !settings.ballHintSeen,
           !(proxy?.contextBefore?.isEmpty ?? true), container?.candidateBar.showBallHint() == true {
            settings.ballHintSeen = true
            switchHintExpiry = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { [weak self] _ in
                self?.hideSwitchHint()
            }
        }
    }

    private func refreshCandidatesBody() {
        syncAutoShift()
        showPage()
        let context = proxy?.contextBefore
        if let context { lastKnownContext = context }
        // 一次操作只在这里移动一次字球；试打页跟着纸面上的光标走。
        if host == .keyboardExtension {
            container?.keyboardView.followCaret(CGFloat(column) / 18, animated: true)
        }
        var composition = pinyin?.state ?? .init()
        if !held.isEmpty { composition.preedit = heldText }
        pinyinShown = mixed(composition)
        container?.setPinyin(preedit: composition.preedit, candidates: pinyinShown.map(\.word))
        showReadings()
        container?.candidateBar.isUnavailable = language == .chinese && pinyin == nil && !isLoadingPinyin && !pinyinDeferred
        if isChinese, engine.page == .letters || !composition.preedit.isEmpty {
            predictionTask?.cancel()
            lastNumeric = nil
            // R44 没在打拼音时给后续词；不记录，也不经 librime。
            let next = composition.preedit.isEmpty && !isEnglishField && proxy?.isSecureTextEntry != true
                ? context.flatMap { pinyin?.nextTable?.nextWords(after: $0) } ?? [] : []
            candidateContextSnapshot = next.isEmpty ? nil : context
            offer(next)
            return
        }
        let numeric = lastKeyboardType?.prefersNumbers == true
        guard lastNumeric != numeric || candidatePage != engine.page || candidateContextSnapshot != context else { return }
        candidatePage = engine.page
        predictionTask?.cancel()
        lastNumeric = numeric
        candidateContextSnapshot = context
        candidateItems = []
        let current = CandidateEngine.currentWord(in: context)
        // 网址/邮箱框：没在打单词时给快捷输入，不给开头词和下一词。
        if let context, let shortcuts = lastKeyboardType?.addressShortcuts,
           engine.page != .letters || current == nil || context.hasSuffix(".com") {
            offer(shortcuts)
            return
        }
        if engine.page != .letters, !numeric, context != nil {
            offer(language == .chinese ? ["“”", "《》", "（）"] : ["“”", "—", "…"])
            return
        }
        if !numeric, let context, context.isEmpty || context.last?.isNewline == true {
            offer(["I’m", "I", "The"], suffix: " ")
            return
        }
        container?.candidateBar.setItems(candidateItems, currentWord: current)
        guard !numeric, let context, !context.isEmpty else { return }
        let nearbyKeys = nearbyKeys, after = proxy?.contextAfter, correcting = correctionAllowed
        let kept = settings.keptWords
        let worker = predictions
        let sharedCandidates = candidates
        predictionTask = Task { @MainActor [weak self] in
            let found = await worker.lookup(context, after: after, correcting: correcting,
                                            nearbyKeys: nearbyKeys, keeping: kept, using: sharedCandidates)
            guard !Task.isCancelled, let self, self.candidateContextSnapshot == context else { return }
            self.candidateItems = found.items
            self.container?.candidateBar.setItems(found.items, currentWord: current, strong: found.strong)
        }
    }

    /// R69.3 左列：九宫格组词时是当前音节的读法，其余是标点；列表没变视图自己不动。
    private func showReadings() {
        container?.setReadings(nineKeyActive && pinyin?.isComposing == true ? pinyin?.readings ?? [] : [])
    }

    /// 只给候选栏符号快捷项用：一次上屏，成对时光标停在中间，不留撤销。
    private func insertSymbolShortcut(_ text: String) {
        guard proxy != nil else { return }
        stopCompletion()
        spaceShortcut.reset()
        automaticBoundary = nil
        if !held.isEmpty || isLoadingPinyin { commitAsTyped() }
        settleDigitMark(before: text)
        if isChinese, let pinyin, pinyin.isComposing {
            let raw = pinyin.rawInput, letters = pinyin.letters, learned = englishFirst == nil
            let converted = commitFirst()
            commitConverted(converted, letters: letters, mark: text, learned: learned, raw: raw)
        } else {
            commitPinyin(text, typing: text)
        }
        clearUndo()
        if text.count == 2 {
            moveCursor(by: -1)
            textDidChange()
        }
    }

    /// 不经查询直接给出的一组。
    private func offer(_ words: [String], suffix: String = "") {
        candidateItems = words.map { CandidateItem(word: $0, deleteCount: 0, insertText: $0 + suffix) }
        container?.candidateBar.setItems(candidateItems, currentWord: nil)
    }

    /// 测试用：同步放置候选并记录快照，随后走正式 selectCandidate 路径。
    func placeCandidatesForTesting(_ items: [CandidateItem]) {
        candidateItems = items
        candidateContextSnapshot = proxy?.contextBefore
        candidatePage = engine.page
        container?.candidateBar.setItems(items, currentWord: proxy?.contextBefore.flatMap { CandidateEngine.currentWord(in: $0) })
    }

    /// 点选候选：先与生成候选时的上下文快照比对（D3：移光标/选区变化后旧候选失效），
    /// 不一致或宿主已不给上下文（选区激活等）时直接丢弃重算，避免误删选区或前文。
    /// 一致时只替换当前词前缀。
    public func selectCandidate(at index: Int) {
        KeyboardPerfTrace.shared.mark(.touch)
        guard let context = proxy?.contextBefore, context == candidateContextSnapshot else {
            refreshCandidates()
            return
        }
        let shortcuts = lastKeyboardType?.addressShortcuts
        if shortcuts == nil, engine.page != .letters, candidatePage == engine.page,
           candidateItems.indices.contains(index) {
            insertSymbolShortcut(candidateItems[index].word)
            return
        }
        let item: CandidateItem
        if index == -1, let word = CandidateEngine.currentWord(in: context) {
            item = CandidateItem(word: word, deleteCount: word.count, insertText: word)
        } else {
            guard candidateItems.indices.contains(index) else { return }
            item = candidateItems[index]
        }
        clearUndo()
        stopCompletion()
        spaceShortcut.reset()
        if item.deleteCount == 0 { settleDigitMark(before: item.insertText) }
        automaticBoundary = nil
        // R44.1 后续词整个上屏，接着联想：不加空格、不逐字演示、不给撤销。
        if isChinese, engine.page == .letters {
            commitPinyin(item.word, typing: item.word)
            return
        }
        let shared = item.sharedPrefixLength(in: context)
        addsSpaceAtEnd = shortcuts == nil && settings.automaticWordSpace &&
            proxy?.contextAfter?.first?.isWhitespace != true
        let suffix = (item.word + (addsSpaceAtEnd ? " " : "")).dropFirst(shared)
        willPerformKey?("")
        isEditingCandidate = true
        let removed = max(0, item.deleteCount - shared)
        deleteText(removed)
        if let before = proxy?.contextBefore, !suffix.isEmpty || shared < item.deleteCount {
            let original = String(context.suffix(item.deleteCount))
            undo = CandidateUndo(original: original, inserted: String(original.prefix(shared)),
                                 before: before, after: proxy?.contextAfter, document: proxy?.documentID)
        }
        // 点选候选始终立即直接写入完整后缀（主 App 试打页与键盘扩展一致），不再触发自动逐键重按动画。
        KeyboardPerfTrace.shared.measure(.candidateCommit) {
            if !suffix.isEmpty { insertText(String(suffix)) }
            updateUndo(appending: String(suffix))
            rememberAutomaticBoundary()
            isEditingCandidate = false
            refreshCandidates()
        }
        didPerformKey?()
    }

    // A new physical keystroke follows the accepted word. If the user moved the
    // cursor or switched documents, abandon the tail at the old insertion point.
    private func rememberAutomaticBoundary() {
        if addsSpaceAtEnd, let context = proxy?.contextBefore, context.last == " " {
            automaticBoundary = (context, proxy?.documentID)
        }
        addsSpaceAtEnd = false
    }

    func finishPendingCompletion() {
        stopCompletion()
    }

    private var undoMatches: Bool { undo.map(matches) ?? false }
    private func matches(_ undo: CandidateUndo) -> Bool {
        guard let proxy else { return false }
        return proxy.documentID == undo.document && proxy.contextBefore == undo.before &&
            proxy.contextAfter == undo.after &&
            // 粘贴的长文字：宿主往往只给末尾一段（多行时只给最后一行）。
            (undo.before.hasSuffix(undo.inserted) || undo.isPaste && (undo.before.isEmpty || undo.inserted.hasSuffix(undo.before)))
    }
    private func updateUndo(appending addition: String) {
        guard var change = undo, let before = proxy?.contextBefore else { clearUndo(); return }
        change.inserted += addition
        change.before = before
        undo = change
        guard undoMatches else { clearUndo(); return }
        let shown = change.original.replacingOccurrences(of: "\n", with: "⏎")
        let title = change.original.isEmpty ? String(localized: "撤销插入") : String(localized: "恢复 \(shown)")
        let short = change.original.isEmpty ? title : shown
        container?.showCandidateUndo(title, shown: short, arrow: true) { [weak self] in self?.restoreCandidate() }
        undoExpiry?.invalidate()
        undoExpiry = Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { [weak self] _ in
            let kept = self?.pendingCorrection
            self?.clearUndo()
            self?.pendingCorrection = kept
        }
    }
    private func clearUndo() {
        pendingCorrection = nil
        guard undo != nil || undoExpiry != nil else { return }
        undoExpiry?.invalidate()
        undoExpiry = nil
        undo = nil
        container?.showCandidateUndo(nil) {}
    }
    func restoreCandidate() {
        container?.keyboardView.endErase()
        guard let change = undo, matches(change) else { clearUndo(); return }
        restore(change)
    }
    /// R39 点地球键切了语言、候选栏又空着时，提示长按换输入法。只有键盘里的地球键能长按。
    private func offerSwitchHint() {
        guard settings.switchHintCount < 3, container?.keyboardView.onLanguageLongPress != nil,
              container?.candidateBar.showSwitchHint() == true else { return }
        settings.switchHintCount += 1
        switchHintExpiry = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in
            self?.hideSwitchHint()
        }
    }

    private func hideSwitchHint() {
        switchHintExpiry?.invalidate()
        switchHintExpiry = nil
        container?.candidateBar.hideSwitchHint()
    }

    @discardableResult
    private func recordDeleteTapForWordHint() -> Bool {
        guard !settings.wordDeleteHintSeen, !isReplaying, proxy?.isSecureTextEntry != true else { return false }
        let now = nowProvider()
        recentDeleteTaps = recentDeleteTaps.filter { now - $0 <= 4.0 }
        recentDeleteTaps.append(now)
        guard recentDeleteTaps.count >= 5 else { return false }
        guard container?.candidateBar.showHint(String(localized: "在 ⌫ 上左滑可按词删除")) == true else { return false }
        settings.wordDeleteHintSeen = true
        recentDeleteTaps.removeAll()
        switchHintExpiry?.invalidate()
        switchHintExpiry = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { [weak self] _ in
            self?.hideSwitchHint()
        }
        return true
    }

    @discardableResult
    func offerFullAccessHint() -> Bool {
        guard host == .keyboardExtension, settings.soundEnabled, fullAccessProvider?() == false,
              settings.fullAccessHintCount < 2,
              container?.candidateBar.showHint(String(localized: "开启完全访问以启用击键声")) == true else { return false }
        settings.fullAccessHintCount += 1
        switchHintExpiry?.invalidate()
        switchHintExpiry = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { [weak self] _ in
            self?.hideSwitchHint()
        }
        return true
    }

    private func restore(_ change: CandidateUndo) {
        dropCursorTrail()
        stopCompletion()
        clearUndo()
        digitMark = nil
        automaticBoundary = nil
        spaceShortcut.reset()
        if let made = change.pinyin {
            restoreComposition(change, made.neighbors, mark: made.mark, learned: made.learned, raw: made.raw)
            return
        }
        isEditingCandidate = true
        let shared = zip(change.inserted, change.original).prefix { $0 == $1 }.count
        let removed = change.inserted.dropFirst(shared).count
        let tail = change.original.dropFirst(shared)
        deleteText(removed)
        if !tail.isEmpty { insertText(String(tail)) }
        isEditingCandidate = false
        if change.isCorrection {
            rejectedCorrection = (String(change.before.dropLast(change.inserted.count)) + change.original, change.document)
            // R37 关掉“记住选过的词”或密码框里不记。
            if settings.learnsWords, proxy?.isSecureTextEntry != true { settings.keepWord(change.original) }
        }
        candidateContextSnapshot = nil
        refreshCandidates()
    }

    /// R43：删掉刚上屏的文字，拼音、候选和邻键记录回到组合里。raw：R69 交给引擎的原文，不是所示的字母。
    private func restoreComposition(_ change: CandidateUndo, _ neighbors: [Character?], mark: Int, learned: Bool,
                                    raw: String) {
        guard let pinyin, let proxy else { return }
        willPerformKey?("")
        isEditingCandidate = true
        for _ in change.inserted { proxy.deleteBackward() }
        // R34：拼音字母敲下时计过步，只退回标点的。
        step(-mark)
        if learned { pinyin.revertLearning() }
        pinyin.restore(raw)
        pinyinNeighbors = neighbors
        compositionStart = (proxy.contextBefore, proxy.documentID)
        lastCommit = ""
        isEditingCandidate = false
        didPerformKey?()
        refreshCandidates()
    }

    func stopCompletion() {
        addsSpaceAtEnd = false
        container?.keyboardView.cancelPlayback()
    }

    // MARK: - 音效

    /// 测试注入的播音闭包；nil 时交给 `soundBank`。
    var soundPlayer: ((String, Float) -> Void)?

    /// 单字符的键（字母、数字、标点）是打字；R69 九宫格的字母键 nine2…nine9 也算，不当功能键。
    private func isLetterKey(_ keyID: String) -> Bool {
        keyID.count == 1 || NineKey.digit(keyID).map { $0 > "1" } == true
    }

    private func playKeySound(_ keyID: String) {
        let gain: Float = isLetterKey(keyID) && !UIAccessibility.isReduceMotionEnabled ? 0.46 : 0.62
        playStrikeSound(keyID, gain: gain)
    }

    private func handleKeyContact(_ keyID: String) {
        dropCursorTrail()
        if keyID == FunctionKeyID.delete {
            resetDeleteRepeatHold()
            if !held.isEmpty { held.append(.deleteTouch) }
        }
        playKeySound(keyID)
        vibrateKey()
    }

    private func vibrateKey() {
        // 补打扣住的键时不再震：按下时震过了。
        guard settings.hapticsEnabled, !isReplaying else { return }
        if let hapticFeedback { hapticFeedback(); return }
        hapticGenerator.impactOccurred()
        hapticGenerator.prepare()
    }

    /// 按键音：仅当音效开启且（扩展场景）已获完全访问权限时播放。
    private func playStrikeSound(_ keyID: String, gain: Float) {
        guard audioActive, settings.soundEnabled else { return }
        if let fullAccessProvider, !fullAccessProvider() { return }
        // R69：nine2…nine9 同组内第二个字母，nine1 同隔音符，“重输”同退格。
        let keyID = Self.soundKey(keyID)
        if let soundPlayer { soundPlayer(keyID, gain); return }
        soundBank.play(keyID: keyID, gain: gain)
    }

    private static func soundKey(_ keyID: String) -> String {
        if let digit = NineKey.digit(keyID) {
            return digit == "1" ? "'" : NineKey.groups[digit].map { String($0.dropFirst().prefix(1)) } ?? keyID
        }
        // 样本表只有半角：全角标点借同一张折叠表。
        return keyID == FunctionKeyID.clear ? FunctionKeyID.delete : SelectricCharacterMap.fold(keyID)
    }

    /// 音效预启（键盘唤起、用户打开开关后调用）：
    /// 有权限且用户选择发声时启动引擎与预热；否则不启动并停止残余播放。
    func reloadSettings() {
        settings.reload()
        container?.applyAppearance(settings)
        configurePinyin()
        applyLanguage()
        soundPreflight()
        if settings.hapticsEnabled, hapticFeedback == nil { hapticGenerator.prepare() }
    }
    public func soundPreflight() {
        soundPrepareWork?.cancel()
        soundPrepareWork = nil
        audioActive = settings.soundEnabled && (fullAccessProvider?() ?? true)
        guard audioActive else {
            soundBank.stop()
            return
        }
        if host == .keyboardExtension {
            // 错峰 0.5s 预热音频引擎，避免与冷启动 UI 峰值叠加；若用户 0.5s 内按键，play() 会立刻 ensurePrepared()。
            let work = DispatchWorkItem { [weak self] in
                guard let self, !self.isDismissed, self.audioActive else { return }
                self.soundPrepareWork = nil
                self.soundBank.prepare()
            }
            soundPrepareWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
        } else {
            soundBank.prepare()
        }
    }

    /// 键盘收起：停止声音（计划要求收起后无循环声）。
    public func keyboardWillDisappear() {
        // R67.3 收起键盘：未发的步作废，计时器也不再发。
        isCursorDragging = false
        proxy?.endFloatingCursor()
        discardCursorSend()
        dropCursorTrail()
        container?.keyboardView.endErase()
        hideSwitchHint()
        recentDeleteTaps.removeAll()
        endWordDelete(commit: false)
        clipboardTimer?.invalidate()
        clipboardTimer = nil
        container?.setClipboard(visible: false)
        // R14：组词中的拼音只保存在内存，供一分钟内回到同一位置时恢复。
        var kept: (raw: String, held: [Held])?
        if isChinese, let pinyin, pinyin.isComposing {
            kept = (pinyin.rawInput, [])
        } else if !held.isEmpty, proxy?.isSecureTextEntry != true, proxy?.autocorrectionType != .no {
            kept = ("", held)
        }
        Self.savedComposition = kept.map {
            SavedComposition(raw: $0.raw, held: $0.held, before: proxy?.contextBefore,
                after: proxy?.contextAfter, document: proxy?.documentID, at: nowProvider(),
                clearedAt: settings.learnedWordsClearedAt)
        }
        isDismissed = true
        pinyinLoadWork?.cancel()
        pinyinLoadWork = nil
        soundPrepareWork?.cancel()
        soundPrepareWork = nil
        digitMark = nil
        held = []
        audioActive = false
        holdShift(false)
        clearUndo()
        container?.setExpanded(false)
        pinyin?.reset()
        pinyin?.close()
        showPage()
        container?.setPinyin(preedit: "", candidates: [])
        forgetTypingContext()
        predictionTask?.cancel()
        candidateItems = []
        candidateContextSnapshot = nil
        lastNumeric = nil
        resetDeleteRepeatHold()
        stopCompletion()
        container?.keyboardView.hideKeyPreviews()
        soundBank.stop()
        soundBank.releaseCache()
        _candidates?.shrinkMemory()
        container?.keyboardView.trimWheels()
        container?.keyboardView.releaseTravelFrames()
        container?.dismissSettingsPanel()
    }

    /// 内存告急：裁剪未用字球、回收键帽行程帧、释放音频 PCM 缓存与 SQLite 页缓存、关闭空闲 Rime 会话。
    public func handleMemoryWarning() {
        container?.keyboardView.trimWheels()
        container?.keyboardView.releaseTravelFrames()
        soundBank.releaseCache()
        _candidates?.shrinkMemory()
        pinyin?.shrinkMemory()
    }

    /// 键盘再次出现：满足 R14 条件时把原始字母重新输入引擎以恢复拼音和候选。
    public func keyboardWillAppear() {
        container?.keyboardView.isSecureField = proxy?.isSecureTextEntry == true
        KeyboardPerfTrace.shared.mark(.keyboardFocus)
        defer { KeyboardPerfTrace.shared.mark(.keyboardReady) }
        isDismissed = false
        if pinyinDeferred, language == .chinese {
            // 错峰 0.15s 启动 librime，避免与首帧渲染峰值重叠；若用户提前按键，handleKey 会立即触发并补打。
            pinyinLoadWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self, !self.isDismissed, self.pinyinDeferred, self.language == .chinese else { return }
                self.pinyinLoadWork = nil
                self.loadPinyin()
            }
            pinyinLoadWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
        }
        startClipboard()
        offerFullAccessHint()
        guard Self.savedComposition != nil else { return }
        attemptKeptCompositionRestore()
        // 扩展里宿主上下文有时在 viewWillAppear 之后才送达：在宽限期内补试几次。
        guard Self.savedComposition != nil, host == .keyboardExtension else { return }
        let stamp = Self.savedComposition?.at
        for delay in [0.05, 0.2, 0.5, 1.2] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, Self.savedComposition?.at == stamp else { return }
                self.attemptKeptCompositionRestore()
            }
        }
    }

    /// 键盘开着时每秒看一次 changeCount：别的进程改剪贴板不发通知。
    private func startClipboard() {
        guard host == .keyboardExtension else { return }
        purgeClipboard()
        updatePasteOffer()
        clipboardTimer?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.updatePasteOffer() }
        RunLoop.main.add(timer, forMode: .common)
        clipboardTimer = timer
    }

    private func attemptKeptCompositionRestore() {
        guard let saved = Self.savedComposition else { return }
        let now = nowProvider()
        let elapsed = now - saved.at
        guard elapsed >= 0, elapsed <= 60, settings.learnedWordsClearedAt == saved.clearedAt,
              isChinese, pinyin?.isComposing != true, held.isEmpty else {
            Self.savedComposition = nil
            return
        }
        // R69：九宫格打的数字出了九宫格就没有意义，丢弃；反过来全键盘的字母在九宫格里照打。
        let nineTyped = saved.held.isEmpty
            ? saved.raw.contains { ("2"..."9").contains($0) }
            : saved.held.contains { if case .key(_, let id, _) = $0 { return NineKey.digit(id) != nil } else { return false } }
        if nineTyped && !nineKeyActive {
            Self.savedComposition = nil
            return
        }
        // 保存的是拼音而引擎还没好：先留着，加载完再来。扣住的键可以直接接着扣。
        guard pinyin != nil || !saved.held.isEmpty else { return }
        guard let before = proxy?.contextBefore else {
            // viewWillAppear 时上下文尚未送达：先等一等，宽限过后仍无上下文则丢弃。
            var waiting = saved
            if waiting.contextWaitSince == nil { waiting.contextWaitSince = now }
            if now - (waiting.contextWaitSince ?? now) > 2.0 { Self.savedComposition = nil }
            else { Self.savedComposition = waiting }
            return
        }
        let after = proxy?.contextAfter
        guard before == saved.before, after == saved.after else {
            Self.savedComposition = nil
            return
        }
        if let savedID = saved.document, let currentID = proxy?.documentID, savedID == currentID {
            // documentIdentifier 与光标前后文字都未变。
        } else {
            // 标识符不同或任一侧为 nil 时，还要求周围文字非空（排除两个空输入框混淆）。
            guard !before.isEmpty || !(after ?? "").isEmpty else {
                Self.savedComposition = nil
                return
            }
        }
        Self.savedComposition = nil
        if saved.held.isEmpty {
            pinyinNeighbors = []  // 恢复的拼音没有落点
            for character in saved.raw { editPinyin { $0.type(character) } }
            compositionStart = (proxy?.contextBefore, proxy?.documentID)
        } else if pinyin == nil {
            held = saved.held
            heldStart = (proxy?.contextBefore, proxy?.documentID)
        } else {
            replay(saved.held, asTyped: false)
        }
        container?.setExpanded(false)
        refreshCandidates()
    }

    static func clearProcessSavedCompositionForTesting() { Self.savedComposition = nil }

    // MARK: - 设置面板

    private func toggleSettingsPanel() {
        guard let container else { return }
        container.keyboardView.endErase()
        if container.isSettingsPanelVisible {
            container.setSettingsPanel(visible: false)
            return
        }
        finishPendingCompletion()
        updateSettingsPanelCaption(container)
    }

    private func updateSettingsPanelCaption(_ container: TypistKeyboardContainerView) {
        let fullAccess: Bool? = (host == .keyboardExtension) ? (fullAccessProvider?() ?? false) : nil
        container.setSettingsPanel(visible: true, isShared: settings.isShared, fullAccess: fullAccess)
    }

    /// 设置面板开关回调。
    public func setSoundEnabled(_ enabled: Bool) {
        _ = settings.setSoundEnabled(enabled)
        container?.applyAppearance(settings)
        // 开 → 立即预启（有权限时）；关 → 停止残余播放。
        soundPreflight()
        // 刷新面板文案（共享状态/权限说明可能变化）。
        if let container, container.isSettingsPanelVisible {
            updateSettingsPanelCaption(container)
        }
    }
}
