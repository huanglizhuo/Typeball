import UIKit

private actor PredictionWorker {
    private lazy var engine = CandidateEngine()

    func lookup(_ context: String, nearbyKeys: [Int: String]) -> [CandidateItem] {
        guard !Task.isCancelled else { return [] }
        return engine.candidates(contextBefore: context, nearbyKeys: nearbyKeys)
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
    public lazy var candidates = CandidateEngine()
    private let predictions = PredictionWorker()
    private var predictionTask: Task<Void, Never>?
    var willPerformKey: ((String) -> Void)?
    var didPerformKey: (() -> Void)?
    private var lastNumeric: Bool?
    private var candidatePage: KeyboardPage?
    public private(set) var settings: KeyboardSettings

    /// 音效引擎（KeyboardAudio 交付，按约定接口使用）。
    private let soundBank: KeyboardSoundBank
    private var audioActive = false
    private var spaceShortcut = SpaceShortcut()
    private var lastKeyboardType: UIKeyboardType?
    private weak var container: TypistKeyboardContainerView?
    /// 强持有：TextBuffer/TextViewProxy/DocumentProxy 都是轻量适配器，
    /// 生命周期随控制器（DocumentProxy 内部弱引用扩展控制器，无环）。
    private var proxy: TypistTextProxy?

    /// 扩展传入 { hasFullAccess }；nil 或 App 场景视为不限制。
    public var fullAccessProvider: (() -> Bool)?

    private var completionTimer: Timer?
    private var pendingText: Substring = ""
    private var addsSpaceAtEnd = false
    private var automaticBoundary: (context: String, document: UUID?)?
    private var expectedContext: String?
    private var expectedDocument: UUID?
    private var isEditingCandidate = false

    private struct CandidateUndo {
        var original: String
        var inserted: String
        var before: String
        var after: String?
        var document: UUID?
    }
    private var undo: CandidateUndo?
    private var undoExpiry: Timer?
    private var lettersTyped = 0
    private var contact: (key: String, neighbor: String?)?
    private var wordContacts: [Int: String] = [:]
    private var contactContext: String?
    private var contactDocument: UUID?
    private(set) var candidateItems: [CandidateItem] = []
    private let makePinyin: () -> PinyinEngine?
    private var pinyin: PinyinEngine?
    /// 只对当前输入框生效的语言；nil 时用设置里的选择。
    private var fieldLanguage: InputLanguage?
    private var compositionStart: (context: String?, document: UUID?)?
    private var lastCommit = ""
    private var lastPinyinDeleteRepeat: TimeInterval = 0
    /// 语言变化（键盘扩展据此更新 primaryLanguage）。
    var onLanguageChanged: ((InputLanguage) -> Void)?
    /// 候选生成时的上下文快照；点选时再次比对，防止误删选区/前文。
    private var candidateContextSnapshot: String?

    /// 设置与引擎只在测试时换掉：librime 每个进程只能初始化一个用户目录。
    init(host: Host = .inAppDemo, settings: KeyboardSettings = KeyboardSettings(),
         pinyin: @escaping () -> PinyinEngine? = { PinyinEngine.shared }) {
        self.host = host
        self.settings = settings
        makePinyin = pinyin
        self.pinyin = pinyin()
        self.soundBank = KeyboardSoundBank(sampleDirectory: settings.skin.soundDirectory)
        super.init()
    }

    /// 连接容器视图与文本代理（可多次调用，例如扩展重新聚焦）。
    public func attach(container: TypistKeyboardContainerView, proxy: TypistTextProxy) {
        stopCompletion()
        lastNumeric = nil
        self.container = container
        self.proxy = proxy

        container.keyboardView.confirmsAtImpact = host == .inAppDemo
        container.onAutoSpace = { [weak self] in self?.settings.automaticWordSpace = $0 }
        container.onMode = { [weak self] in self?.settings.animatesCompletions = $0 }
        container.keyboardView.onManualTouch = { [weak self] in self?.finishPendingCompletion() }
        clearUndo()
        container.keyboardView.onLetterContact = { [weak self] in self?.contact = ($0, $1) }
        container.keyboardView.onCursorMode = { [weak self] active in
            guard let self else { return }
            if active {
                clearUndo()
                automaticBoundary = nil
                spaceShortcut.reset()
                contactContext = nil
            }
            self.container?.showCursorMode(active)
        }
        container.keyboardView.onCursorStep = { [weak self] steps in
            self?.proxy?.moveCursor(by: steps)
            self?.textDidChange()
        }
        container.onKey = { [weak self] keyID in self?.handleKey(keyID) }
        container.keyboardView.onShiftHold = { [weak self] in self?.holdShift($0, slidToLetter: $1) }
        container.onStrike = { [weak self] keyID in
            let gain: Float = keyID.count == 1 && !UIAccessibility.isReduceMotionEnabled ? 0.46 : 0.62
            self?.playStrikeSound(keyID, gain: gain)
        }
        container.keyboardView.onMechanism = { [weak self] sound in
            self?.playStrikeSound(sound.sample, gain: sound.gain)
        }
        container.onDeleteRepeat = { [weak self] in self?.handleDeleteRepeat() }
        container.onCandidateSelected = { [weak self] index in self?.selectCandidate(at: index) }
        container.onPinyinCandidate = { [weak self] index in
            guard let self, let text = self.pinyin?.select(index) else { self?.refreshCandidates(); return }
            self.commitPinyin(text)
        }
        container.onLanguage = { [weak self] in
            // 设置面板改的是长期选择，不只是当前输入框。
            self?.fieldLanguage = nil
            self?.setLanguage($0)
        }
        container.onLoadMore = { [weak self] in self?.loadMoreCandidates() }
        container.onRetryPinyin = { [weak self] in self?.retryPinyin() }
        container.onLearnsWords = { [weak self] in
            self?.settings.learnsWords = $0
            self?.reloadSettings()
        }
        container.onFuzzy = { [weak self] in
            self?.settings.fuzzyPinyin = $0
            self?.reloadSettings()
        }
        container.onClearWords = { [weak self] in self?.clearLearnedWords() == true }
        container.onSettingsTap = { [weak self] in self?.toggleSettingsPanel() }
        container.onTheme = { [weak self] theme in
            guard let self else { return }
            self.settings.theme = theme
            self.reloadSettings()
            NotificationCenter.default.post(name: .keyboardAppearanceChanged, object: nil)
        }
        container.onSound = { [weak self] enabled in
            self?.setSoundEnabled(enabled)
        }
        container.setRows(engine.rows())
        container.setShiftState(engine.shift)
        synchronizeField()
        refreshCandidates()
        reloadSettings()
    }

    // MARK: - 键事件

    /// MechanicalKeyboardView 抬起提交（onKey）。
    public func handleKey(_ keyID: String) {
        if keyID == FunctionKeyID.language {
            setLanguage(language == .chinese ? .english : .chinese)
            return
        }
        finishPendingCompletion()
        clearUndo()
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

        let event = engine.handleKey(keyID)
        if event.insertedText?.first?.isLetter == true { lettersTyped += 1 }
        if isChinese, handlePinyin(event, keyID: keyID) {
            if event.shiftChanged { container?.setShiftState(engine.shift) }
            return
        }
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
                    proxy.deleteBackward()
                }
            }
        }
        let period: Bool
        if keyID == FunctionKeyID.space, !isChinese {
            period = spaceShortcut.shouldInsertPeriod(before: proxy?.contextBefore, at: KeyboardInputEngine.currentTime(), type: proxy?.keyboardType ?? .default)
        } else {
            spaceShortcut.reset()
            period = false
        }
        if event.deleteCount > 0 || period {
            proxy?.deleteBackward()
        }
        if let text = event.insertedText {
            proxy?.insertText(period ? ". " : text)
        }
        if keyID == FunctionKeyID.delete && event.deleteCount > 0 {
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
            container?.setRows(engine.rows())
            container?.setShiftState(engine.shift)
        }
        if event.openSettings {
            toggleSettingsPanel()
        }
        refreshCandidates()
    }

    private func holdShift(_ held: Bool, slidToLetter: Bool = false) {
        guard engine.holdShift(held, slidToLetter: slidToLetter) else { return }
        container?.setRows(engine.rows())
        container?.setShiftState(engine.shift)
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
        if engine.setAutoCapitalize(wanted, at: position) { container?.setShiftState(engine.shift) }
    }

    /// 数字/符号页打完空格回字母页；数字类输入框除外。
    private func returnToLetters() {
        guard engine.page != .letters, proxy?.keyboardType.prefersNumbers != true else { return }
        _ = engine.handleKey(FunctionKeyID.letters)
        container?.setRows(engine.rows())
        container?.setShiftState(engine.shift)
        refreshCandidates()
    }

    // MARK: - 中文

    private var language: InputLanguage { fieldLanguage ?? settings.language }
    private var isChinese: Bool { language == .chinese && pinyin != nil }

    /// 切换语言：未完成的拼音按字母上屏。网址等强制英文的输入框里只改当前输入框。
    private func setLanguage(_ new: InputLanguage) {
        finishPendingCompletion()
        clearUndo()
        if let pinyin, pinyin.isComposing { commitPinyin(pinyin.rawInput) }
        if fieldLanguage != nil { fieldLanguage = new } else { settings.language = new }
        automaticBoundary = nil
        spaceShortcut.reset()
        applyLanguage()
    }

    private func applyLanguage() {
        if !isChinese { pinyin?.reset() }
        container?.setLanguage(language)
        onLanguageChanged?(language)
        lastNumeric = nil
        refreshCandidates()
    }

    /// 拼音组合优先处理按键；返回 false 时走与英文相同的直接输入。
    private func handlePinyin(_ event: InputEvent, keyID: String) -> Bool {
        guard let pinyin else { return false }
        let composing = pinyin.isComposing
        if composing, event.deleteCount > 0 {
            pinyin.deleteBackward()
            refreshCandidates()
            return true
        }
        guard let text = event.insertedText, let character = text.first else { return false }
        if character.isASCII, character.isLetter || (composing && character == "'"),
           composing || character.isLowercase {
            if !composing { compositionStart = (proxy?.contextBefore, proxy?.documentID) }
            pinyin.type(Character(character.lowercased()))
            refreshCandidates()
            return true
        }
        if composing {
            switch keyID {
            case FunctionKeyID.space: commitPinyin(pinyin.commitFirst())
            case FunctionKeyID.return: commitPinyin(pinyin.rawInput)
            default:
                let converted = pinyin.commitFirst()
                commitPinyin(converted + ChinesePunctuation.convert(text, after: converted))
            }
            return true
        }
        let punctuation = ChinesePunctuation.convert(text, after: proxy?.contextBefore)
        guard punctuation != text else { return false }
        commitPinyin(punctuation)
        return true
    }

    private func loadMoreCandidates() {
        guard let pinyin, pinyin.state.hasMore else { return }
        pinyin.loadMore()
        refreshCandidates()
    }

    private func retryPinyin() {
        guard pinyin == nil, let engine = makePinyin() else { return }
        pinyin = engine
        reloadSettings()
    }

    /// 让引擎跟上设置。切换方案会丢掉组合，所以先把拼音按字母上屏。
    private func configurePinyin() {
        guard let pinyin else { return }
        let learns = settings.learnsWords, fuzzy = settings.fuzzyPinyin
        if pinyin.isComposing, learns != pinyin.learns || fuzzy != pinyin.fuzzy { commitPinyin(pinyin.rawInput) }
        pinyin.configure(learns: learns, fuzzy: fuzzy)
        // App 与键盘各有一份词典：App 里清除过的，键盘在这里跟着清。
        if host == .keyboardExtension { settings.applyPendingClear { pinyin.clearLearnedWords() } }
    }

    private func clearLearnedWords() -> Bool {
        retryPinyin()
        guard let pinyin else { return false }
        if pinyin.isComposing { commitPinyin(pinyin.rawInput) }
        let cleared = pinyin.clearLearnedWords()
        if cleared { settings.recordLearnedWordsClear(writable: fullAccessProvider?() ?? true) }
        refreshCandidates()
        return cleared
    }

    private func commitPinyin(_ text: String) {
        pinyin?.reset()
        willPerformKey?("")
        isEditingCandidate = true
        proxy?.insertText(text)
        isEditingCandidate = false
        didPerformKey?()
        lastCommit = text
        refreshCandidates()
    }

    /// 光标移动或换了输入框就放弃组合。宿主可能稍后才报告上一次上屏的文字，那不算移动。
    private func discardMovedComposition() {
        guard let pinyin, pinyin.isComposing, let start = compositionStart else { return }
        let context = proxy?.contextBefore
        let anchored = proxy?.documentID == start.document &&
            (context == start.context || (!lastCommit.isEmpty && context?.hasSuffix(lastCommit) == true))
        if !anchored { pinyin.reset() }
    }

    /// MechanicalKeyboardView 长按退格连删（onDeleteRepeat）。
    public func handleDeleteRepeat() {
        clearUndo()
        let now = KeyboardInputEngine.currentTime()
        if let pinyin, pinyin.isComposing {
            pinyin.deleteBackward()
            lastPinyinDeleteRepeat = now
            refreshCandidates()
            return
        }
        // 同一次长按删完拼音后停住，不接着删正文。
        if now - lastPinyinDeleteRepeat < 0.3 { lastPinyinDeleteRepeat = now; return }
        if engine.handleDeleteRepeat() > 0 {
            willPerformKey?(FunctionKeyID.delete)
            defer { didPerformKey?() }
            proxy?.deleteBackward()
            container?.keyboardView.backspace(context: proxy?.contextBefore)
            refreshCandidates()
        }
    }

    /// 宿主文本变化（textDidChange、光标移动）→ 旧候选失效，按新上下文重算。
    func synchronizeField(force: Bool = false) {
        let type = proxy?.keyboardType ?? .default
        guard force || type != lastKeyboardType else { return }
        automaticBoundary = nil
        lastKeyboardType = type
        fieldLanguage = type.prefersNumbers || [.URL, .emailAddress, .asciiCapable, .asciiCapableNumberPad].contains(type)
            ? .english : nil
        applyLanguage()
        spaceShortcut.reset()
        engine.reset()
        if type.prefersNumbers { _ = engine.handleKey(FunctionKeyID.numbers) }
        container?.setRows(engine.rows())
        container?.setShiftState(engine.shift)
        syncAutoShift()
    }
    public func textDidChange() {
        guard !isEditingCandidate else { return }
        if undo != nil && !undoMatches { clearUndo() }
        if let boundary = automaticBoundary,
           proxy?.contextBefore != boundary.context || proxy?.documentID != boundary.document { automaticBoundary = nil }
        if !pendingText.isEmpty && !completionContextMatches { stopCompletion() }
        synchronizeField()
        discardMovedComposition()
        refreshCandidates()
    }

    // MARK: - 候选

    private func refreshCandidates() {
        syncAutoShift()
        let context = proxy?.contextBefore
        if host == .keyboardExtension, let context {
            // A keyboard extension receives text, not the host's caret rectangle.
            let column = context.reversed().prefix(while: { !$0.isNewline }).count
            container?.keyboardView.followCaret(CGFloat(column % 19) / 18, animated: true)
        }
        let composition = pinyin?.state ?? .init()
        container?.setPinyin(preedit: composition.preedit, candidates: composition.candidates)
        container?.setPinyinUnavailable(language == .chinese && pinyin == nil)
        if isChinese, engine.page == .letters || !composition.preedit.isEmpty {
            predictionTask?.cancel()
            candidateItems = []
            candidateContextSnapshot = nil
            lastNumeric = nil
            container?.setCandidateItems([], currentWord: nil)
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
            candidateItems = shortcuts.map { CandidateItem(word: $0, deleteCount: 0, insertText: $0) }
            container?.setCandidateItems(candidateItems, currentWord: nil)
            return
        }
        if engine.page != .letters, !numeric, context != nil {
            let shortcuts = engine.page == .numbers ? ["!", "?", "&"] : ["!", "?", "·"]
            candidateItems = shortcuts.map { CandidateItem(word: $0, deleteCount: 0, insertText: $0) }
            container?.setCandidateItems(candidateItems, currentWord: nil)
            return
        }
        if !numeric, let context, context.isEmpty || context.last?.isNewline == true {
            candidateItems = ["I’m", "I", "The"].map { CandidateItem(word: $0, deleteCount: 0, insertText: $0 + " ") }
            container?.setCandidateItems(candidateItems, currentWord: nil)
            return
        }
        container?.setCandidateItems(candidateItems, currentWord: current)
        guard !numeric, let context, !context.isEmpty else { return }
        let nearbyKeys = context == contactContext && proxy?.documentID == contactDocument ? wordContacts : [:]
        let worker = predictions
        predictionTask = Task { @MainActor [weak self] in
            let items = await worker.lookup(context, nearbyKeys: nearbyKeys)
            guard !Task.isCancelled, let self, self.candidateContextSnapshot == context else { return }
            self.candidateItems = items
            self.container?.setCandidateItems(items, currentWord: current)
        }
    }

    /// 点选候选：先与生成候选时的上下文快照比对（D3：移光标/选区变化后旧候选失效），
    /// 不一致或宿主已不给上下文（选区激活等）时直接丢弃重算，避免误删选区或前文。
    /// 一致时只替换当前词前缀。
    public func selectCandidate(at index: Int) {

        guard let context = proxy?.contextBefore, context == candidateContextSnapshot else {
            refreshCandidates()
            return
        }
        let shortcuts = lastKeyboardType?.addressShortcuts
        if shortcuts == nil, engine.page != .letters, candidatePage == engine.page,
           candidateItems.indices.contains(index) {
            let key = candidateItems[index].word
            container?.keyboardView.animateKey(key) {}
            handleKey(key)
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
        let shared = item.sharedPrefixLength(in: context)
        automaticBoundary = nil
        addsSpaceAtEnd = shortcuts == nil && settings.automaticWordSpace &&
            proxy?.contextAfter?.first?.isWhitespace != true
        let suffix = (item.word + (addsSpaceAtEnd ? " " : "")).dropFirst(shared)
        isEditingCandidate = true
        for _ in shared..<item.deleteCount { proxy?.deleteBackward() }
        if let before = proxy?.contextBefore, !suffix.isEmpty || shared < item.deleteCount {
            let original = String(context.suffix(item.deleteCount))
            undo = CandidateUndo(original: original, inserted: String(original.prefix(shared)),
                                 before: before, after: proxy?.contextAfter, document: proxy?.documentID)
        }
        // 快捷输入原样一次插入（".com" 没有对应的键可演示）。
        let isShortcut = item.deleteCount == 0 && shortcuts?.contains(item.word) == true
        if !settings.animatesCompletions || suffix.isEmpty || isShortcut {
            if !suffix.isEmpty { proxy?.insertText(String(suffix)) }
            updateUndo(appending: String(suffix))
            rememberAutomaticBoundary()
            isEditingCandidate = false
            refreshCandidates()
            return
        }
        if engine.page != .letters {
            _ = engine.handleKey(FunctionKeyID.letters)
            container?.setRows(engine.rows())
            container?.setShiftState(engine.shift)
        }
        expectedContext = proxy?.contextBefore
        expectedDocument = proxy?.documentID
        pendingText = suffix
        isEditingCandidate = false
        typeNextCharacter()
        if !pendingText.isEmpty {
            let timer = Timer(timeInterval: 0.115, repeats: true) { [weak self] _ in self?.typeNextCharacter() }
            // Timer(timeInterval:) has an immediate first fire date.
            timer.fireDate = Date(timeIntervalSinceNow: timer.timeInterval)
            completionTimer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private var completionContextMatches: Bool {
        guard let expectedContext, let proxy else { return false }
        return proxy.contextBefore == expectedContext && proxy.documentID == expectedDocument
    }

    private func typeNextCharacter() {
        guard completionContextMatches, !pendingText.isEmpty else { stopCompletion(); return }
        if host == .inAppDemo, let ch = pendingText.first, let keyboard = container?.keyboardView {
            keyboard.animateKey(ch == " " ? "space" : ch.lowercased(), speed: 1.4) { [weak self] in
                guard let self, self.completionContextMatches, self.pendingText.first == ch else { return }
                self.insertNextCharacter(animate: false)
            }
        } else {
            insertNextCharacter(animate: true)
        }
    }
    private func insertNextCharacter(animate: Bool) {
        let character = pendingText.removeFirst()
        isEditingCandidate = true
        proxy?.insertText(String(character))
        updateUndo(appending: String(character))
        expectedContext = proxy?.contextBefore
        isEditingCandidate = false
        if animate { container?.keyboardView.animateCompletionCharacter(character) }
        if pendingText.isEmpty { rememberAutomaticBoundary(); completionTimer?.invalidate(); completionTimer = nil }
        refreshCandidates()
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
        if !pendingText.isEmpty && completionContextMatches {
            let text = String(pendingText)
            let withSpace = addsSpaceAtEnd
            stopCompletion()
            isEditingCandidate = true
            proxy?.insertText(text)
            updateUndo(appending: text)
            isEditingCandidate = false
            addsSpaceAtEnd = withSpace
            rememberAutomaticBoundary()
            refreshCandidates()
        } else { stopCompletion() }
    }

    private var undoMatches: Bool {
        guard let undo, let proxy else { return false }
        return proxy.documentID == undo.document && proxy.contextBefore == undo.before &&
            proxy.contextAfter == undo.after && undo.before.hasSuffix(undo.inserted)
    }
    private func updateUndo(appending addition: String) {
        guard var change = undo, let before = proxy?.contextBefore else { clearUndo(); return }
        change.inserted += addition
        change.before = before
        undo = change
        guard undoMatches else { clearUndo(); return }
        let title = change.original.isEmpty ? "撤销插入" : "恢复 " + change.original
        container?.showCandidateUndo(title) { [weak self] in self?.restoreCandidate() }
        undoExpiry?.invalidate()
        undoExpiry = Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { [weak self] _ in self?.clearUndo() }
    }
    private func clearUndo() {
        guard undo != nil || undoExpiry != nil else { return }
        undoExpiry?.invalidate()
        undoExpiry = nil
        undo = nil
        container?.showCandidateUndo(nil) {}
    }
    func restoreCandidate() {
        guard undoMatches, let change = undo else { clearUndo(); return }
        stopCompletion()
        clearUndo()
        automaticBoundary = nil
        spaceShortcut.reset()
        isEditingCandidate = true
        let shared = zip(change.inserted, change.original).prefix { $0 == $1 }.count
        for _ in change.inserted.dropFirst(shared) { proxy?.deleteBackward() }
        let tail = change.original.dropFirst(shared)
        if !tail.isEmpty { proxy?.insertText(String(tail)) }
        isEditingCandidate = false
        candidateContextSnapshot = nil
        refreshCandidates()
    }

    func stopCompletion() {
        completionTimer?.invalidate()
        completionTimer = nil
        pendingText = ""
        addsSpaceAtEnd = false
        expectedContext = nil
        expectedDocument = nil
        container?.keyboardView.cancelPlayback()
    }

    /// 当前候选（测试与调试用）。
    public var currentCandidates: [CandidateItem] { candidateItems }

    // MARK: - 音效

    /// 触底音效：仅当音效开启且（扩展场景）已获完全访问权限时播放。
    private func playStrikeSound(_ keyID: String, gain: Float) {
        guard audioActive, settings.soundEnabled else { return }
        if let fullAccessProvider, !fullAccessProvider() { return }
        soundBank.play(keyID: keyID, gain: gain)
    }

    /// 音效预启（键盘唤起、用户打开开关后调用）：
    /// 有权限且用户选择发声时启动引擎与预热；否则不启动并停止残余播放。
    func reloadSettings() {
        settings.reload()
        container?.applyAppearance(settings)
        configurePinyin()
        applyLanguage()
        soundPreflight()
    }
    public func soundPreflight() {
        audioActive = settings.soundEnabled && (fullAccessProvider?() ?? true)
        if audioActive {
            soundBank.prepare()
        } else {
            soundBank.stop()
        }
    }

    /// 键盘收起：停止声音（计划要求收起后无循环声）。
    public func keyboardWillDisappear() {
        audioActive = false
        holdShift(false)
        clearUndo()
        pinyin?.reset()
        container?.setPinyin(preedit: "", candidates: [])
        contactContext = nil
        automaticBoundary = nil
        predictionTask?.cancel()
        candidateItems = []
        candidateContextSnapshot = nil
        lastNumeric = nil
        spaceShortcut.reset()
        stopCompletion()
        soundBank.stop()
        container?.dismissSettingsPanel()
    }

    // MARK: - 设置面板

    private func toggleSettingsPanel() {
        guard let container else { return }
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
