package com.clothpath.typeball.keyboard

import android.app.Activity
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.core.CandidateItem
import com.clothpath.typeball.core.FuzzyPinyin
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.core.KeyboardLayout
import com.clothpath.typeball.core.KeyboardPage
import com.clothpath.typeball.core.KeyboardTheme
import com.clothpath.typeball.core.ShiftState
import com.clothpath.typeball.core.TypingSettings
import com.clothpath.typeball.host.RootActivity

/** Hosts a view full screen on the app's empty launcher activity; no manifest entry of its own. */
internal class KeyboardHost : AutoCloseable {
    private val scenario = ActivityScenario.launch(RootActivity::class.java)
    private val instrumentation = InstrumentationRegistry.getInstrumentation()

    lateinit var activity: Activity
        private set
    lateinit var root: FrameLayout
        private set

    init {
        scenario.onActivity {
            activity = it
            val window = it.window
            WindowCompat.setDecorFitsSystemWindows(window, false)
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
            WindowInsetsControllerCompat(window, window.decorView).hide(WindowInsetsCompat.Type.systemBars())
            it.actionBar?.hide()
            root = FrameLayout(it)
            root.setBackgroundColor(0xffff00ff.toInt())
            it.setContentView(root)
        }
    }

    /** A container [height] dp tall at the bottom of the screen. */
    fun container(height: Float = 324f): TypistKeyboardContainerView {
        lateinit var view: TypistKeyboardContainerView
        run {
            view = TypistKeyboardContainerView(activity)
            add(view, (height * activity.resources.displayMetrics.density).toInt())
            view.setRows(KeyboardLayout.rows(KeyboardPage.LETTERS))
            view.setCandidateItems(listOf("the", "that", "this").map { CandidateItem(it, 0, it) }, null)
        }
        idle()
        return view
    }

    fun add(view: View, height: Int) {
        root.removeAllViews()
        root.addView(view, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, height, Gravity.BOTTOM))
    }

    /** Nests: inside one block no timer can run between injected events, however slow the device is. */
    fun run(block: () -> Unit) =
        if (Looper.getMainLooper().isCurrentThread) block() else instrumentation.runOnMainSync(block)

    fun idle(millis: Long = 250) {
        instrumentation.waitForIdleSync()
        Thread.sleep(millis)
    }

    override fun close() = scenario.close()
}

internal class FakeSettings(override var theme: KeyboardTheme = KeyboardTheme.LIGHT) : TypingSettings {
    override var language = InputLanguage.ENGLISH
    override var automaticWordSpace = true
    override var autoCorrect = true
    override var animatesCompletions = false
    override var soundEnabled = true
    override var hapticsEnabled = true
    override var keyPreviewEnabled = true
    override var loupeEnabled = true
    override var holdForSymbols = true
    override var numberHintsOnly = false
    override var ballHintSeen = false
    override var learnsWords = true
    override var keptWords = emptyList<String>()
    override var switchHintCount = 0
    override var fuzzyPinyin = emptySet<FuzzyPinyin>()

    override fun reload() = Unit
}

