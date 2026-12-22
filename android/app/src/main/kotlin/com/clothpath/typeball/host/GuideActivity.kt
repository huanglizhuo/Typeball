package com.clothpath.typeball.host

import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Bundle
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.inputmethod.InputMethodManager
import android.widget.FrameLayout
import android.widget.LinearLayout
import androidx.core.view.ViewCompat
import com.clothpath.typeball.R

/** GuideViewController, with the Android steps: enable the input method, then switch to it. */
class GuideActivity : WorkbenchActivity() {
    private lateinit var open: WorkbenchStyle.PrimaryButton

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val muted = WorkbenchStyle.muted(this)
        val heading = WorkbenchStyle.title(this, "启用键盘")
        val introduction = WorkbenchStyle.text(this, "让 ClothType 出现在其他 App 的输入法列表中。", 15f, color = muted)
        val steps = listOf(
            "启用 ClothType" to "点下方按钮打开系统输入法设置，开启 ClothType，并确认系统的提示。",
            "切换到 ClothType" to "返回这里点「选择输入法」，或在打开键盘后点导航栏的键盘图标，选择 ClothType。",
            "试打一行英文" to "确认键帽和候选栏已切换，再开始输入。"
        )
        val instructions = mutableListOf<View>()
        steps.forEachIndexed { index, (title, description) ->
            if (index > 0) instructions.add(WorkbenchStyle.rule(this))
            instructions.add(stepRow(index + 1, title, description))
        }

        open = WorkbenchStyle.primary(this, "打开系统设置", R.drawable.ic_arrow_up_right)
        open.tag = "guide.openSettings"
        open.setOnClickListener { openSystemSettings() }
        val deck = WorkbenchStyle.column(this, listOf(open), padding = floatArrayOf(13f, 13f, 13f, 13f))
        deck.setBackgroundColor(WorkbenchStyle.deck(this))
        val sheet = WorkbenchStyle.column(
            this,
            listOf(
                WorkbenchStyle.paperCard(this, instructions, 14f),
                WorkbenchStyle.rule(this, WorkbenchStyle.ribbon, 5f), deck
            ),
            0f, corner = 18f
        )
        sheet.setBackgroundColor(WorkbenchStyle.paper(this))

        val privacy = WorkbenchStyle.text(this, "键盘不记录或上传输入内容，英文候选在设备上完成。", 13f, color = muted)
        val stack = WorkbenchStyle.column(this, listOf(heading, introduction, sheet, privacy), 13f)
        (sheet.layoutParams as LinearLayout.LayoutParams).topMargin = dp(22)

        val body = FrameLayout(this)
        WorkbenchStyle.place(stack, body)
        val bar = NavigationBar(this, "启用指南")
        bar.addBack { finish() }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(bar)
            addView(body, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
            WorkbenchStyle.fitSafeArea(this)
        })
    }

    private fun stepRow(number: Int, title: String, description: String): LinearLayout {
        val badge = WorkbenchStyle.text(this, number.toString(), 14f, WorkbenchStyle.Weight.SEMIBOLD, WorkbenchStyle.action(this))
        badge.gravity = Gravity.CENTER
        badge.background = WorkbenchStyle.Rounded(WorkbenchStyle.tile(this), dp(8f))
        badge.minimumHeight = dp(31)
        badge.minHeight = dp(31)
        val heading = WorkbenchStyle.text(this, title, 16f, WorkbenchStyle.Weight.SEMIBOLD)
        ViewCompat.setAccessibilityHeading(heading, true)
        val detail = WorkbenchStyle.text(this, description, 14f, color = WorkbenchStyle.muted(this))
        val copy = WorkbenchStyle.column(this, listOf(heading, detail), 5f)
        return LinearLayout(this).apply {
            isBaselineAligned = false
            addView(badge, LinearLayout.LayoutParams(dp(31), LinearLayout.LayoutParams.WRAP_CONTENT))
            addView(copy, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply { marginStart = dp(12) })
        }
    }

    override fun onResume() {
        super.onResume()
        refresh()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) refresh()
    }

    /** The one button does the next step. */
    private fun refresh() {
        val choose = KeyboardStatus.of(this) == KeyboardStatus.ENABLED
        open.title = if (choose) "选择输入法" else "打开系统设置"
        open.setIcon(if (choose) R.drawable.ic_arrow_right else R.drawable.ic_arrow_up_right)
    }

    private fun openSystemSettings() {
        if (KeyboardStatus.of(this) == KeyboardStatus.ENABLED) {
            getSystemService(InputMethodManager::class.java).showInputMethodPicker()
            return
        }
        try {
            startActivity(Intent(Settings.ACTION_INPUT_METHOD_SETTINGS))
        } catch (_: ActivityNotFoundException) {
            startActivity(Intent(Settings.ACTION_SETTINGS))
        }
    }
}
