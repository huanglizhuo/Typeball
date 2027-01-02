package com.clothpath.typeball.host

import android.animation.ValueAnimator
import android.app.AlertDialog
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.drawable.PaintDrawable
import android.icu.text.BreakIterator
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.text.InputFilter
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.accessibility.AccessibilityManager
import android.view.inputmethod.InputMethodManager
import android.widget.ListPopupWindow
import android.widget.TextView
import androidx.core.content.FileProvider
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import com.clothpath.typeball.R
import com.clothpath.typeball.audio.KeyboardSoundBank
import com.clothpath.typeball.core.FieldIdentity
import com.clothpath.typeball.core.FunctionKeyID
import com.clothpath.typeball.core.KeyboardLayout
import com.clothpath.typeball.core.KeyboardPage
import com.clothpath.typeball.core.ShiftState
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.core.ReplayTarget
import com.clothpath.typeball.core.replayTarget
import com.clothpath.typeball.core.TypingSession
import com.clothpath.typeball.core.TypistTextProxy
import com.clothpath.typeball.core.dropLastGraphemes
import com.clothpath.typeball.core.graphemes
import com.clothpath.typeball.data.Engines
import com.clothpath.typeball.data.KeyboardSettings
import com.clothpath.typeball.data.MainScheduler
import com.clothpath.typeball.ime.KeyboardFrame
import com.clothpath.typeball.keyboard.TypistKeyboardContainerView
import com.clothpath.typeball.keyboard.reduceMotion
import java.io.File
import java.io.IOException
import kotlin.concurrent.thread
import kotlin.math.max

/**
 * 试打页：工作台纸面 + 与扩展同一套键盘（候选栏 + 机械键阵 + 音效）。
 * The keyboard is part of the page; the editor opens the system IME only on request.
 */
class TrialActivity : WorkbenchActivity() {
    internal lateinit var editor: TrialTextView
    internal lateinit var paper: TrialPaperView
    internal lateinit var container: TypistKeyboardContainerView
    internal lateinit var toolbar: TrialToolbar
    internal lateinit var undoClearButton: TextView
    private lateinit var keyboard: KeyboardFrame
    private lateinit var stage: Stage
    private lateinit var sounds: KeyboardSoundBank
    internal lateinit var controller: TypingSession
    private val main = Handler(Looper.getMainLooper())
    private var draftStore: TrialDraftStore? = null
    private var performingKey = false
    private var wantsMechanical = true
    private var keyboardShown = true
    private var didFocus = false
    private var menu: ListPopupWindow? = null

    private var clearedDraft: TrialDraft? = null
    private val undoTimeout = Runnable { dismissClearUndo() }

    /** Non-null while replaying; holds the selection to give back. */
    private var playback: IntRange? = null
    private var replayPage = KeyboardPage.LETTERS
    private var replayShift = ShiftState.OFF
    private var replayLanguage = InputLanguage.ENGLISH
    private var generation = 0

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        wantsMechanical = savedInstanceState?.getBoolean(MECHANICAL) ?: true
        keyboardShown = savedInstanceState?.getBoolean(SHOWN) ?: true
        // Dark bar icons on the light stage, light bar icons on the dark stage.
        WindowCompat.getInsetsController(window, window.decorView).isAppearanceLightNavigationBars = !WorkbenchStyle.isDark(this)

        editor = TrialTextView(this)
        editor.id = View.generateViewId()
        paper = TrialPaperView(this, editor)
        paper.onFillSample = { fillSampleManuscript() }
        toolbar = TrialToolbar(this)
        toolbar.setNavigationOnClickListener { finish() }
        toolbar.play.setOnClickListener { togglePlayback() }
        toolbar.share.setOnClickListener { shareManuscript() }
        toolbar.more.setOnClickListener { showOptions() }
        undoClearButton = makeUndoButton()

        sounds = KeyboardSoundBank(this)
        controller = TypingSession(TypingSession.Host.IN_APP_DEMO, KeyboardSettings(this), sounds, MainScheduler)
        controller.isReduceMotionEnabled = { reduceMotion }
        container = TypistKeyboardContainerView(this)
        // 系统键盘从右上角菜单切换，这个键位留给中/英键。
        container.showsGlobe = false
        container.onPinyinChanged = { active ->
            paper.pinyinActive = active
            updateDocumentActions()
        }
        paper.onCaretPosition = { fraction, animated -> container.keyboardView.followCaret(fraction, animated) }
        keyboard = KeyboardFrame(this, container)

        stage = Stage(this)
        for (view in listOf(paper, keyboard, toolbar, undoClearButton)) stage.addView(view)
        setContentView(stage)

        try {
            val store = TrialDraftStore.open(this, intent.getStringExtra(DRAFT) ?: "trial-draft.sqlite")
            val saved = store.load()
            val text = saved?.text ?: ""
            paper.loadDraft(text, saved?.location ?: text.length, saved?.length ?: 0)
            draftStore = store
            if (saved == null) saveDraft()
        } catch (e: android.database.sqlite.SQLiteException) {
            toolbar.prompt = getString(R.string.draft_unread)
        }
        editor.filters = arrayOf(InputFilter { _, _, _, dest, from, to ->
            if (playback == null) null else dest.subSequence(from, to)
        })
        editor.setOnClickListener { showKeyboard() }
        // The first tap on an unfocused editor focuses it without a click.
        editor.setOnFocusChangeListener { _, focused -> if (focused && !keyboardShown) showKeyboard() }
        editor.onSelection = {
            if (playback == null) {
                controller.textDidChange()
                if (!performingKey && !paper.isFloatingCursorActive) {
                    paper.position(animated = true)
                    saveDraft()
                }
            }
        }
        editor.onEdit = {
            if (playback == null) {
                if (!performingKey) documentChanged()
                controller.textDidChange()
            }
        }
        editor.onFloatingCursorChanged = { active ->
            if (!active) {
                paper.position(animated = true)
                saveDraft()
            }
        }
        editor.onFloatingCursorPoint = { x, _ -> paper.followFloatingCursor(x) }
        controller.willPerformKey = { performingKey = true }
        controller.didPerformKey = {
            performingKey = false
            documentChanged()
        }
        controller.attach(container, EditorProxy(editor))
        updateDocumentActions()
        controller.onRetryDictionary = ::loadEngines
        controller.loadDictionary = { done ->
            loadEngines()
            Engines.loadOnce(this, done)
        }
        loadEngines()
    }

    /**
     * A change of light and dark keeps this page, and with it the keyboard's page, Shift
     * and pinyin (R25); only the colours that were read once are read again.
     */
    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        WorkbenchStyle.style(this)
        WindowCompat.getInsetsController(window, window.decorView).isAppearanceLightNavigationBars = !WorkbenchStyle.isDark(this)
        toolbar.compactLandscape = newConfig.orientation == Configuration.ORIENTATION_LANDSCAPE
        toolbar.restyle()
        paper.restyle()
        stage.restyle()
        stage.requestLayout()
    }

    private fun loadEngines() {
        Engines.load(this, enginesChanged)
        controller.candidates = Engines.candidates
        controller.dictionary = Engines.status
    }

    private val enginesChanged: () -> Unit = {
        if (!isDestroyed) {
            controller.candidates = Engines.candidates
            val gainedPinyin = controller.pinyin == null && Engines.pinyin != null
            controller.pinyin = Engines.pinyin
            controller.dictionary = Engines.status
            if (gainedPinyin) controller.reloadSettings()
        }
    }

    private var lifecycleResumed = false

    override fun onResume() {
        super.onResume()
        lifecycleResumed = true
        controller.reloadSettings()
        controller.textDidChange()
        controller.keyboardDidAppear()
        if (!didFocus) {
            didFocus = true
            if (keyboardShown) editor.post { showKeyboard() } else hideKeyboard(animated = false)
        }
    }

    override fun onPause() {
        lifecycleResumed = false
        stopPlayback()
        menu?.dismiss()
        saveDraft()
        controller.keyboardWillDisappear()
        super.onPause()
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putBoolean(MECHANICAL, wantsMechanical)
        outState.putBoolean(SHOWN, keyboardShown)
    }

    override fun onDestroy() {
        main.removeCallbacksAndMessages(null)
        sounds.release()
        Engines.forget(enginesChanged)
        draftStore?.close()
        super.onDestroy()
    }

    // MARK: Keyboard

    private val imm get() = getSystemService(InputMethodManager::class.java)

    private fun showKeyboard() {
        keyboardShown = true
        editor.showSoftInputOnFocus = !wantsMechanical
        editor.requestFocus()
        if (!wantsMechanical) {
            controller.closeCandidateGrid()
            keyboard.visibility = View.GONE
        } else if (keyboard.visibility != View.VISIBLE) {
            slide(keyboard, up = true)
        }
        syncSystemKeyboard()
        stage.requestLayout()
    }

    private fun hideKeyboard(animated: Boolean = true) {
        keyboardShown = false
        controller.closeCandidateGrid()
        stage.requestFocus()
        syncSystemKeyboard()
        if (keyboard.visibility == View.VISIBLE) {
            if (animated) slide(keyboard, up = false) else keyboard.visibility = View.GONE
        }
        stage.requestLayout()
    }

    /** The IME ignores requests while the menu has the window focus; repeated once it is back. */
    private fun syncSystemKeyboard() {
        if (keyboardShown && !wantsMechanical) {
            imm.showSoftInput(editor, 0)
        } else {
            imm.hideSoftInputFromWindow(editor.windowToken, 0)
        }
    }

    private var menuClosing = false

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && menuClosing) {
            menuClosing = false
            editor.post { syncSystemKeyboard() }
        }
    }

    private fun slide(view: View, up: Boolean) {
        view.animate().cancel()
        view.visibility = View.VISIBLE
        val away = if (view.height > 0) view.height.toFloat() else dp(360f)
        if (up) view.translationY = away
        view.animate().translationY(if (up) 0f else away).setDuration(if (reduceMotion) 0 else 250)
            .withEndAction { if (!up) view.visibility = View.GONE }
    }

    private fun useSystemKeyboard() {
        wantsMechanical = false
        controller.keyboardWillDisappear(keepPinyin = false)
        editor.showSoftInputOnFocus = true
        imm.restartInput(editor)
        showKeyboard()
    }

    private fun returnToMechanicalKeyboard() {
        controller.reloadSettings()
        wantsMechanical = true
        showKeyboard()
    }

    private fun showOptions() {
        menuClosing = true
        menu = toolbar.showMenu(options(), focusable = !stage.systemImeCovered)
    }

    internal fun options(): List<TrialToolbar.Item> {
        val visible = if (wantsMechanical) keyboardShown else stage.systemImeCovered
        val idle = playback == null
        return listOf(
            TrialToolbar.Item(
                getString(if (visible) R.string.hide_keyboard else R.string.show_keyboard),
                if (visible) R.drawable.ic_keyboard_chevron_compact_down else R.drawable.ic_keyboard, idle,
            ) { if (visible) hideKeyboard() else showKeyboard() },
            TrialToolbar.Item(getString(if (wantsMechanical) R.string.system_keyboard else R.string.typewriter_keyboard), R.drawable.ic_globe, idle) {
                if (wantsMechanical) useSystemKeyboard() else returnToMechanicalKeyboard()
            },
            TrialToolbar.Item(getString(R.string.gestures_title), R.drawable.ic_keyboard, enabled = true) {
                startActivity(Intent(this, GestureGuideActivity::class.java).putExtra(GestureGuideActivity.EXTRA_FROM_TRIAL, true))
            },
            TrialToolbar.Item(getString(R.string.share_sheet), R.drawable.ic_square_and_arrow_up, idle && editor.text.isNotEmpty()) { shareManuscript() },
            TrialToolbar.Item(getString(R.string.clear_text), R.drawable.ic_trash, editor.text.isNotEmpty(), destructive = true) { clearManuscript() },
        )
    }

    // MARK: Share

    private var sharing = false

    private fun shareManuscript() {
        val manuscript = editor.text.toString()
        if (playback != null || sharing || manuscript.isEmpty()) return
        val bitmap = try {
            paper.shareBitmap(manuscript) ?: return showShareFailure(getString(R.string.share_too_long))
        } catch (e: OutOfMemoryError) {
            return showShareFailure(getString(R.string.share_no_memory))
        }
        sharing = true
        // Compressing a long sheet is the slow part.
        thread {
            val file = try {
                writeShareImage(bitmap)
            } catch (e: IOException) {
                null
            }
            main.post {
                sharing = false
                if (isDestroyed || !lifecycleResumed || playback != null) return@post
                if (file == null) showShareFailure(getString(R.string.share_failed)) else presentShare(file)
            }
        }
    }

    /** The only share image kept is the newest one, in the cache directory. */
    private fun writeShareImage(bitmap: Bitmap): File {
        val folder = File(cacheDir, "share")
        folder.deleteRecursively()
        folder.mkdirs()
        // A new name each time, so no receiver shows the previous sheet from its own cache.
        val file = File(folder, "${getString(R.string.share_file_name)}-${System.currentTimeMillis()}.png")
        file.outputStream().use { if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)) throw IOException() }
        bitmap.recycle()
        return file
    }

    private fun presentShare(file: File) {
        val uri = FileProvider.getUriForFile(this, "$packageName.share", file)
        val send = Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM, uri)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        send.clipData = ClipData.newRawUri(null, uri)
        // A system keyboard is asked for again when the window has the focus back.
        menuClosing = true
        startActivity(Intent.createChooser(send, getString(R.string.share_sheet)))
    }

    private fun showShareFailure(message: String) {
        AlertDialog.Builder(this).setMessage(message).setPositiveButton(R.string.ok, null).show()
    }

    // MARK: Document

    private fun fillSampleManuscript() {
        if (playback != null) return
        val sample = if (controller.language == InputLanguage.CHINESE) {
            getString(R.string.trial_sample_chinese)
        } else {
            getString(R.string.trial_sample_english)
        }
        controller.keyboardWillDisappear(keepPinyin = false)
        paper.loadDraft(sample, sample.length, 0)
        controller.textDidChange()
        documentChanged()
    }

    private fun updateDocumentActions() {
        val hasText = editor.text.isNotEmpty()
        ViewCompat.setStateDescription(editor, if (hasText || paper.pinyinActive) null else getString(R.string.trial_hint))
        toolbar.setPlayEnabled(hasText)
        toolbar.setShareEnabled(hasText && playback == null)
    }

    private fun documentChanged() {
        if (editor.text.isNotEmpty() && clearedDraft != null) dismissClearUndo()
        paper.position(animated = true, edited = true)
        updateDocumentActions()
        saveDraft()
    }

    internal fun clearManuscript() {
        stopPlayback()
        val manuscript = editor.text.toString()
        if (manuscript.isEmpty()) return
        val previous = TrialDraft(manuscript, editor.selectionStart, editor.selectionEnd - editor.selectionStart)
        controller.keyboardWillDisappear(keepPinyin = false)
        paper.loadDraft("", 0, 0)
        controller.textDidChange()
        documentChanged()
        showKeyboard()
        dismissClearUndo()
        clearedDraft = previous
        undoClearButton.visibility = View.VISIBLE
        if (getSystemService(AccessibilityManager::class.java).isTouchExplorationEnabled) {
            undoClearButton.announceForAccessibility(getString(R.string.cleared_announcement))
        } else {
            main.postDelayed(undoTimeout, 6000)
        }
    }

    private fun undoClear() {
        val cleared = clearedDraft ?: return
        if (editor.text.isNotEmpty()) return
        dismissClearUndo()
        paper.loadDraft(cleared.text, cleared.location, cleared.length)
        controller.textDidChange()
        documentChanged()
    }

    private fun dismissClearUndo() {
        main.removeCallbacks(undoTimeout)
        clearedDraft = null
        undoClearButton.visibility = View.GONE
    }

    private fun makeUndoButton() = TextView(this).apply {
        text = getString(R.string.cleared_undo)
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 17f)
        setTextColor(-1)
        gravity = Gravity.CENTER
        includeFontPadding = false
        minHeight = dp(44)
        setPadding(dp(12), 0, dp(12), 0)
        background = PaintDrawable(WorkbenchStyle.Trial.undoBackground).apply { setCornerRadius(dp(22f)) }
        contentDescription = getString(R.string.undo_clear)
        visibility = View.GONE
        setOnClickListener { undoClear() }
    }

    private fun saveDraft() {
        val store = draftStore ?: return
        try {
            val from = max(0, minOf(editor.selectionStart, editor.selectionEnd))
            val to = max(0, maxOf(editor.selectionStart, editor.selectionEnd))
            store.save(editor.text.toString(), from, to - from)
            if (toolbar.prompt == getString(R.string.draft_unsaved)) toolbar.prompt = null
        } catch (e: android.database.sqlite.SQLiteException) {
            toolbar.prompt = getString(R.string.draft_unsaved)
        }
    }

    // MARK: Replay

    internal fun togglePlayback() {
        if (playback != null) return stopPlayback()
        controller.stopCompletion()
        val manuscript = editor.text.toString()
        if (manuscript.isEmpty()) return
        if (!wantsMechanical) wantsMechanical = true
        showKeyboard()
        playback = editor.selectionStart..editor.selectionEnd
        container.dismissSettingsPanel()
        container.replaying = true
        replayPage = KeyboardPage.LETTERS
        replayShift = ShiftState.OFF
        replayLanguage = controller.language
        container.setLanguage(replayLanguage)
        container.setRows(KeyboardLayout.rows(replayPage, replayShift, replayLanguage))
        container.setShiftState(replayShift)
        toolbar.setReplayButton(playing = true)
        toolbar.setShareEnabled(false)
        val rewind = if (reduceMotion) 0.0 else 0.52
        paper.rewind(rewind)
        replay(manuscript.graphemes(), 0, SystemClock.uptimeMillis() + (rewind * 1000).toLong(), ++generation)
    }

    private fun replay(characters: List<String>, index: Int, next: Long, run: Int) {
        if (index >= characters.size) {
            main.postAtTime({ if (run == generation) stopPlayback() }, next + 150)
            return
        }
        // Looked up before the wait, so it costs the beat nothing.
        val target = replayTarget(characters[index], replayLanguage, replayPage, replayShift, ::pinyin)
        main.postAtTime({
            if (run != generation) return@postAtTime
            press(characters, index, target, next, run)
        }, next)
    }

    private fun press(characters: List<String>, index: Int, target: ReplayTarget, next: Long, run: Int) {
        val character = characters[index]
        val key = target.keyID
        val started = SystemClock.uptimeMillis()
        prepareReplayKey(target)
        var landed = false
        val printCharacter = {
            if (run == generation && playback != null && !landed) {
                paper.type(character)
                landed = true
            }
        }
        container.keyboardView.animateKey(key, impact = printCharacter)
        // Changing pages can retire the previous key's animation.
        // Wait for its ink before advancing, even if rendering runs late.
        object : Runnable {
            override fun run() {
                if (run != generation) return
                if (!landed) {
                    if (!container.keyboardView.hasPendingReplayImpact) {
                        // A layout or appearance change may discard an in-flight stroke.
                        container.onStrike?.invoke(key, true)
                        printCharacter()
                    }
                    if (!landed) {
                        main.postDelayed(this, 12)
                        return
                    }
                }
                // Keep a fixed beat across rendering work and page changes.
                // After a long interruption restart from now instead of bursting.
                val beat = if (started - next > 120) started else next
                replay(characters, index + 1, beat + 120, run)
            }
        }.run()
    }

    private fun prepareReplayKey(target: ReplayTarget) {
        if (target.page == replayPage && target.shift == replayShift && target.language == replayLanguage) return
        replayPage = target.page
        replayShift = target.shift
        replayLanguage = target.language
        container.setLanguage(replayLanguage)
        container.setRows(target.rows)
        container.setShiftState(replayShift)
    }

    internal fun stopPlayback() {
        val selection = playback ?: return
        generation++
        playback = null
        container.keyboardView.cancelPlayback()
        container.replaying = false
        container.setLanguage(controller.language)
        controller.refreshLayoutRows()
        editor.setSelection(selection.first.coerceIn(0, editor.text.length), selection.last.coerceIn(0, editor.text.length))
        paper.restore()
        toolbar.setReplayButton(playing = false)
        updateDocumentActions()
    }

    /** UIKit's keyboard layout guide: toolbar, paper down to the keyboard, keyboard. */
    private inner class Stage(context: Context) : ViewGroup(context) {
        private var safe = androidx.core.graphics.Insets.NONE
        var imeHeight = 0
            private set
        var systemImeCovered = false
            private set

        fun restyle() {
            setBackgroundColor(context.getColor(R.color.workbench_page))
        }

        init {
            restyle()
            isFocusableInTouchMode = true
            defaultFocusHighlightEnabled = false
            ViewCompat.setOnApplyWindowInsetsListener(this) { _, insets ->
                safe = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout())
                imeHeight = insets.getInsets(WindowInsetsCompat.Type.ime()).bottom
                // An IME can show itself over a live input connection (a hardware keyboard going
                // away, for one). A full keyboard never belongs over the built-in one; a hardware
                // keyboard's small toolbar may stay.
                if (wantsMechanical && imeHeight > 200 * resources.displayMetrics.density) {
                    imm.hideSoftInputFromWindow(windowToken, 0)
                }
                requestLayout()
                // The keyboard frame still reads the navigation bar inset itself.
                insets
            }
        }

        override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
            val width = MeasureSpec.getSize(widthMeasureSpec)
            val height = MeasureSpec.getSize(heightMeasureSpec)
            setMeasuredDimension(width, height)
            val any = MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED)
            val landscape = resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
            val barH = safe.top + dp(if (landscape) 44 else 56)
            val topH = barH + dp(if (landscape) 5 else 7)
            // 横屏给稿纸留出最低两行空间，键盘高度不得超过剩余预算。
            val keySpecH = if (landscape) {
                val maxKeys = (height - topH - dp(88)).coerceAtLeast(dp(120))
                MeasureSpec.makeMeasureSpec(maxKeys, MeasureSpec.AT_MOST)
            } else any
            keyboard.measure(MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY), keySpecH)
            undoClearButton.measure(any, MeasureSpec.makeMeasureSpec(dp(if (landscape) 34 else 44), MeasureSpec.EXACTLY))
        }

        override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
            val width = r - l
            val height = b - t
            val landscape = resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
            val bar = safe.top + dp(if (landscape) 44 else 56)
            toolbar.setPadding(safe.left, safe.top, safe.right, 0)
            toolbar.measure(
                MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(bar, MeasureSpec.EXACTLY),
            )
            toolbar.layout(0, 0, width, bar)
            val keys = keyboard.measuredHeight
            keyboard.layout(0, height - keys, width, height)
            val top = bar + dp(if (landscape) 5 else 7)
            // 用窗口可见区域底边判断系统键盘遮挡：无论 adjustResize 是否已缩窗口都不会双扣 IME 高度。
            val visible = android.graphics.Rect()
            getWindowVisibleDisplayFrame(visible)
            val loc = IntArray(2)
            getLocationOnScreen(loc)
            val visibleBottom = (visible.bottom - loc[1]).coerceIn(0, height)
            systemImeCovered = !wantsMechanical && (imeHeight > 0 || height - visibleBottom > dp(120))
            val bottom = when {
                wantsMechanical && keyboardShown -> height - keys
                systemImeCovered -> minOf(visibleBottom, height - safe.bottom).coerceAtLeast(0)
                else -> height - safe.bottom
            }
            val right = width - safe.right
            paper.measure(
                MeasureSpec.makeMeasureSpec(right - safe.left, MeasureSpec.EXACTLY),
                MeasureSpec.makeMeasureSpec(max(0, bottom - top), MeasureSpec.EXACTLY),
            )
            paper.layout(safe.left, top, right, max(top, bottom))
            val undoRight = right - dp(24)
            val undoH = dp(if (landscape) 34 else 44)
            val undoTop = top + dp(if (landscape) 4 else 10)
            undoClearButton.layout(undoRight - undoClearButton.measuredWidth, undoTop, undoRight, undoTop + undoH)
        }
    }

    companion object {
        /** Intent extra: the draft database, for tests. */
        const val DRAFT = "draft"
        private const val MECHANICAL = "mechanical"
        private const val SHOWN = "shown"
    }
}

/** TextViewProxy: the editor as the typing session's document. */
private class EditorProxy(private val editor: TrialTextView) : TypistTextProxy {
    private val from get() = minOf(editor.selectionStart, editor.selectionEnd)
    private val to get() = maxOf(editor.selectionStart, editor.selectionEnd)

    override val contextBefore get() = if (from == to) editor.text.substring(0, from) else null
    override val contextAfter get() = editor.text.substring(to)
    override val fieldIdentity get() = FieldIdentity(editor.context.packageName, editor.id, 0)
    override val supportsFloatingCursor get() = true

    override fun beginFloatingCursor() = editor.beginFloatingCursor()
    override fun updateFloatingCursor(dxDp: Float, dyDp: Float) = editor.updateFloatingCursor(dxDp, dyDp)
    override fun endFloatingCursor() = editor.endFloatingCursor()

    override fun moveCursor(steps: Int) {
        if (steps == 0) return
        val clusters = BreakIterator.getCharacterInstance()
        clusters.setText(editor.text.toString())
        var position = if (steps < 0) from else to
        repeat(kotlin.math.abs(steps)) {
            val next = if (steps < 0) clusters.preceding(position) else clusters.following(position)
            if (next != BreakIterator.DONE) position = next
        }
        editor.setSelection(position)
    }

    override fun insertText(text: String) {
        val start = from
        editor.text.replace(start, to, text)
        editor.setSelection(start + text.length)
    }

    override fun deleteBackward() {
        if (from != to) {
            editor.text.delete(from, to)
        } else if (from > 0) {
            val tail = editor.text.substring(max(0, from - 64), from)
            editor.text.delete(from - (tail.length - tail.dropLastGraphemes(1).length), from)
        }
    }
}
