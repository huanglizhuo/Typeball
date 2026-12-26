package com.clothpath.typeball.host

import com.clothpath.typeball.R
import android.app.AlertDialog
import android.os.Bundle
import android.text.SpannableString
import android.text.Spanned
import android.text.method.LinkMovementMethod
import android.text.style.ClickableSpan
import android.view.View
import android.widget.LinearLayout
import android.widget.TextView
import com.clothpath.typeball.core.forgetKeptWords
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
        controls = MachineSettingsView(this, inApp = true)
        controls.actions.onLanguage = { settings.language = it }
        controls.actions.onTheme = {
            settings.theme = it
            // The keyboard reads the theme when it next appears; this page is rebuilt now.
            recreate()
        }
        controls.actions.onAutoSpace = { settings.automaticWordSpace = it }
        controls.actions.onAutoCorrect = { settings.autoCorrect = it }
        controls.actions.onMode = { settings.animatesCompletions = it }
        controls.actions.onSound = { settings.soundEnabled = it }
        controls.actions.onHaptics = { settings.hapticsEnabled = it }
        controls.actions.onKeyPreview = { settings.keyPreviewEnabled = it }
        controls.actions.onHoldForSymbols = { settings.holdForSymbols = it }
        controls.actions.onLearnsWords = { settings.learnsWords = it }
        controls.actions.onFuzzyPinyin = { settings.fuzzyPinyin = it }
        // The keyboard applies both when it next appears; clearing needs the engine now.
        Engines.load(this) {}
        controls.actions.onClearLearnedWords = { done ->
            settings.forgetKeptWords()
            Engines.loadOnce(this) { done(Engines.pinyin?.clearLearnedWords() == true) }
        }
        controls.setHint(hint)
        linkLicences(controls.footer)

        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(backBar(getString(R.string.settings)))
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
        savedInstanceState?.getInt(SCROLL)?.let { y -> controls.scroll.run { post { scrollTo(0, y) } } }
    }

    override fun onResume() {
        super.onResume()
        settings.reload()
        controls.display(settings)
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putInt(SCROLL, controls.scroll.scrollY)
    }

    private val hint get() = getString(R.string.settings_footer, getString(R.string.licences))

    /** The footer's last words open the licence texts. */
    private fun linkLicences(footer: TextView) {
        val text = SpannableString(hint)
        val licences = getString(R.string.licences)
        val start = hint.lastIndexOf(licences)
        text.setSpan(object : ClickableSpan() {
            override fun onClick(widget: View) = showLicences()
        }, start, start + licences.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        footer.text = text
        footer.highlightColor = 0
        footer.movementMethod = LinkMovementMethod.getInstance()
    }

    private fun showLicences() {
        val text = listOf("NOTICES", "licenses").flatMap { folder ->
            assets.list(folder).orEmpty().map { "$folder/$it" }
        }.joinToString("\n\n————\n\n") { path ->
            path.substringAfter('/') + "\n\n" + assets.open(path).bufferedReader().use { it.readText() }
        }
        AlertDialog.Builder(this).setTitle(R.string.licences).setMessage(text).setPositiveButton(R.string.done, null).show()
    }

    private companion object {
        const val SCROLL = "scroll"
    }
}
