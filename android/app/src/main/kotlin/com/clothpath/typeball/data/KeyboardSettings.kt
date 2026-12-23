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
    private val assets = context.applicationContext.assets
    private val store = context.applicationContext.getSharedPreferences(suiteName, Context.MODE_PRIVATE)

    /** Always true: both sides see the same store. */
    val isShared: Boolean get() = true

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

    override var fuzzyPinyin: Set<FuzzyPinyin>
        get() = FuzzyPinyin.parse(store.getString("clothtype.fuzzyPinyin", null))
        set(value) = store.edit().putString("clothtype.fuzzyPinyin", FuzzyPinyin.letters(value)).apply()

    val skin: TypewriterSkin get() = TypewriterSkin.selectric(assets)

    /** 音效开关。默认开启。A snapshot, refreshed by [reload]. */
    override var soundEnabled: Boolean = true
        private set

    init {
        reload()
    }

    override fun setSoundEnabled(enabled: Boolean) {
        soundEnabled = enabled
        store.edit().putBoolean(SOUND_ENABLED_KEY, enabled).apply()
    }

    /** 震动开关。默认开启。A snapshot, refreshed by [reload]. */
    override var hapticsEnabled: Boolean = true
        private set

    override fun setHapticsEnabled(enabled: Boolean) {
        hapticsEnabled = enabled
        store.edit().putBoolean(HAPTICS_ENABLED_KEY, enabled).apply()
    }

    /** 按键预览开关。默认开启。A snapshot, refreshed by [reload]. */
    override var keyPreviewEnabled: Boolean = true
        private set

    override fun setKeyPreviewEnabled(enabled: Boolean) {
        keyPreviewEnabled = enabled
        store.edit().putBoolean(KEY_PREVIEW_ENABLED_KEY, enabled).apply()
    }

    /** R28: 长按输入符号。默认开启。A snapshot, refreshed by [reload]. */
    override var holdForSymbols: Boolean = true
        private set

    override fun setHoldForSymbols(enabled: Boolean) {
        holdForSymbols = enabled
        store.edit().putBoolean(HOLD_FOR_SYMBOLS_KEY, enabled).apply()
    }

    override fun reload() {
        soundEnabled = store.getBoolean(SOUND_ENABLED_KEY, true)
        hapticsEnabled = store.getBoolean(HAPTICS_ENABLED_KEY, true)
        keyPreviewEnabled = store.getBoolean(KEY_PREVIEW_ENABLED_KEY, true)
        holdForSymbols = store.getBoolean(HOLD_FOR_SYMBOLS_KEY, true)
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
