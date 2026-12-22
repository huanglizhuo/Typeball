package com.clothpath.typeball.ime

import android.accessibilityservice.AccessibilityServiceInfo
import android.content.Context
import android.content.Intent
import android.graphics.Rect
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
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.data.KeyboardSettings
import org.junit.After
import org.junit.Assert.assertEquals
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
    private val prefs = context.getSharedPreferences(KeyboardSettings.SUITE_NAME, Context.MODE_PRIVATE)
    private var previousLanguage: String? = null
    private lateinit var activity: FieldsActivity
    private lateinit var field: EditText

    private fun shell(command: String): String =
        ParcelFileDescriptor.AutoCloseInputStream(automation.executeShellCommand(command))
            .use { String(it.readBytes()).trim() }

    @Before
    fun showKeyboard() {
        automation.serviceInfo = automation.serviceInfo.apply {
            flags = flags or AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS
        }
        // The default follows the device's language; these tests start from English.
        previousLanguage = prefs.getString("clothtype.language", null)
        KeyboardSettings(context).language = InputLanguage.ENGLISH
        previousIme = shell("settings get secure default_input_method")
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
        tap("切换中英文")
        try {
            tap("n")
            tap("i")
            tap("space")
            expect("你")
        } finally {
            tap("切换中英文")
        }
    }

    private fun find(node: AccessibilityNodeInfo?, label: String): AccessibilityNodeInfo? {
        if (node == null) return null
        if (node.contentDescription?.toString().equals(label, ignoreCase = true)) return node
        for (i in 0 until node.childCount) find(node.getChild(i), label)?.let { return it }
        return null
    }

    private fun bounds(label: String): Rect? = automation.windows
        .filter { it.type == AccessibilityWindowInfo.TYPE_INPUT_METHOD }
        .firstNotNullOfOrNull { find(it.root, label) }
        ?.let { node -> Rect().also(node::getBoundsInScreen) }

    private fun tap(label: String) {
        var target: Rect? = null
        waitFor("key $label") { bounds(label).also { target = it } != null }
        val down = SystemClock.uptimeMillis()
        for (action in listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
            val event = MotionEvent.obtain(
                down, SystemClock.uptimeMillis(), action, target!!.exactCenterX(), target!!.exactCenterY(), 0
            )
            event.source = InputDevice.SOURCE_TOUCHSCREEN
            check(automation.injectInputEvent(event, true)) { "Touch on $label not delivered" }
            event.recycle()
        }
        SystemClock.sleep(100)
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
