package com.clothpath.typeball.data

import android.content.Context
import android.content.res.Resources
import com.clothpath.typeball.core.FuzzyPinyin
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.core.KeyboardTheme
import com.clothpath.typeball.core.TypingSettings

/**
 * 音效等键盘偏好。App and keyboard are one Android app, so one SharedPreferences file
 * replaces the iOS pair of UserDefaults (and its change timestamps).
 */
class KeyboardSettings(context: Context, suiteName: String = SUITE_NAME) : TypingSettings {
    private val store = context.applicationContext.getSharedPreferences(suiteName, Context.MODE_PRIVATE)

    override var automaticWordSpace: Boolean
        get() = store.getBoolean("clothtype.automaticWordSpace", true)
        set(value) = store.edit().putBoolean("clothtype.automaticWordSpace", value).apply()

    /** R30 空格时自动纠错，默认开启。 */
    override var autoCorrect: Boolean
        get() = store.getBoolean("clothtype.autoCorrect", true)
        set(value) = store.edit().putBoolean("clothtype.autoCorrect", value).apply()

    override var animatesCompletions: Boolean
        get() = store.getBoolean("clothtype.animateCompletions", true)
        set(value) = store.edit().putBoolean("clothtype.animateCompletions", value).apply()

    override var theme: KeyboardTheme
        get() = KeyboardTheme(store.getString("clothtype.theme", null)) ?: KeyboardTheme.SYSTEM
        set(value) = store.edit().putString("clothtype.theme", value.rawValue).apply()

    override var language: InputLanguage
        get() = InputLanguage(store.getString("clothtype.language", null))
            ?: InputLanguage.preferred(Resources.getSystem().configuration.locales.toLanguageTags().split(","))
        set(value) = store.edit().putString("clothtype.language", value.rawValue).apply()

    override var learnsWords: Boolean
        get() = store.getBoolean("clothtype.learnsWords", true)
        set(value) = store.edit().putBoolean("clothtype.learnsWords", value).apply()

    override var keptWords: List<String>
        get() = store.getString("clothtype.keptWords", null)?.split('\n').orEmpty()
        set(value) = store.edit().putString("clothtype.keptWords", value.joinToString("\n").ifEmpty { null }).apply()

    override var switchHintCount: Int
        get() = store.getInt("clothtype.switchHintCount", 0)
        set(value) = store.edit().putInt("clothtype.switchHintCount", value).apply()

    override var fuzzyPinyin: Set<FuzzyPinyin>
        get() = FuzzyPinyin.parse(store.getString("clothtype.fuzzyPinyin", null))
        set(value) = store.edit().putString("clothtype.fuzzyPinyin", FuzzyPinyin.letters(value)).apply()


    /** The four switches as last read or set: another instance's writes wait for [reload]. */
    private val switches = HashMap<String, Boolean>()

    init {
        reload()
    }

    /** 音效开关。默认开启。A snapshot, refreshed by [reload]. */
    override var soundEnabled: Boolean
        get() = switches.getValue(SOUND_ENABLED_KEY)
        set(value) = keep(SOUND_ENABLED_KEY, value)

    /** 震动开关。默认开启。A snapshot, refreshed by [reload]. */
    override var hapticsEnabled: Boolean
        get() = switches.getValue(HAPTICS_ENABLED_KEY)
        set(value) = keep(HAPTICS_ENABLED_KEY, value)

    /** 按键预览开关。默认开启。A snapshot, refreshed by [reload]. */
    override var keyPreviewEnabled: Boolean
        get() = switches.getValue(KEY_PREVIEW_ENABLED_KEY)
        set(value) = keep(KEY_PREVIEW_ENABLED_KEY, value)

    /** R28: 长按输入符号。默认开启。A snapshot, refreshed by [reload]. */
    override var holdForSymbols: Boolean
        get() = switches.getValue(HOLD_FOR_SYMBOLS_KEY)
        set(value) = keep(HOLD_FOR_SYMBOLS_KEY, value)

    private fun keep(key: String, value: Boolean) {
        switches[key] = value
        store.edit().putBoolean(key, value).apply()
    }

    override fun reload() {
        for (key in listOf(SOUND_ENABLED_KEY, HAPTICS_ENABLED_KEY, KEY_PREVIEW_ENABLED_KEY, HOLD_FOR_SYMBOLS_KEY)) {
            switches[key] = store.getBoolean(key, true)
        }
    }

    companion object {
        // 应用改名 Typeball 后文件名和键仍用 clothtype：改了升级用户的设置就丢了。
        const val SUITE_NAME = "clothtype"
        const val SOUND_ENABLED_KEY = "clothtype.soundEnabled"
        const val HAPTICS_ENABLED_KEY = "clothtype.hapticsEnabled"
        const val KEY_PREVIEW_ENABLED_KEY = "clothtype.keyPreviewEnabled"
        const val HOLD_FOR_SYMBOLS_KEY = "clothtype.holdForSymbols"
    }
}
