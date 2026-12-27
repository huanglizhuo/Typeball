package com.clothpath.typeball.ime

import android.accessibilityservice.AccessibilityServiceInfo
import android.app.LocaleManager
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.content.res.Resources
import android.graphics.Rect
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.view.InputDevice
import android.view.MotionEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.R
import com.clothpath.typeball.core.FunctionKeyID
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.data.KeyboardSettings
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/** Injected touches on the shown keyboard, through the input dispatcher, into a real field. */
@RunWith(AndroidJUnit4::class)
class TouchToCommitTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val automation = instrumentation.uiAutomation
    private val context = instrumentation.targetContext
    private val ime = "${context.packageName}/.ime.KeyboardService" // the short form is its id
    private lateinit var previousIme: String
    private var restoreSoftKeyboard: () -> Any = {}
    private val prefs = context.getSharedPreferences(KeyboardSettings.SUITE_NAME, Context.MODE_PRIVATE)
    private var previousLanguage: String? = null
    private lateinit var activity: FieldsActivity
    private lateinit var field: EditText

    /** The keyboard speaks the device's language, not the runner's zh-CN, which reaches Resources.getSystem() too. */
    private fun keyboardText(id: Int): String = context.createConfigurationContext(Configuration().apply {
        fontScale = 0f
        setLocales(
            if (Build.VERSION.SDK_INT >= 33) context.getSystemService(LocaleManager::class.java).systemLocales
            else Resources.getSystem().configuration.locales,
        )
    }).getString(id)

    private fun shell(command: String): String =
        ParcelFileDescriptor.AutoCloseInputStream(automation.executeShellCommand(command))
            .use { String(it.readBytes()).trim() }

    @Before
    fun showKeyboard() {
        automation.serviceInfo = automation.serviceInfo.apply {
            flags = flags or AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS or
                AccessibilityServiceInfo.FLAG_REPORT_VIEW_IDS
        }
        // The default follows the device's language; these tests start from English.
        previousLanguage = prefs.getString("clothtype.language", null)
        KeyboardSettings(context).language = InputLanguage.ENGLISH
        previousIme = shell("settings get secure default_input_method")
        restoreSoftKeyboard = showSoftKeyboard(::shell)
        shell("ime enable $ime")
        shell("ime set $ime")
        // No learning from this field, so a run leaves nothing behind.
        activity = instrumentation.startActivitySync(
            Intent(context, FieldsActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                .putExtra("focus", "private")
        ) as FieldsActivity
        field = activity.window.decorView.findViewWithTag("private")
        // Taps sent while the keyboard slides in miss it: wait until a key stops moving.
        var last = Rect()
        waitFor("keyboard") {
            val now = bounds("q") ?: run {
                // The activity may have asked before the input method had switched.
                instrumentation.runOnMainSync {
                    activity.getSystemService(InputMethodManager::class.java).showSoftInput(field, 0)
                }
                SystemClock.sleep(500)
                return@waitFor false
            }
            (now == last).also { last = now; SystemClock.sleep(300) }
        }
    }

    @After
    fun restore() {
        instrumentation.runOnMainSync { activity.finish() }
        shell("ime set $previousIme")
        restoreSoftKeyboard()
        prefs.edit().putString("clothtype.language", previousLanguage).commit() // null removes it
    }

    @Test
    fun touchesCommitText() {
        for (key in listOf("h", "i")) tap(key)
        expect("hi")
        tap("⌫")
        expect("h")
        tap("i")
        tap("space")
        expect("hi ")
    }

    @Test
    fun touchesCommitChinese() {
        tap("language")
        try {
            tap("n")
            tap("i")
            tap("space")
            expect("你")
        } finally {
            tap("language")
        }
    }

    @Test
    fun expandedCandidatesScrollAndSelect() {
        tap("language")
        try {
            tap("y")
            tap("i")
            val collapsed = keyboardBounds()
            touch(waitForNode("展开候选") { it.contentDescription == keyboardText(R.string.expand_candidates) })
            val collapse = waitForNode("收起候选") { it.contentDescription == keyboardText(R.string.collapse_candidates) }
            assertEquals(collapsed, keyboardBounds())
            val density = instrumentation.targetContext.resources.displayMetrics.density
            assertTrue("collapse key $collapse", collapse.height() >= (40 * density).toInt())
            // The keys are covered: not even accessibility can reach them.
            waitFor("keys hidden") { bounds("q") == null }
            val grid = waitForNode("grid") {
                it.isVisibleToUser && (it.viewIdResourceName?.removePrefix("pinyin.grid.")?.toIntOrNull() ?: -1) >= 0
            }
            assertTrue("first row $grid under collapse key $collapse", grid.top >= collapse.bottom)
            // Past the first batch of 50, so more have been loaded on the way.
            var far: AccessibilityNodeInfo? = null
            var swipes = 0
            while (far == null) {
                check(swipes++ < 60) { "The grid does not scroll past the first candidates" }
                swipe(collapsed.exactCenterX(), grid.bottom + collapsed.height() * 0.3f, grid.exactCenterY())
                far = node { node ->
                    node.isVisibleToUser &&
                        (node.viewIdResourceName?.removePrefix("pinyin.grid.")?.toIntOrNull() ?: 0) > 60
                }
            }
            SystemClock.sleep(1500) // The fling settles.
            val cell = waitForNode("cell") {
                it.isVisibleToUser && (it.viewIdResourceName?.removePrefix("pinyin.grid.")?.toIntOrNull() ?: 0) > 50
            }
            val word = node {
                Rect().also(it::getBoundsInScreen) == cell && it.viewIdResourceName?.startsWith("pinyin.grid.") == true
            }!!.contentDescription.toString()
            touch(cell)
            expect(word)
            waitFor("grid closed") { bounds("q") != null }
        } finally {
            tap("language")
        }
    }

    private fun find(
        node: AccessibilityNodeInfo?, matches: (AccessibilityNodeInfo) -> Boolean,
    ): AccessibilityNodeInfo? {
        if (node == null) return null
        if (matches(node)) return node
        for (i in 0 until node.childCount) find(node.getChild(i), matches)?.let { return it }
        return null
    }

    private fun imeWindows() = automation.windows.filter { it.type == AccessibilityWindowInfo.TYPE_INPUT_METHOD }

    private fun node(matches: (AccessibilityNodeInfo) -> Boolean) =
        imeWindows().firstNotNullOfOrNull { find(it.root, matches) }

    private fun keyboardBounds() = Rect().also { imeWindows().first().getBoundsInScreen(it) }

    private fun waitForNode(what: String, matches: (AccessibilityNodeInfo) -> Boolean): Rect {
        var found: AccessibilityNodeInfo? = null
        waitFor(what) { node(matches).also { found = it } != null }
        return Rect().also(found!!::getBoundsInScreen)
    }

    /** A key, never a candidate that reads the same ("I" and the key "i"). */
    private fun bounds(label: String): Rect? {
        val keyId = when (label) {
            "⌫" -> FunctionKeyID.delete
            "space" -> FunctionKeyID.space
            "language" -> FunctionKeyID.language
            else -> null
        }
        return node {
            val id = it.viewIdResourceName
            id?.startsWith("mechanical.key.") == true &&
                if (keyId != null) id == "mechanical.key.$keyId"
                else it.contentDescription?.toString().equals(label, ignoreCase = true)
        }?.let { node -> Rect().also(node::getBoundsInScreen) }
    }

    private fun tap(label: String) {
        var target: Rect? = null
        waitFor("key $label") { bounds(label).also { target = it } != null }
        touch(target!!)
    }

    private fun touch(target: Rect) {
        val down = SystemClock.uptimeMillis()
        inject(down, MotionEvent.ACTION_DOWN, target.exactCenterX(), target.exactCenterY())
        inject(down, MotionEvent.ACTION_UP, target.exactCenterX(), target.exactCenterY())
        SystemClock.sleep(100)
    }

    private fun swipe(x: Float, from: Float, to: Float) {
        val down = SystemClock.uptimeMillis()
        inject(down, MotionEvent.ACTION_DOWN, x, from)
        for (step in 1..8) {
            SystemClock.sleep(10)
            inject(down, MotionEvent.ACTION_MOVE, x, from + (to - from) * step / 8)
        }
        inject(down, MotionEvent.ACTION_UP, x, to)
        SystemClock.sleep(150)
    }

    private fun inject(down: Long, action: Int, x: Float, y: Float) {
        val event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, x, y, 0)
        event.source = InputDevice.SOURCE_TOUCHSCREEN
        check(automation.injectInputEvent(event, true)) { "Touch at $x, $y not delivered" }
        event.recycle()
    }

    private fun text(): String {
        var value = ""
        instrumentation.runOnMainSync { value = field.text.toString() }
        return value
    }

    private fun expect(value: String) {
        val end = SystemClock.uptimeMillis() + 5000
        while (text() != value && SystemClock.uptimeMillis() < end) SystemClock.sleep(50)
        assertEquals(value, text())
    }

    private fun waitFor(what: String, condition: () -> Boolean) {
        val end = SystemClock.uptimeMillis() + 15000
        while (!condition()) {
            check(SystemClock.uptimeMillis() < end) { "Timed out waiting for $what" }
            SystemClock.sleep(50)
        }
    }
}
