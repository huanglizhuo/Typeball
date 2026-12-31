package com.clothpath.typeball.ime

import android.app.LocaleManager
import android.content.ClipboardManager
import android.content.Context
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.graphics.Color
import android.inputmethodservice.InputMethodService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.os.Trace
import android.provider.Settings
import android.view.View
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import androidx.core.view.WindowCompat
import com.clothpath.typeball.audio.KeyboardSoundBank
import com.clothpath.typeball.core.FieldTraits
import com.clothpath.typeball.core.KeyboardPerfSpan
import com.clothpath.typeball.core.KeyboardPerfTrace
import com.clothpath.typeball.core.TypingSession
import com.clothpath.typeball.data.Clipboard
import com.clothpath.typeball.data.Engines
import com.clothpath.typeball.data.KeyboardSettings
import com.clothpath.typeball.data.MainScheduler
import com.clothpath.typeball.data.isDark
import com.clothpath.typeball.keyboard.Art
import com.clothpath.typeball.keyboard.TypistKeyboardContainerView
import com.clothpath.typeball.keyboard.reduceMotion

/**
 * Typeball 键盘入口。薄壳：生命周期与系统边界，逻辑都在
 * TypingSession / MechanicalKeyboardView 中。
 */
class KeyboardService : InputMethodService() {
    private lateinit var settings: KeyboardSettings
    private lateinit var sounds: KeyboardSoundBank
    private lateinit var session: TypingSession
    private var container: TypistKeyboardContainerView? = null
    private lateinit var clipboard: Clipboard
    private lateinit var watcher: ClipboardWatcher
    private val clipboardChanged = ClipboardManager.OnPrimaryClipChangedListener { lookAtClipboard(isInputViewShown) }
    private val proxy = InputConnectionProxy(this) { currentInputConnection }
    private val main = Handler(Looper.getMainLooper())
    /** As the input view was built. */
    private val configuration = Configuration()
    private var modeChangedAt = -3_000L
    private var configChangedAt = 0L
    private val appConfigCallback = object : android.content.ComponentCallbacks {
        override fun onConfigurationChanged(newConfig: Configuration) {
            configChangedAt = SystemClock.uptimeMillis()
        }

        @Deprecated("Deprecated in Java")
        override fun onLowMemory() = Unit
    }
    private val verify = Runnable { if (proxy.verify()) session.textDidChange() }

    override fun onCreate() {
        super.onCreate()
        applicationContext.registerComponentCallbacks(appConfigCallback)
        KeyboardPerfTrace.spanListener = { span, begin ->
            if (begin) Trace.beginSection(span.traceName) else Trace.endSection()
        }
        settings = KeyboardSettings(this)
        configuration.setTo(resources.configuration)
        Art.preload(applicationContext, settings.theme.isDark(configuration.uiMode))
        sounds = KeyboardSoundBank(this)
        clipboard = Clipboard(this)
        watcher = ClipboardWatcher(this, clipboard) {
            Settings.Secure.getString(contentResolver, Settings.Secure.DEFAULT_INPUT_METHOD)
                ?.substringBefore('/') == packageName
        }
        getSystemService(ClipboardManager::class.java).addPrimaryClipChangedListener(clipboardChanged)
        session = TypingSession(TypingSession.Host.KEYBOARD_EXTENSION, settings, sounds, MainScheduler)
        session.isReduceMotionEnabled = { reduceMotion }
        session.onRetryDictionary = ::loadEngines
        session.loadDictionary = { done ->
            loadEngines()
            Engines.loadOnce(this, done)
        }
        proxy.onEdit = {
            main.removeCallbacks(verify)
            main.postDelayed(verify, 150)
        }
        loadEngines()
    }

    /**
     * A change of light and dark alone keeps the input view, which redraws itself (R25).
     * InputMethodService would build a new one, and lose the page and the ball.
     */
    override fun onConfigurationChanged(newConfig: Configuration) {
        if (configuration.updateFrom(newConfig) and ActivityInfo.CONFIG_UI_MODE.inv() == 0) {
            modeChangedAt = SystemClock.uptimeMillis()
        }
        // configChanges 覆盖各配置位后，ActivityThread 对旋转/横竖切换不再派发重建回调；
        // 仍走到这里时（如个别机型的 locale 合并）交由窗口重排驱动尺寸更新，不调用 super 触发 reset。
        container?.requestLayout()
        (container?.parent as? View)?.requestLayout()
    }

    // An IME window can inherit the system locale even when the user selected
    // a different app language. Keep the window's display and font settings.
    private fun keyboardContext(): Context {
        if (Build.VERSION.SDK_INT < 33) return this
        val locales = getSystemService(LocaleManager::class.java).applicationLocales
        if (locales.isEmpty || resources.configuration.locales[0] == locales[0]) return this
        return createConfigurationContext(Configuration().apply {
            fontScale = 0f
            setLocales(locales)
        })
    }

    override fun onCreateInputView(): View {
        val container = TypistKeyboardContainerView(keyboardContext())
        this.container = container
        container.systemDock = true
        // The navigation bar draws the keyboard switcher, like the globe under a Face ID iPhone.
        container.showsGlobe = false
        container.onDarkChanged = ::styleNavigationBar
        container.keyboardView.onSwitchInputMethod = {
            session.didHoldSwitchKey()
            getSystemService(InputMethodManager::class.java).showInputMethodPicker()
        }
        container.clipboard = clipboard
        container.onPasteText = session::paste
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
        proxy.start(attribute, restarting, keyboardContext())
    }

    override fun onStartInputView(info: EditorInfo, restarting: Boolean) {
        super.onStartInputView(info, restarting)
        KeyboardPerfTrace.measure(KeyboardPerfSpan.KEYBOARD_APPEAR) {
            loadEngines()
            styleNavigationBar()
            // An app that replaces its own text restarts input; page and shift stay.
            // Many apps rebuild their page for a new light or dark, and start input again (R25).
            // ponytail: told apart by time; an app slower than this gets a new field's page.
            val rebuilt = SystemClock.uptimeMillis() - modeChangedAt < 3_000
            if (restarting) {
                session.textDidChange()
            } else {
                session.synchronizeField(force = !rebuilt)
                session.textDidChange()
            }
            session.reloadSettings()
            session.keyboardDidAppear()
            lookAtClipboard(shown = true)
        }
    }

    override fun onUpdateSelection(
        oldSelStart: Int, oldSelEnd: Int, newSelStart: Int, newSelEnd: Int, candidatesStart: Int, candidatesEnd: Int,
    ) {
        super.onUpdateSelection(oldSelStart, oldSelEnd, newSelStart, newSelEnd, candidatesStart, candidatesEnd)
        // 光标移动/选区变化后旧候选失效，按新上下文重算。
        if (proxy.selectionChanged(newSelStart, newSelEnd)) session.textDidChange()
    }

    override fun onFinishInputView(finishingInput: Boolean) {
        // 旋转/配置切换中窗口短暂重绑不算收起键盘：保留面板、Shift 与未提交拼音，避免下次出现前被清空。
        val transientConfigCycle = SystemClock.uptimeMillis() - configChangedAt < 1500
        super.onFinishInputView(if (transientConfigCycle) true else finishingInput)
        main.removeCallbacks(verify)
        container?.showClipboard(false)
        session.withdrawPaste()
        if (!transientConfigCycle) {
            session.keyboardWillDisappear()
            clipboard.history.items() // Expired text leaves the file.
        }
    }

    /** The keyboard never covers the app with its own text field. */
    override fun onEvaluateFullscreenMode() = false

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        @Suppress("DEPRECATION")
        if (level >= TRIM_MEMORY_RUNNING_LOW && !isInputViewShown) sounds.release()
    }

    override fun onDestroy() {
        applicationContext.unregisterComponentCallbacks(appConfigCallback)
        KeyboardPerfTrace.spanListener = null
        main.removeCallbacks(verify)
        getSystemService(ClipboardManager::class.java).removePrimaryClipChangedListener(clipboardChanged)
        sounds.release()
        Engines.forget(enginesChanged)
        super.onDestroy()
    }

    private fun lookAtClipboard(shown: Boolean) {
        // A hidden keyboard is in no field; a password field it was last in still counts.
        val offer = watcher.look(if (shown || proxy.traits.isPassword) proxy.traits else FieldTraits())
        if (!shown) return
        if (offer == null) session.withdrawPaste()
        else session.offerPaste(offer.preview, offer.seconds, offer.text, offer.done)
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

    /** Dark system icons over the light keyboard, light ones over the dark one. */
    private fun styleNavigationBar() {
        val window = window.window ?: return
        WindowCompat.getInsetsController(window, window.decorView).isAppearanceLightNavigationBars = container?.colors?.dark != true
    }
}
