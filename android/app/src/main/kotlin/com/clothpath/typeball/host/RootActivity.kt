package com.clothpath.typeball.host

import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.graphics.Typeface
import android.os.Bundle
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.InputMethodManager
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import com.clothpath.typeball.R
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.data.KeyboardSettings
import kotlin.math.min

/** Whether the keyboard is enabled, and whether it is the current one. */
internal enum class KeyboardStatus {
    DISABLED, ENABLED, SELECTED;

    companion object {
        fun of(context: Context): KeyboardStatus {
            val manager = context.getSystemService(InputMethodManager::class.java)
            val mine = manager.enabledInputMethodList.firstOrNull { it.packageName == context.packageName }
                ?: return DISABLED
            val current = Settings.Secure.getString(context.contentResolver, Settings.Secure.DEFAULT_INPUT_METHOD)
            return if (current == mine.id) SELECTED else ENABLED
        }
    }
}

/** RootViewController: the workbench home, behind the launch animation on a cold start. */
class RootActivity : WorkbenchActivity() {
    private lateinit var guide: WorkbenchRow
    private lateinit var preview: WorkbenchStyle.Label

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val screen = FrameLayout(this)
        screen.addView(home())
        setContentView(screen)
        if (LaunchAnimationView.shouldStart()) launchOver(screen)
    }

    private fun launchOver(screen: FrameLayout) {
        val bars = WindowCompat.getInsetsController(window, window.decorView)
        // The launch background is light in both appearances.
        bars.isAppearanceLightStatusBars = true
        bars.isAppearanceLightNavigationBars = true
        lateinit var launch: LaunchAnimationView
        launch = LaunchAnimationView(this, {
            screen.removeView(launch)
            WorkbenchStyle.style(this)
        })
        screen.addView(launch)
    }

    /** A stalled or hidden launch animation is over once the app leaves the screen. */
    override fun onStop() {
        super.onStop()
        val screen = findViewById<ViewGroup>(android.R.id.content).getChildAt(0) as? ViewGroup ?: return
        for (i in 0 until screen.childCount) (screen.getChildAt(i) as? LaunchAnimationView)?.finish()
    }

    private fun home(): View {
        val heading = WorkbenchStyle.title(this, getString(R.string.home_title))
        val language = WorkbenchStyle.text(this, getString(R.string.home_languages), 13f, WorkbenchStyle.Weight.SEMIBOLD, WorkbenchStyle.muted(this))
        val header = LinearLayout(this).apply {
            addView(heading, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(language, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(12)
            })
        }

        preview = WorkbenchStyle.text(this, "", 27f).apply {
            typeface = Typeface.MONOSPACE
            // SF Mono's advance is a little wider than the Android monospace face.
            textScaleX = 1.04f
        }
        val caption = WorkbenchStyle.text(this, getString(R.string.home_sample_caption), 13f, WorkbenchStyle.Weight.SEMIBOLD, WorkbenchStyle.redInk(this))
        val sheet = WorkbenchStyle.column(this, listOf(caption, preview), 16f, floatArrayOf(22f, 23f, 22f, 24f))
        sheet.setBackgroundColor(WorkbenchStyle.paper(this))
        sheet.minimumHeight = dp(223)

        val start = WorkbenchStyle.primary(this, getString(R.string.home_start))
        ViewCompat.setStateDescription(start, getString(R.string.home_start_state))
        start.tag = "home.try"
        start.setOnClickListener { open("TrialActivity") }
        val chassis = WorkbenchStyle.column(this, listOf(start), padding = floatArrayOf(13f, 13f, 13f, 13f))
        chassis.setBackgroundColor(WorkbenchStyle.deck(this))
        val machine = WorkbenchStyle.column(
            this, listOf(sheet, WorkbenchStyle.rule(this, WorkbenchStyle.ribbon, 6f), chassis), 0f, corner = 20f
        )

        guide = WorkbenchRow(this, getString(R.string.guide_row), "", R.drawable.ic_keyboard)
        guide.tag = "home.guide"
        guide.setOnClickListener { open("GuideActivity") }
        val routes = WorkbenchStyle.column(this, listOf(WorkbenchStyle.rule(this), guide, WorkbenchStyle.rule(this)), 0f)
        val stack = WorkbenchStyle.column(this, listOf(header, machine, routes), 18f)
        (routes.layoutParams as LinearLayout.LayoutParams).topMargin = dp(27)

        val body = FrameLayout(this)
        WorkbenchStyle.place(stack, body)
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(navigationHeader())
            addView(body, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
            WorkbenchStyle.fitSafeArea(this)
        }
    }

    private fun navigationHeader(): NavigationBar {
        val logo = ImageView(this).apply {
            assets.open("WorkbenchBrand.png").use { setImageBitmap(BitmapFactory.decodeStream(it)) }
            scaleType = ImageView.ScaleType.FIT_CENTER
            WorkbenchStyle.clip(this, dp(10f))
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        val name = WorkbenchStyle.text(this, "ClothType", 25f, WorkbenchStyle.Weight.BOLD).apply {
            // A bar item: large text grows it only as far as the bar and the settings button allow.
            setTextSize(android.util.TypedValue.COMPLEX_UNIT_DIP, 25f * min(resources.configuration.fontScale, 1.3f))
            maxLines = 1
            ViewCompat.setAccessibilityHeading(this, true)
        }
        val brand = LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL
            addView(logo, LinearLayout.LayoutParams(dp(39), dp(39)))
            addView(name, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(9)
            })
        }
        val bar = NavigationBar(this)
        bar.add(brand, true)
        val settings = bar.glass(R.drawable.ic_gearshape, getString(R.string.settings), 25.7f) { open("SettingsActivity") }
        settings.tag = "home.settings"
        bar.add(settings, false, dp(44), dp(44))
        return bar
    }

    private fun open(activity: String) =
        startActivity(Intent().setClassName(this, "$packageName.host.$activity"))

    override fun onResume() {
        super.onResume()
        refreshStatus()
        // 设置页可能刚改过语言。
        preview.string =
            if (KeyboardSettings(this).language == InputLanguage.CHINESE) "你好，世界。\n打字机装在\n口袋里。"
            else "Hello, world.\nA typewriter\nin my pocket."
    }

    /** The input method picker is a dialog: it takes focus without pausing. */
    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) refreshStatus()
    }

    private fun refreshStatus() = guide.setDetail(
        when (KeyboardStatus.of(this)) {
            KeyboardStatus.DISABLED -> getString(R.string.status_disabled)
            KeyboardStatus.ENABLED -> getString(R.string.status_enabled)
            KeyboardStatus.SELECTED -> getString(R.string.status_selected)
        }
    )
}
