package com.clothpath.typeball.host

import com.clothpath.typeball.R
import android.app.AlertDialog
import android.os.Bundle
import android.text.SpannableString
import android.text.Spanned
import android.text.method.LinkMovementMethod
import android.text.style.ClickableSpan
import android.view.View
import android.view.ViewGroup
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.clothpath.typeball.data.Engines
import com.clothpath.typeball.data.KeyboardSettings
import com.clothpath.typeball.keyboard.MachineSettingsView

/** SettingsViewController, without the height calibration. */
class SettingsActivity : WorkbenchActivity() {
    private lateinit var controls: MachineSettingsView
    private lateinit var settings: KeyboardSettings

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        settings = KeyboardSettings(this)
        controls = MachineSettingsView(
            this, inApp = true,
            MachineSettingsView.Appearance(
                page = WorkbenchStyle.page(this), paper = WorkbenchStyle.paper(this), ink = WorkbenchStyle.ink(this),
                muted = WorkbenchStyle.muted(this), rule = WorkbenchStyle.line(this), action = WorkbenchStyle.action(this),
                accent = WorkbenchStyle.redInk(this), keyFace = WorkbenchStyle.keyFace(this), keyInk = WorkbenchStyle.keyInk
            )
        )
        controls.onLanguage = { settings.language = it }
        controls.onTheme = {
            settings.theme = it
            // The keyboard reads the theme when it next appears; this page is rebuilt now.
            recreate()
        }
        controls.onAutoSpace = { settings.automaticWordSpace = it }
        controls.onAutoCorrect = { settings.autoCorrect = it }
        controls.onMode = { settings.animatesCompletions = it }
        controls.onSound = { settings.setSoundEnabled(it) }
        controls.onHaptics = { settings.setHapticsEnabled(it) }
        controls.onKeyPreview = { settings.setKeyPreviewEnabled(it) }
        controls.onHoldForSymbols = { settings.setHoldForSymbols(it) }
        controls.onLearnsWords = { settings.learnsWords = it }
        controls.onFuzzyPinyin = { settings.fuzzyPinyin = it }
        // The keyboard applies both when it next appears; clearing needs the engine now.
        Engines.load(this) {}
        controls.onClearLearnedWords = { Engines.pinyin?.clearLearnedWords() == true }
        controls.setHint(hint)
        linkLicences(controls)

        val bar = NavigationBar(this, getString(R.string.settings))
        bar.addBack { finish() }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(bar)
            addView(controls, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f).apply {
                // Content at most 560 wide.
                val extra = resources.displayMetrics.widthPixels - dp(560 + 48)
                if (extra > 0) {
                    marginStart = extra / 2
                    marginEnd = extra / 2
                }
            })
            WorkbenchStyle.fitSafeArea(this)
        })
        savedInstanceState?.getInt(SCROLL)?.let { y -> scroll()?.let { it.post { it.scrollTo(0, y) } } }
    }

    override fun onResume() {
        super.onResume()
        settings.reload()
        controls.display(settings)
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putInt(SCROLL, scroll()?.scrollY ?: 0)
    }

    private fun scroll() = find(controls) { it is ScrollView }

    private fun find(view: View, matches: (View) -> Boolean): View? {
        if (matches(view)) return view
        if (view !is ViewGroup) return null
        return (0 until view.childCount).firstNotNullOfOrNull { find(view.getChildAt(it), matches) }
    }

    private val hint get() = getString(R.string.settings_footer, getString(R.string.licences))

    /** The footer's last words open the licence texts. */
    private fun linkLicences(root: View) {
        val footer = find(root) { it is TextView && it.text.toString() == hint } as? TextView ?: return
        val text = SpannableString(hint)
        // UIKit's line box for a 13 pt footer.
        WorkbenchStyle.lineBox(text, 16f / 13f)
        val licences = getString(R.string.licences)
        val start = hint.lastIndexOf(licences)
        text.setSpan(object : ClickableSpan() {
            override fun onClick(widget: View) = showLicences()
        }, start, start + licences.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        footer.text = text
        footer.setLinkTextColor(WorkbenchStyle.action(this))
        footer.highlightColor = 0
        footer.movementMethod = LinkMovementMethod.getInstance()
    }

    private fun showLicences() {
        val text = listOf("NOTICES", "licenses").flatMap { folder ->
            assets.list(folder).orEmpty().map { "$folder/$it" }
        }.joinToString("\n\n————\n\n") { path ->
            path.substringAfter('/') + "\n\n" + assets.open(path).bufferedReader().use { it.readText() }
        }
        val theme = if (WorkbenchStyle.isDark(this)) android.R.style.Theme_Material_Dialog_Alert
        else android.R.style.Theme_Material_Light_Dialog_Alert
        AlertDialog.Builder(this, theme).setTitle(R.string.licences).setMessage(text).setPositiveButton(R.string.done, null).show()
    }

    private companion object {
        const val SCROLL = "scroll"
    }
}
