package com.clothpath.typeball.keyboard

import android.graphics.Bitmap
import android.view.View
import android.view.ViewGroup
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.core.KeyboardLayout
import com.clothpath.typeball.core.KeyboardPage
import com.clothpath.typeball.core.KeyboardTheme
import com.clothpath.typeball.core.ShiftState
import com.clothpath.typeball.typeball.SelectricElement
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/**
 * Saves one screenshot per keyboard state to files/keyboard-shots, the same states as the
 * iOS reference shots. Run at `wm size 1170x2532; wm density 480` to compare.
 */
@RunWith(AndroidJUnit4::class)
class KeyboardScreenshotTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val directory = File(instrumentation.targetContext.filesDir, "keyboard-shots").apply { mkdirs() }

    private fun KeyboardHost.shot(name: String) {
        idle(1500)
        run { File(directory, "$name.txt").writeText(frames(root)) }
        val bitmap = instrumentation.uiAutomation.takeScreenshot()
        File(directory, "$name.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }

    /** "label left top right bottom" in screen pixels, for scripts/compare.py. */
    private fun frames(view: View, out: StringBuilder = StringBuilder()): String {
        if (!view.isShown) return out.toString()
        fun line(label: String, left: Int, top: Int, width: Int, height: Int) {
            out.append("$label $left $top ${left + width} ${top + height}\n")
        }
        val at = IntArray(2).also(view::getLocationOnScreen)
        if (view is MechanicalKeyboardView) {
            for (id in view.rows.flatten().map { it.id } + "language") {
                val r = view.keyFrame(id) ?: continue
                line("key.$id", at[0] + r.left, at[1] + r.top, r.width(), r.height())
            }
        }
        if (view is SelectricElement) line("typeball", at[0], at[1], view.width, view.height)
        else if (view is ViewGroup) for (i in 0 until view.childCount) frames(view.getChildAt(i), out)
        else {
            val text = (view as? LabelView)?.text?.replace(" ", "_")
            val kind = view.javaClass.simpleName.ifEmpty { "view" }
            line(if (text.isNullOrEmpty()) kind else "label.$text", at[0], at[1], view.width, view.height)
        }
        return out.toString()
    }

    private fun KeyboardHost.state(name: String, height: Float = 324f, setUp: (TypistKeyboardContainerView) -> Unit) {
        val view = container(height)
        run { setUp(view) }
        shot(name)
    }

    @Test
    fun everyState() = KeyboardHost().use { host ->
        host.idle(1500)
        host.state("letters") {}
        host.state("numbers") { it.setRows(KeyboardLayout.rows(KeyboardPage.NUMBERS)) }
        host.state("symbols") { it.setRows(KeyboardLayout.rows(KeyboardPage.SYMBOLS)) }
        host.state("shift") { it.setShiftState(ShiftState.ONE_SHOT) }
        host.state("locked") {
            it.setRows(KeyboardLayout.rows(KeyboardPage.LETTERS, shiftLocked = true))
            it.setShiftState(ShiftState.LOCKED)
        }
        val slots = listOf(3, 19, 30, 31)
        host.state("pressed") { it.keyboardView.renderDepths(slots.associateWith { 1f }) }
        host.state("half") { it.keyboardView.renderDepths(slots.associateWith { 0.5f }) }
        host.state("undo") {
            it.setCandidateItems(
                listOf("the", "that", "this").map { w -> com.clothpath.typeball.core.CandidateItem(w, 0, w) }, "hel"
            )
            it.showCandidateUndo("撤销") {}
        }
        host.state("pinyin") {
            it.showsGlobe = false
            it.setLanguage(InputLanguage.CHINESE)
            it.setPinyin("ni hao", PINYIN, false)
        }
        host.state("grid") {
            it.showsGlobe = false
            it.setLanguage(InputLanguage.CHINESE)
            it.setPinyin("ni hao", (1..8).flatMap { PINYIN }, true)
            it.setCandidateGrid(true)
        }
        host.state("cursor") { it.showCursorMode(true) }
        // The Android service without a switch key: the language key takes the globe's socket.
        host.state("english") { it.showsGlobe = false }
        host.state("hidden") {
            it.showsGlobe = false
            it.showsLanguageKey = false
        }
        host.state("compact", height = 162f) { it.setPinyin("ni hao", PINYIN, false) }
        host.state("dock") { it.systemDock = true }
        host.state("returnlight") {
            it.applyAppearance(FakeSettings(KeyboardTheme.LIGHT))
            it.setReturnFace("搜索")
        }
        host.state("returndark") {
            it.applyAppearance(FakeSettings(KeyboardTheme.DARK))
            it.setReturnFace("下一项")
        }
        host.state("returnprev") {
            it.applyAppearance(FakeSettings(KeyboardTheme.LIGHT))
            it.setReturnFace("上一项")
        }
        for ((name, theme) in listOf("settings" to KeyboardTheme.LIGHT, "settingsdark" to KeyboardTheme.DARK)) {
            host.state(name) {
                it.applyAppearance(FakeSettings(theme))
                it.setSettingsPanel(visible = true)
                // The iOS reference shot keeps the default theme selected.
                it.panel!!.display(FakeSettings(KeyboardTheme.SYSTEM))
            }
        }
        for ((name, dark) in listOf("app" to false, "appdark" to true)) {
            host.run {
                fun c(light: Int, night: Int) = rgb(if (dark) night else light)
                val view = MachineSettingsView(
                    host.activity, inApp = true,
                    appearance = MachineSettingsView.Appearance(
                        page = c(0xFFF9EB, 0x171F23), paper = c(0xF7EFDC, 0x302C28), ink = c(0x211D2E, 0xFAF0DF),
                        muted = c(0x52473D, 0xC9BCAB), rule = c(0xDCCCA8, 0x51493F), action = c(0x07565D, 0xAEE5DF),
                        accent = c(0xAC3324, 0xFF9A89), keyFace = c(0xC1E1DD, 0xAEE5DF), keyInk = rgb(0x103B40)
                    )
                )
                view.display(FakeSettings(KeyboardTheme.SYSTEM))
                view.setHint("这些偏好与键盘扩展共享。\n\n扩展播放音效需要完全访问。中英文联想都在设备上完成。")
                // Below the 47 pt status bar area, as the iOS reference.
                val density = view.resources.displayMetrics.density
                host.add(view, host.root.height - (47 * density).toInt())
                host.root.setBackgroundColor(c(0xFFF9EB, 0x171F23))
            }
            host.shot(name)
        }
        // 放最后：另一个 Activity 会把 KeyboardHost 挤到后台，结束后再截图会拍到桌面。
        val scenario = androidx.test.core.app.ActivityScenario.launch(com.clothpath.typeball.host.SettingsActivity::class.java)
        scenario.onActivity { }
        Thread.sleep(600)
        val bitmap = instrumentation.uiAutomation.takeScreenshot()
        File(directory, "settingsactivity.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        scenario.close()
    }

    /** Phone landscape. Run at `wm size 2532x1170`; skipped on a portrait display. */
    @Test
    fun landscape() = KeyboardHost().use { host ->
        assumeTrue(host.activity.resources.displayMetrics.run { widthPixels > heightPixels })
        host.idle(1500)
        host.state("land", height = 164f) {}
        host.state("landgrid", height = 164f) {
            it.showsGlobe = false
            it.setLanguage(InputLanguage.CHINESE)
            it.setPinyin("ni hao", (1..8).flatMap { PINYIN }, true)
            it.setCandidateGrid(true)
        }
        host.state("landset", height = 164f) {
            it.applyAppearance(FakeSettings(KeyboardTheme.LIGHT))
            it.setSettingsPanel(visible = true)
            it.panel!!.display(FakeSettings(KeyboardTheme.SYSTEM))
        }
        host.state("landreturn", height = 164f) { it.setReturnFace("发送") }
        host.state("landreturnnext", height = 164f) { it.setReturnFace("下一项") }
    }

    private companion object {
        val PINYIN = listOf("你好", "拟好", "你", "呢", "尼", "泥", "逆", "倪", "妮")
    }
}
