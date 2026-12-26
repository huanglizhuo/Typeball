package com.clothpath.typeball.ime

import android.accessibilityservice.AccessibilityServiceInfo
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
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
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/** R14.1 在真实输入法里：普通输入框组词 → 收起键盘 → 再次聚焦同一输入框，拼音与候选回来。 */
@RunWith(AndroidJUnit4::class)
class KeptPinyinImeTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val automation = instrumentation.uiAutomation
    private val context = instrumentation.targetContext
    private val ime = "${context.packageName}/.ime.KeyboardService"
    private lateinit var previousIme: String
    private var restoreSoftKeyboard: () -> Any = {}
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
            flags = flags or AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS or
                AccessibilityServiceInfo.FLAG_REPORT_VIEW_IDS
        }
        previousLanguage = prefs.getString("clothtype.language", null)
        KeyboardSettings(context).language = InputLanguage.CHINESE
        previousIme = shell("settings get secure default_input_method")
        restoreSoftKeyboard = showSoftKeyboard(::shell)
        shell("ime enable $ime")
        shell("ime set $ime")
        activity = instrumentation.startActivitySync(
            Intent(context, FieldsActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                .putExtra("focus", "plain")
        ) as FieldsActivity
        field = activity.window.decorView.findViewWithTag("plain")
        var last = Rect()
        waitFor("keyboard") {
            val now = keyBounds("n") ?: run {
                instrumentation.runOnMainSync {
                    activity.getSystemService(InputMethodManager::class.java).showSoftInput(field, 0)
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
        prefs.edit().putString("clothtype.language", previousLanguage).commit()
    }

    @Test
    fun pinyinAndCandidatesReturnAfterHidingAndRefocusingSameField() {
        // 中文下空格直接上屏，避免组词时打空格；也给光标前留一点已存在文字。
        tapKey("space")
        tapKey("n")
        tapKey("i")
        waitFor("composing ni") { preeditText() == "ni" }
        val textBefore = fieldText()
        assertTrue(node { it.viewIdResourceName == "pinyin.candidate.0" && it.isVisibleToUser } != null)

        // 收起键盘并取消焦点，再聚焦同一个输入框。
        instrumentation.runOnMainSync {
            field.clearFocus()
            activity.getSystemService(InputMethodManager::class.java)
                .hideSoftInputFromWindow(field.windowToken, 0)
        }
        waitFor("keyboard hidden") { keyBounds("n") == null }

        val target = Rect().also { r -> instrumentation.runOnMainSync { field.getGlobalVisibleRect(r) } }
        touch(target)
        instrumentation.runOnMainSync {
            activity.getSystemService(InputMethodManager::class.java).showSoftInput(field, 0)
        }
        waitFor("restored preedit") { keyBounds("n") != null && preeditText() == "ni" }

        assertEquals("ni", preeditText())
        assertEquals(textBefore, fieldText())
        assertNotNull(node { it.viewIdResourceName == "pinyin.candidate.0" && it.isVisibleToUser })

        val dir = File(instrumentation.targetContext.filesDir, "keyboard-shots").apply { mkdirs() }
        val bitmap: Bitmap = automation.takeScreenshot()
        File(dir, "r14-ime-restored.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }

    private fun keyBounds(id: String): Rect? {
        val info = node { it.isVisibleToUser && it.viewIdResourceName == "mechanical.key.$id" } ?: return null
        return Rect().also { rect -> info.getBoundsInScreen(rect) }
    }

    private fun preeditText(): String? = node {
        it.isVisibleToUser && it.viewIdResourceName == "pinyin.preedit"
    }?.let { it.contentDescription?.toString() ?: it.text?.toString() }

    private fun fieldText(): String {
        var value = ""
        instrumentation.runOnMainSync { value = field.text.toString() }
        return value
    }

    private fun tapKey(id: String) {
        val target = waitBounds(id)
        touch(target)
    }

    private fun waitBounds(id: String): Rect {
        var found: Rect? = null
        waitFor("key $id") { keyBounds(id).also { found = it } != null }
        return found!!
    }

    private fun touch(target: Rect) {
        val down = SystemClock.uptimeMillis()
        inject(down, MotionEvent.ACTION_DOWN, target.exactCenterX(), target.exactCenterY())
        inject(down, MotionEvent.ACTION_UP, target.exactCenterX(), target.exactCenterY())
        SystemClock.sleep(120)
    }

    private fun inject(down: Long, action: Int, x: Float, y: Float) {
        val event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, x, y, 0)
        event.source = InputDevice.SOURCE_TOUCHSCREEN
        check(automation.injectInputEvent(event, true)) { "Touch at $x, $y not delivered" }
        event.recycle()
    }

    private fun find(node: AccessibilityNodeInfo?, matches: (AccessibilityNodeInfo) -> Boolean): AccessibilityNodeInfo? {
        if (node == null) return null
        if (matches(node)) return node
        for (i in 0 until node.childCount) find(node.getChild(i), matches)?.let { return it }
        return null
    }

    private fun node(matches: (AccessibilityNodeInfo) -> Boolean) =
        automation.windows.filter { it.type == AccessibilityWindowInfo.TYPE_INPUT_METHOD }
            .firstNotNullOfOrNull { find(it.root, matches) }

    private fun waitFor(what: String, condition: () -> Boolean) {
        val end = SystemClock.uptimeMillis() + 15_000
        while (!condition()) {
            check(SystemClock.uptimeMillis() < end) { "Timed out waiting for $what" }
            SystemClock.sleep(50)
        }
    }
}
