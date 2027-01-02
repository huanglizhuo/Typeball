package com.clothpath.typeball.data

import android.content.Context
import android.content.res.Resources
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.core.FuzzyPinyin
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.core.KeyboardTheme
import com.clothpath.typeball.core.PinyinScheme
import com.clothpath.typeball.core.forgetKeptWords
import com.clothpath.typeball.core.keepWord
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class KeyboardSettingsTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val suite = "typeball.test"

    @Test
    fun keptWordsMoveOnceToTheirOwnFile() {
        val old = context.getSharedPreferences(suite, Context.MODE_PRIVATE)
        val kept = context.getSharedPreferences("$suite.kept", Context.MODE_PRIVATE)
        old.edit().clear().putString("clothtype.keptWords", "teh\nwrold").commit()
        kept.edit().clear().commit()

        val settings = KeyboardSettings(context, suite)
        assertFalse(old.contains("clothtype.keptWords"))
        assertEquals(listOf("teh", "wrold"), settings.keptWords)

        settings.keepWord("adn")
        assertEquals(listOf("teh", "wrold", "adn"), KeyboardSettings(context, suite).keptWords)
        assertFalse(old.contains("clothtype.keptWords"))

        settings.forgetKeptWords()
        assertEquals(emptyList<String>(), KeyboardSettings(context, suite).keptWords)
    }

    @Test
    fun defaultsAndPersistence() {
        context.getSharedPreferences(suite, Context.MODE_PRIVATE).edit().clear().commit()
        context.getSharedPreferences("$suite.kept", Context.MODE_PRIVATE).edit().clear().commit()
        val settings = KeyboardSettings(context, suite)
        assertTrue(settings.soundEnabled)
        assertTrue(settings.hapticsEnabled)
        assertTrue(settings.keyPreviewEnabled)
        assertTrue(settings.loupeEnabled)
        assertTrue(settings.automaticWordSpace)
        assertTrue(settings.autoCorrect)
        assertFalse(settings.animatesCompletions)
        assertEquals(KeyboardTheme.SYSTEM, settings.theme)
        assertEquals(FuzzyPinyin.DEFAULT, settings.fuzzyPinyin)
        assertEquals(PinyinScheme.FULL, settings.pinyinScheme)
        assertTrue(settings.emojiSuggestions)
        val system = Resources.getSystem().configuration.locales.toLanguageTags().split(",")
        assertEquals(InputLanguage.preferred(system), settings.language)
        assertFalse(context.getSharedPreferences(suite, Context.MODE_PRIVATE).contains("clothtype.language"))

        val other = KeyboardSettings(context, suite)
        settings.loupeEnabled = false
        assertTrue(other.loupeEnabled)
        other.reload()
        assertFalse(other.loupeEnabled)
        assertFalse(KeyboardSettings(context, suite).loupeEnabled)
        assertTrue(other.keyPreviewEnabled)

        settings.soundEnabled = false
        settings.hapticsEnabled = false
        settings.automaticWordSpace = false
        settings.autoCorrect = false
        settings.animatesCompletions = true
        settings.theme = KeyboardTheme.DARK
        settings.language = InputLanguage.CHINESE
        assertFalse(other.automaticWordSpace)
        assertFalse(other.autoCorrect)
        assertTrue(other.animatesCompletions)
        assertEquals(KeyboardTheme.DARK, other.theme)
        assertEquals(InputLanguage.CHINESE, other.language)
        other.reload()
        assertFalse(other.soundEnabled)
        assertFalse(other.hapticsEnabled)

        // R37/R39：撤销过的词按顺序保存，提示次数跨实例可见。
        assertEquals(emptyList<String>(), settings.keptWords)
        settings.keepWord("Teh")
        settings.keepWord("wrold")
        settings.keepWord("teh")
        assertEquals(listOf("wrold", "teh"), other.keptWords)
        settings.forgetKeptWords()
        assertEquals(emptyList<String>(), other.keptWords)
        assertEquals(0, settings.switchHintCount)
        settings.switchHintCount = 3
        assertEquals(3, other.switchHintCount)

        // 震动开关与原有按键音键值互不影响。
        settings.hapticsEnabled = true
        other.reload()
        assertTrue(other.hapticsEnabled)
        assertFalse(other.soundEnabled)

        // 按键预览：保存后键盘一侧在 reload 时读到。
        settings.keyPreviewEnabled = false
        assertTrue(other.keyPreviewEnabled)
        other.reload()
        assertFalse(other.keyPreviewEnabled)
        assertFalse(context.getSharedPreferences(suite, Context.MODE_PRIVATE).getBoolean("clothtype.keyPreviewEnabled", true))

        // 新增拼音设置：模糊音空集与默认集区分、双拼方案、Emoji 候选持久化。
        settings.fuzzyPinyin = emptySet()
        assertEquals(emptySet<FuzzyPinyin>(), KeyboardSettings(context, suite).fuzzyPinyin)
        assertEquals("", context.getSharedPreferences(suite, Context.MODE_PRIVATE).getString("clothtype.fuzzyPinyin", null))
        settings.fuzzyPinyin = setOf(FuzzyPinyin.FH, FuzzyPinyin.RL)
        assertEquals(setOf(FuzzyPinyin.FH, FuzzyPinyin.RL), other.fuzzyPinyin)
        settings.pinyinScheme = PinyinScheme.MS
        settings.emojiSuggestions = false
        val reloaded = KeyboardSettings(context, suite)
        assertEquals(PinyinScheme.MS, reloaded.pinyinScheme)
        assertFalse(reloaded.emojiSuggestions)
    }
}
