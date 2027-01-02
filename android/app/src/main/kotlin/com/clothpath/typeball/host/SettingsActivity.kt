package com.clothpath.typeball.host

import android.os.Bundle
import android.widget.LinearLayout
import com.clothpath.typeball.R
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
        controls.actions.onLoupe = { settings.loupeEnabled = it }
        controls.actions.onNumberHintsOnly = { settings.numberHintsOnly = it }
        controls.actions.onHoldForSymbols = { settings.holdForSymbols = it }
        controls.actions.onLearnsWords = { settings.learnsWords = it }
        controls.actions.onFuzzyPinyin = { settings.fuzzyPinyin = it }
        controls.actions.onNineKey = { settings.nineKey = it }
        controls.actions.onPinyinScheme = { settings.pinyinScheme = it }
        controls.actions.onEmojiSuggestions = { settings.emojiSuggestions = it }
        // The keyboard applies both when it next appears; clearing needs the engine now.
        Engines.load(this) {}
        controls.actions.onClearLearnedWords = { done ->
            settings.forgetKeptWords()
            Engines.loadOnce(this) { done(Engines.pinyin?.clearLearnedWords() == true) }
        }
        controls.setHint(getString(R.string.settings_footer))

        controls.alignCenteredMargins(560 + 48)
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(backBar(getString(R.string.settings)))
            addView(controls, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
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

    private companion object {
        const val SCROLL = "scroll"
    }
}
