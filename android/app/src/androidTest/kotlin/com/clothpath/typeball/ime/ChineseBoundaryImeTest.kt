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
import android.widget.EditText
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.data.KeyboardSettings
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/** 中文后接英文补全、候选栏成对符号与顿号键的真实 IME 端到端验证。 */
@RunWith(AndroidJUnit4::class)
class ChineseBoundaryImeTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val automation = instrumentation.uiAutomation
    private val context = instrumentation.targetContext
    private val ime = "${context.packageName}/.ime.KeyboardService"
    private lateinit var previousIme: String
    private var restoreSoftKeyboard: () -> Any = {}
    private val prefs = context.getSharedPreferences(KeyboardSettings.SUITE_NAME, Context.MODE_PRIVATE)
    private val savedPrefs = HashMap<String, Any?>()
    private lateinit var activity: FieldsActivity
    private lateinit var field: EditText

    private fun shell(command: String): String =
        ParcelFileDescriptor.AutoCloseInputStream(automation.executeShellCommand(command))
            .use { String(it.readBytes()).trim() }

    @Before
    fun showKeyboard() {
        automation.serviceInfo = automation.serviceInfo.apply {
            flags = flags or AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS or
                AccessibilityServiceInfo.FLAG_REPORT_VIEW_IDS
        }
        val settings = KeyboardSettings(context)
        for (key in listOf("clothtype.language", "clothtype.automaticWordSpace")) {
            savedPrefs[key] = if (prefs.contains(key)) prefs.getAll()[key] else null
        }
        settings.language = InputLanguage.CHINESE
        settings.automaticWordSpace = false

        previousIme = shell("settings get secure default_input_method")
        restoreSoftKeyboard = showSoftKeyboard(::shell)
        shell("ime enable $ime")
        shell("ime set $ime")
        openHost()
    }

    private fun openHost() {
        activity = instrumentation.startActivitySync(
            Intent(context, FieldsActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                .putExtra("focus", "plain")
        ) as FieldsActivity
        field = activity.window.decorView.findViewWithTag("plain")
        var last = Rect()
        waitFor("keyboard") {
            val now = keyBounds("numbers") ?: run {
                instrumentation.runOnMainSync {
                    field.requestFocus()
                    activity.getSystemService(android.view.inputmethod.InputMethodManager::class.java)
                        .showSoftInput(field, 0)
                }
                SystemClock.sleep(400)
                return@waitFor false
            }
            (now == last).also { last = now; SystemClock.sleep(300) }
        }
    }

    @After
    fun restore() {
        if (::activity.isInitialized) instrumentation.runOnMainSync { activity.finish() }
        shell("ime set $previousIme")
        restoreSoftKeyboard()
        val edit = prefs.edit()
        for ((key, value) in savedPrefs) {
            when (value) {
                null -> edit.remove(key)
                is String -> edit.putString(key, value)
                is Boolean -> edit.putBoolean(key, value)
            }
        }
        edit.commit()
    }

    @Test
    fun chinesePairShortcutAndDunhaoKeyInRealField() {
        tapKey("numbers")
        tapBarItem("\u300A\u300B")
        assertEquals("\u300A\u300B", text())
        assertEquals(1, selectionStart())
        tapKey("\u3001")
        assertEquals("\u300A\u3001\u300B", text())
        assertEquals(2, selectionStart())
        tapKey("letters")
        tapKey("n")
        tapKey("i")
        tapKey("space")
        assertEquals("\u300A\u3001\u4F60\u300B", text())
    }

    @Test
    fun englishCompletionAfterChineseOnlyReplacesEnglishPrefix() {
        instrumentation.runOnMainSync {
            field.setText("你好")
            field.setSelection(2)
        }
        SystemClock.sleep(300)
        tapKey("language")
        for (key in listOf("h", "e", "l")) tapKey(key)
        assertEquals("你好hel", text())
        assertTrue("候选栏当前词槽显示 hel", waitForOptionalNode("hel") != null)
        val completion = waitForOptionalNode { node ->
            val label = node.text?.toString() ?: node.contentDescription?.toString()
            node.isClickable && label != null && label.length > 3 && label.startsWith("hel")
        } ?: throw AssertionError("no completion candidate for hel")
        val label = (completion.text ?: completion.contentDescription).toString()
        injectTouch(Rect().also(completion::getBoundsInScreen))
        assertEquals("你好$label", text())
    }

    private fun tapBarItem(label: String) {
        val rect = Rect().also { target ->
            waitFor("bar item $label") {
                findBarNode { it.isClickable && (it.text?.toString() ?: it.contentDescription?.toString()) == label }
                    ?.let { it.getBoundsInScreen(target); true } ?: false
            }
        }
        injectTouch(rect)
    }

    private fun waitForOptionalNode(text: String): AccessibilityNodeInfo? =
        waitForOptionalNode { it.text?.toString() == text || it.contentDescription?.toString() == text }

    private fun waitForOptionalNode(matches: (AccessibilityNodeInfo) -> Boolean): AccessibilityNodeInfo? {
        var found: AccessibilityNodeInfo? = null
        val end = SystemClock.uptimeMillis() + 8000
        while (SystemClock.uptimeMillis() < end) {
            found = findBarNode(matches)
            if (found != null) return found
            SystemClock.sleep(100)
        }
        return null
    }

    private fun findBarNode(matches: (AccessibilityNodeInfo) -> Boolean): AccessibilityNodeInfo? {
        fun find(node: AccessibilityNodeInfo?): AccessibilityNodeInfo? {
            if (node == null) return null
            if (matches(node)) return node
            for (i in 0 until node.childCount) find(node.getChild(i))?.let { return it }
            return null
        }
        return automation.windows.filter { it.type == AccessibilityWindowInfo.TYPE_INPUT_METHOD }
            .firstNotNullOfOrNull { find(it.root) }
    }

    private fun keyBounds(id: String): Rect? {
        var rect: Rect? = null
        fun find(node: AccessibilityNodeInfo?) {
            if (node == null || rect != null) return
            if (node.viewIdResourceName == "mechanical.key.$id" && node.isVisibleToUser) {
                rect = Rect().also(node::getBoundsInScreen)
                return
            }
            for (i in 0 until node.childCount) find(node.getChild(i))
        }
        for (window in automation.windows) if (window.type == AccessibilityWindowInfo.TYPE_INPUT_METHOD) find(window.root)
        return rect
    }

    private fun tapKey(id: String) {
        var rect: Rect? = null
        waitFor("key $id") { keyBounds(id).also { if (it != null) rect = it } != null }
        injectTouch(rect!!)
    }

    private fun text(): String {
        var value = ""
        instrumentation.runOnMainSync { value = field.text.toString() }
        return value
    }

    private fun selectionStart(): Int {
        var value = -1
        instrumentation.runOnMainSync { value = field.selectionStart }
        return value
    }

    private fun injectTouch(target: Rect) {
        val down = SystemClock.uptimeMillis()
        for (action in listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
            val event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, target.exactCenterX(), target.exactCenterY(), 0)
            event.source = InputDevice.SOURCE_TOUCHSCREEN
            check(automation.injectInputEvent(event, true)) { "Touch not delivered" }
            event.recycle()
        }
        SystemClock.sleep(200)
    }

    private fun waitFor(what: String, condition: () -> Boolean) {
        val end = SystemClock.uptimeMillis() + 15000
        while (!condition()) {
            check(SystemClock.uptimeMillis() < end) { "Timed out waiting for $what" }
            SystemClock.sleep(100)
        }
    }
}
