package com.clothpath.typeball.data

import android.content.Context
import android.content.res.Resources
import com.clothpath.typeball.core.FuzzyPinyin
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.core.KeyboardTheme
import com.clothpath.typeball.core.PinyinScheme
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
        get() = store.getBoolean("clothtype.animateCompletions", false)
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

    /** R40 撤销过的词单独一个文件，备份规则只排除它。 */
    private val kept = context.applicationContext.getSharedPreferences("$suiteName.kept", Context.MODE_PRIVATE)

    override var keptWords: List<String>
        get() = kept.getString(KEPT_WORDS_KEY, null)?.split('\n').orEmpty()
        set(value) = kept.edit().putString(KEPT_WORDS_KEY, value.joinToString("\n").ifEmpty { null }).apply()

    override var switchHintCount: Int
        get() = store.getInt("clothtype.switchHintCount", 0)
        set(value) = store.edit().putInt("clothtype.switchHintCount", value).apply()

    /** 没存过是默认只开 z/n/l 三组（f/h、r/l 默认关）；存了空串是用户全关了。 */
    override var fuzzyPinyin: Set<FuzzyPinyin>
        get() = store.getString("clothtype.fuzzyPinyin", null)?.let { FuzzyPinyin.parse(it) } ?: FuzzyPinyin.DEFAULT
        set(value) = store.edit().putString("clothtype.fuzzyPinyin", FuzzyPinyin.letters(value)).apply()

    /** R69 中文键盘用九宫格，默认全键盘。 */
    override var nineKey: Boolean
        get() = store.getBoolean("clothtype.nineKey", false)
        set(value) = store.edit().putBoolean("clothtype.nineKey", value).apply()

    /** 拼音方案（全拼或四种双拼），默认全拼。 */
    override var pinyinScheme: PinyinScheme
        get() = PinyinScheme(store.getString("clothtype.pinyinScheme", null)) ?: PinyinScheme.FULL
        set(value) = store.edit().putString("clothtype.pinyinScheme", value.rawValue).apply()

    /** 是否显示 Emoji 候选，默认开启。 */
    override var emojiSuggestions: Boolean
        get() = store.getBoolean("clothtype.emojiSuggestions", true)
        set(value) = store.edit().putBoolean("clothtype.emojiSuggestions", value).apply()

    /** Cached switches as last read or set: another instance's writes wait for [reload]. */
    private val switches = HashMap<String, Boolean>()

    init {
        reload()
        // R40.2 旧版把撤销过的词放在设置文件里：搬一次。新文件落盘后才删旧键。
        store.getString(KEPT_WORDS_KEY, null)?.let {
            if (kept.edit().putString(KEPT_WORDS_KEY, it).commit()) store.edit().remove(KEPT_WORDS_KEY).apply()
        }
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

    override var loupeEnabled: Boolean
        get() = switches.getValue(LOUPE_ENABLED_KEY)
        set(value) = keep(LOUPE_ENABLED_KEY, value)

    /** R28: 长按输入符号。默认开启。A snapshot, refreshed by [reload]. */
    override var holdForSymbols: Boolean
        get() = switches.getValue(HOLD_FOR_SYMBOLS_KEY)
        set(value) = keep(HOLD_FOR_SYMBOLS_KEY, value)

    override var numberHintsOnly: Boolean
        get() = store.getBoolean("clothtype.numberHintsOnly", false)
        set(value) = store.edit().putBoolean("clothtype.numberHintsOnly", value).apply()

    override var ballHintSeen: Boolean
        get() = store.getBoolean("clothtype.ballHintSeen", false)
        set(value) = store.edit().putBoolean("clothtype.ballHintSeen", value).apply()

    override var wordDeleteHintSeen: Boolean
        get() = store.getBoolean("clothtype.wordDeleteHintSeen", false)
        set(value) = store.edit().putBoolean("clothtype.wordDeleteHintSeen", value).apply()

    private fun keep(key: String, value: Boolean) {
        switches[key] = value
        store.edit().putBoolean(key, value).apply()
    }

    override fun reload() {
        for (key in listOf(SOUND_ENABLED_KEY, HAPTICS_ENABLED_KEY, KEY_PREVIEW_ENABLED_KEY, LOUPE_ENABLED_KEY, HOLD_FOR_SYMBOLS_KEY)) {
            switches[key] = store.getBoolean(key, true)
        }
    }

    companion object {
        // 应用改名 Typeball 后文件名和键仍用 clothtype：改了升级用户的设置就丢了。
        const val SUITE_NAME = "clothtype"
        private const val KEPT_WORDS_KEY = "clothtype.keptWords"
        const val SOUND_ENABLED_KEY = "clothtype.soundEnabled"
        const val HAPTICS_ENABLED_KEY = "clothtype.hapticsEnabled"
        const val KEY_PREVIEW_ENABLED_KEY = "clothtype.keyPreviewEnabled"
        const val LOUPE_ENABLED_KEY = "clothtype.loupeEnabled"
        const val HOLD_FOR_SYMBOLS_KEY = "clothtype.holdForSymbols"
    }
}
