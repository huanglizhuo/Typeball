package com.clothpath.typeball.ime

import android.content.Context
import android.content.Intent
import android.content.res.Configuration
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
import org.junit.After
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/** Real KeyboardService rotation: keys stay usable and open panels are not torn down. */
@RunWith(AndroidJUnit4::class)
class LandscapeImeTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val automation = instrumentation.uiAutomation
    private val context = instrumentation.targetContext
    private val ime = "${context.packageName}/.ime.KeyboardService"
    private lateinit var previousIme: String
    private var restoreSoftKeyboard: () -> Any = {}
    private var savedUserRotationCmd = "free"
    private lateinit var activity: FieldsActivity
    private val liveActivities = mutableSetOf<FieldsActivity>()
    private val lifecycleCallbacks = object : android.app.Application.ActivityLifecycleCallbacks {
        override fun onActivityCreated(a: android.app.Activity, s: android.os.Bundle?) {
            if (a is FieldsActivity) liveActivities.add(a)
        }
        override fun onActivityDestroyed(a: android.app.Activity) {
            if (a is FieldsActivity) liveActivities.remove(a)
        }
        override fun onActivityStarted(a: android.app.Activity) = Unit
        override fun onActivityResumed(a: android.app.Activity) = Unit
        override fun onActivityPaused(a: android.app.Activity) = Unit
        override fun onActivityStopped(a: android.app.Activity) = Unit
        override fun onActivitySaveInstanceState(a: android.app.Activity, s: android.os.Bundle) = Unit
    }
    private lateinit var field: EditText

    private fun shell(command: String): String =
        ParcelFileDescriptor.AutoCloseInputStream(automation.executeShellCommand(command))
            .use { String(it.readBytes()).trim() }

    @Before
    fun showKeyboard() {
        automation.serviceInfo = automation.serviceInfo.apply {
            flags = flags or android.accessibilityservice.AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS or
                android.accessibilityservice.AccessibilityServiceInfo.FLAG_REPORT_VIEW_IDS
        }
        liveActivities.clear()
        (context.applicationContext as android.app.Application).registerActivityLifecycleCallbacks(lifecycleCallbacks)
        previousIme = shell("settings get secure default_input_method")
        savedUserRotationCmd = shell("wm user-rotation")
        restoreSoftKeyboard = showSoftKeyboard(::shell)
        shell("ime enable $ime")
        shell("ime set $ime")
        shell("wm user-rotation lock 0")
        SystemClock.sleep(600)
        activity = instrumentation.startActivitySync(
            Intent(context, FieldsActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK).putExtra("focus", "private")
        ) as FieldsActivity
        waitFor("portrait keyboard settled") {
            val r = keyBounds("q")
            if (r == null) {
                instrumentation.runOnMainSync {
                    val currentActivity = liveActivities.lastOrNull { !it.isDestroyed } ?: activity
                    val f = currentActivity.window.decorView.findViewWithTag<EditText>("private") ?: field
                    field = f
                    f.requestFocus()
                    currentActivity.getSystemService(InputMethodManager::class.java).showSoftInput(f, 0)
                }
                SystemClock.sleep(400)
                false
            } else {
                activity.resources.configuration.orientation == android.content.res.Configuration.ORIENTATION_PORTRAIT &&
                    r.width() < r.height()
            }
        }
        SystemClock.sleep(500)
    }

    @After
    fun restore() {
        (context.applicationContext as android.app.Application).unregisterActivityLifecycleCallbacks(lifecycleCallbacks)
        instrumentation.runOnMainSync {
            liveActivities.toList().forEach { if (!it.isDestroyed && !it.isFinishing) it.finish() }
        }
        shell("wm user-rotation $savedUserRotationCmd")
        shell("ime set $previousIme")
        restoreSoftKeyboard()
    }

    @Test
    fun keysStayShownAndCompactAcrossRotation() {
        val qPortrait = keyBounds("q")!!
        assertTrue(qPortrait.width() < qPortrait.height())
        shell("wm user-rotation lock 1")
        var qLand: Rect? = null
        waitFor("landscape compact key shown") {
            qLand = keyBounds("q")
            qLand != null && qLand!!.width() > qLand!!.height() &&
                qLand!!.height() < qPortrait.height() - 4 * context.resources.displayMetrics.density
        }
        shell("wm user-rotation lock 0")
        var qBack: Rect? = null
        waitFor("portrait key shape restored") {
            qBack = keyBounds("q")
            qBack != null && qBack!!.width() < qBack!!.height() &&
                kotlin.math.abs(qBack!!.height() - qPortrait.height()) <= 4
        }
        assertTrue(qBack != null)
    }

    @Test
    fun settingsPanelSurvivesRotationAndKeyboardHeightAdapts() {
        val gear = waitForNode("settings gear") {
            it.className?.toString() == "android.widget.ImageButton" && keyBounds("q") != null
        }
        touch(gear)
        val panelBackNode = { findNode { it.className?.toString() == "android.widget.ImageButton" && keyBounds("q") == null } }
        waitFor("settings panel open") { panelBackNode() != null }
        val backPortrait = Rect().also { panelBackNode()!!.getBoundsInScreen(it) }

        shell("wm user-rotation lock 1")
        var backLand = Rect()
        waitFor("landscape panel open and shorter") {
            val node = panelBackNode()
            if (node != null) node.getBoundsInScreen(backLand)
            node != null && backPortrait.top - backLand.top > 30 * context.resources.displayMetrics.density
        }

        shell("wm user-rotation lock 0")
        var backPortAgain = Rect()
        waitFor("portrait panel still open at original position") {
            val node = panelBackNode()
            if (node != null) node.getBoundsInScreen(backPortAgain)
            node != null && kotlin.math.abs(backPortAgain.top - backPortrait.top) < 8 * context.resources.displayMetrics.density
        }
        assertTrue(backPortrait.top - backLand.top > 0)
    }

    private fun imeWindows() = automation.windows.filter { it.type == AccessibilityWindowInfo.TYPE_INPUT_METHOD }

    private fun find(matches: (AccessibilityNodeInfo) -> Boolean, node: AccessibilityNodeInfo?): AccessibilityNodeInfo? {
        if (node == null) return null
        if (matches(node)) return node
        for (i in 0 until node.childCount) find(matches, node.getChild(i))?.let { return it }
        return null
    }

    private fun findNode(matches: (AccessibilityNodeInfo) -> Boolean): AccessibilityNodeInfo? =
        imeWindows().firstNotNullOfOrNull { find(matches, it.root) }

    private fun keyBounds(label: String): Rect? = findNode {
        it.viewIdResourceName?.startsWith("mechanical.key.") == true &&
            it.contentDescription?.toString().equals(label, ignoreCase = true)
    }?.let { Rect().also(it::getBoundsInScreen) }

    private fun waitForNode(what: String, matches: (AccessibilityNodeInfo) -> Boolean): Rect {
        var found: AccessibilityNodeInfo? = null
        waitFor(what) { findNode(matches).also { found = it } != null }
        return Rect().also(found!!::getBoundsInScreen)
    }

    private fun touch(target: Rect) {
        val down = SystemClock.uptimeMillis()
        for (action in intArrayOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
            val event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, target.exactCenterX(), target.exactCenterY(), 0)
            event.source = InputDevice.SOURCE_TOUCHSCREEN
            automation.injectInputEvent(event, true)
            event.recycle()
        }
        SystemClock.sleep(120)
    }

    private fun waitFor(what: String, condition: () -> Boolean) {
        val end = SystemClock.uptimeMillis() + 12000
        while (!condition()) {
            check(SystemClock.uptimeMillis() < end) {
                val d = shell("dumpsys input_method").lines()
                    .filter { it.contains("mInputShown=") || it.contains("mServedView=") || it.contains("mDecorViewVisible") || it.contains("mCurId=") }
                    .joinToString(" | ")
                "Timed out waiting for $what (q=${keyBounds("q")}) :: $d"
            }
            SystemClock.sleep(80)
        }
    }
}
