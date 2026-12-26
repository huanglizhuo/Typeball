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

/** End-to-end English candidate commit into real fields of the debug FieldsActivity host. */
@RunWith(AndroidJUnit4::class)
class EnglishCandidateImeTest {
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
        for (key in listOf("clothtype.language", "clothtype.animateCompletions", "clothtype.automaticWordSpace")) {
            savedPrefs[key] = if (prefs.contains(key)) prefs.getAll()[key] else null
        }
        settings.language = InputLanguage.ENGLISH
        settings.animatesCompletions = true
        settings.automaticWordSpace = true

        previousIme = shell("settings get secure default_input_method")
        restoreSoftKeyboard = showSoftKeyboard(::shell)
        shell("ime enable $ime")
        shell("ime set $ime")
        openHost("plain")
    }

    private fun openHost(focus: String) {
        if (::activity.isInitialized) instrumentation.runOnMainSync { activity.finish() }
        activity = instrumentation.startActivitySync(
            Intent(context, FieldsActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                .putExtra("focus", focus)
        ) as FieldsActivity
        field = activity.window.decorView.findViewWithTag(focus)
        var last = Rect()
        waitFor("keyboard") {
            val now = bounds("q") ?: run {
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
    fun englishCandidateIsCompleteAtFirstReadAfterTap() {
        for (key in listOf("p", "o", "c")) tap(key)
        val (candidate, label) = candidateSlot("pocket")
        screenshot("android-01-before-candidate.png")
        val changes = java.util.concurrent.CopyOnWriteArrayList<String>()
        val watcher = object : android.text.TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
            override fun afterTextChanged(s: android.text.Editable?) {
                changes.add(s?.toString() ?: "")
            }
        }
        instrumentation.runOnMainSync { field.addTextChangedListener(watcher) }
        try {
            injectTouch(candidate, postDelayMs = 0)
            // Poll host text directly at ~0/50/115 ms after the touch reaches the main thread.
            val first = text()
            SystemClock.sleep(50)
            val at50 = text()
            SystemClock.sleep(65)
            val at115 = text()
            assertEquals(label.lowercase() + " ", first.lowercase())
            assertEquals(label.length + 1, first.length)
            assertEquals(first, at50)
            assertEquals(first, at115)
            screenshot("android-01-after-candidate.png")
            assertEquals("候选点选只产生一次完整文本变更，中间没有任何半词状态", listOf(first), changes.toList())
            val trace = com.clothpath.typeball.core.KeyboardPerfTrace.snapshot()
            val touchAt = trace.lastOrNull { it.event == com.clothpath.typeball.core.KeyboardPerfEvent.TOUCH }?.time
            val commitAt = trace.lastOrNull { it.event == com.clothpath.typeball.core.KeyboardPerfEvent.TEXT_COMMIT }?.time
            if (touchAt != null && commitAt != null) {
                val handlerMs = (commitAt - touchAt) * 1000.0
                println("01_IME_CANDIDATE_COMMIT_MS=$handlerMs")
                assertTrue("handler commit took ${handlerMs} ms", handlerMs in 0.0..50.0)
            }
        } finally {
            instrumentation.runOnMainSync { field.removeTextChangedListener(watcher) }
        }
    }

    @Test
    fun candidateTapThenImmediateFieldSwitchDoesNotWriteIntoNewField() {
        for (key in listOf("p", "o", "c")) tap(key)
        val (candidate, label) = candidateSlot("pocket")
        screenshot("android-01-before-candidate.png")
        injectTouch(candidate, postDelayMs = 0)
        val committedInFirst = text()
        assertEquals(label.lowercase() + " ", committedInFirst.lowercase())

        val urlField = activity.window.decorView.findViewWithTag<EditText>("url")
        instrumentation.runOnMainSync { urlField.requestFocus() }
        instrumentation.runOnMainSync {
            activity.getSystemService(android.view.inputmethod.InputMethodManager::class.java)
                .showSoftInput(urlField, 0)
        }
        SystemClock.sleep(400)
        assertEquals("", urlField.text.toString())
        assertEquals(committedInFirst, text())
    }

    @Test
    fun fieldsHostProvides04aFieldKindsAndPartialContext() {
        for (tag in listOf("plain", "multiline", "url", "email", "number", "password", "partial")) {
            val target = activity.window.decorView.findViewWithTag<EditText>(tag)
            assertTrue("$tag exists", target != null)
        }
        val partial = activity.window.decorView.findViewWithTag<EditText>("partial")
        instrumentation.runOnMainSync { partial.requestFocus() }
        instrumentation.runOnMainSync {
            activity.getSystemService(android.view.inputmethod.InputMethodManager::class.java)
                .showSoftInput(partial, 0)
        }
        SystemClock.sleep(500)
        for (key in listOf("p", "r", "e", "f", "i", "x", "p", "o", "c")) tap(key)
        assertEquals("prefixpoc", partial.text.toString())

        val pf = FieldsActivity.PartialField(context)
        pf.inputType = android.text.InputType.TYPE_CLASS_TEXT
        pf.setText("0123456789 prefix hel")
        pf.setSelection(pf.text.length)
        val info = android.view.inputmethod.EditorInfo().apply {
            inputType = pf.inputType
            initialSelStart = pf.selectionStart
            initialSelEnd = pf.selectionEnd
        }
        val connection = pf.onCreateInputConnection(info)!!
        val proxy = InputConnectionProxy(context) { connection }.apply { start(info, false) }
        assertTrue("proxy contextBefore should be at most 12 chars, was ${proxy.contextBefore}",
            (proxy.contextBefore?.length ?: 0) <= 12)
        SystemClock.sleep(200)
        screenshot("android-04a-fields-host.png")
    }

    private fun screenshot(name: String) {
        val dir = java.io.File(context.filesDir, "keyboard-shots").apply { mkdirs() }
        java.io.File(dir, name).outputStream().use {
            automation.takeScreenshot().compress(android.graphics.Bitmap.CompressFormat.PNG, 95, it)
        }
    }

    private fun candidateSlot(word: String): Pair<Rect, String> {
        var label = word
        val rect = waitForNode("candidate $word") {
            val ok = it.isVisibleToUser && it.isClickable &&
                (it.text?.toString() ?: it.contentDescription?.toString()).equals(word, ignoreCase = true)
            if (ok) label = (it.text?.toString() ?: it.contentDescription.toString())
            ok
        }
        return rect to label
    }

    private fun bounds(label: String): Rect? = node {
        it.viewIdResourceName == "mechanical.key.$label" && it.isVisibleToUser
    }?.let { Rect().also(it::getBoundsInScreen) }

    private fun tap(label: String) {
        val target = Rect().also { r -> waitFor("key $label") { bounds(label).also { found -> if (found != null) r.set(found) } != null } }
        touch(target)
    }

    private fun touch(target: Rect) = injectTouch(target, postDelayMs = 100)

    private fun injectTouch(target: Rect, postDelayMs: Long) {
        val down = SystemClock.uptimeMillis()
        inject(down, MotionEvent.ACTION_DOWN, target.exactCenterX(), target.exactCenterY())
        inject(down, MotionEvent.ACTION_UP, target.exactCenterX(), target.exactCenterY())
        if (postDelayMs > 0) SystemClock.sleep(postDelayMs)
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

    private fun find(node: AccessibilityNodeInfo?, matches: (AccessibilityNodeInfo) -> Boolean): AccessibilityNodeInfo? {
        if (node == null) return null
        if (matches(node)) return node
        for (i in 0 until node.childCount) find(node.getChild(i), matches)?.let { return it }
        return null
    }

    private fun node(matches: (AccessibilityNodeInfo) -> Boolean) =
        automation.windows.filter { it.type == AccessibilityWindowInfo.TYPE_INPUT_METHOD }
            .firstNotNullOfOrNull { find(it.root, matches) }

    private fun waitForNode(what: String, matches: (AccessibilityNodeInfo) -> Boolean): Rect {
        var found: AccessibilityNodeInfo? = null
        waitFor(what) { node(matches).also { found = it } != null }
        return Rect().also(found!!::getBoundsInScreen)
    }

    private fun waitFor(what: String, condition: () -> Boolean) {
        val end = SystemClock.uptimeMillis() + 15000
        while (!condition()) {
            check(SystemClock.uptimeMillis() < end) { "Timed out waiting for $what" }
            SystemClock.sleep(50)
        }
    }
}
