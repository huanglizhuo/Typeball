package com.clothpath.typeball.ime

import android.animation.ValueAnimator
import android.graphics.Color
import android.inputmethodservice.InputMethodService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.View
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import androidx.core.view.WindowCompat
import com.clothpath.typeball.audio.KeyboardSoundBank
import com.clothpath.typeball.core.TypingSession
import com.clothpath.typeball.data.Engines
import com.clothpath.typeball.data.KeyboardSettings
import com.clothpath.typeball.data.MainScheduler
import com.clothpath.typeball.keyboard.Art
import com.clothpath.typeball.keyboard.TypistKeyboardContainerView

/**
 * ClothType 键盘入口。薄壳：生命周期与系统边界，逻辑都在
 * TypingSession / MechanicalKeyboardView 中。
 */
class KeyboardService : InputMethodService() {
    private lateinit var settings: KeyboardSettings
    private lateinit var sounds: KeyboardSoundBank
    private lateinit var session: TypingSession
    private var container: TypistKeyboardContainerView? = null
    private val proxy = InputConnectionProxy { currentInputConnection }
    private val main = Handler(Looper.getMainLooper())
    private val verify = Runnable { if (proxy.verify()) session.textDidChange() }

    override fun onCreate() {
        super.onCreate()
        Art.preload(applicationContext)
        settings = KeyboardSettings(this)
        sounds = KeyboardSoundBank(this)
        session = TypingSession(TypingSession.Host.KEYBOARD_EXTENSION, settings, sounds, MainScheduler)
        session.isReduceMotionEnabled = { !ValueAnimator.areAnimatorsEnabled() }
        session.onRetryDictionary = ::loadEngines
        proxy.onEdit = {
            main.removeCallbacks(verify)
            main.postDelayed(verify, 150)
        }
        loadEngines()
    }

    override fun onCreateInputView(): View {
        val container = TypistKeyboardContainerView(this)
        this.container = container
        container.systemDock = true
        // The navigation bar draws the keyboard switcher, like the globe under a Face ID iPhone.
        container.showsGlobe = false
        container.onPanelDarkChanged = ::styleNavigationBar
        container.keyboardView.onSwitchInputMethod = {
            getSystemService(InputMethodManager::class.java).showInputMethodPicker()
        }
        session.attach(container, proxy)
        window.window?.let {
            WindowCompat.setDecorFitsSystemWindows(it, false)
            @Suppress("DEPRECATION")
            it.navigationBarColor = Color.TRANSPARENT
            if (Build.VERSION.SDK_INT >= 29) it.isNavigationBarContrastEnforced = false
        }
        return KeyboardFrame(this, container)
    }

    override fun onStartInput(attribute: EditorInfo, restarting: Boolean) {
        super.onStartInput(attribute, restarting)
        main.removeCallbacks(verify)
        proxy.start(attribute, restarting)
    }

    override fun onStartInputView(info: EditorInfo, restarting: Boolean) {
        super.onStartInputView(info, restarting)
        loadEngines()
        styleNavigationBar()
        // An app that replaces its own text restarts input; page and shift stay.
        if (restarting) {
            session.textDidChange()
        } else {
            session.synchronizeField(force = true)
            session.textDidChange()
        }
        session.reloadSettings()
        session.keyboardDidAppear()
    }

    override fun onUpdateSelection(
        oldSelStart: Int, oldSelEnd: Int, newSelStart: Int, newSelEnd: Int, candidatesStart: Int, candidatesEnd: Int,
    ) {
        super.onUpdateSelection(oldSelStart, oldSelEnd, newSelStart, newSelEnd, candidatesStart, candidatesEnd)
        // 光标移动/选区变化后旧候选失效，按新上下文重算。
        if (proxy.selectionChanged(newSelStart, newSelEnd)) session.textDidChange()
    }

    override fun onFinishInputView(finishingInput: Boolean) {
        super.onFinishInputView(finishingInput)
        main.removeCallbacks(verify)
        session.keyboardWillDisappear()
    }

    /** The keyboard never covers the app with its own text field. */
    override fun onEvaluateFullscreenMode() = false

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        @Suppress("DEPRECATION")
        if (level >= TRIM_MEMORY_RUNNING_LOW && !isInputViewShown) sounds.release()
    }

    override fun onDestroy() {
        main.removeCallbacks(verify)
        sounds.release()
        Engines.forget(enginesChanged)
        super.onDestroy()
    }

    /** English falls back to the word list until this has installed the assets. */
    private fun loadEngines() {
        Engines.load(this, enginesChanged)
        session.candidates = Engines.candidates
        session.dictionary = Engines.status
    }

    private val enginesChanged: () -> Unit = {
        session.candidates = Engines.candidates
        val gainedPinyin = session.pinyin == null && Engines.pinyin != null
        session.pinyin = Engines.pinyin
        session.dictionary = Engines.status
        if (gainedPinyin && isInputViewShown) session.reloadSettings()
    }

    /** Dark system icons over the light Selectric housing, light ones over the dark settings panel. */
    private fun styleNavigationBar() {
        val window = window.window ?: return
        WindowCompat.getInsetsController(window, window.decorView).isAppearanceLightNavigationBars = container?.isPanelDark != true
    }
}
