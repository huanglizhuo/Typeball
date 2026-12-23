package com.clothpath.typeball.data

import android.content.Context
import android.content.res.Resources
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.core.KeyboardTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class KeyboardSettingsTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val suite = "clothtype.test"

    @Test
    fun defaultsAndPersistence() {
        context.getSharedPreferences(suite, Context.MODE_PRIVATE).edit().clear().commit()
        val settings = KeyboardSettings(context, suite)
        assertTrue(settings.soundEnabled)
        assertTrue(settings.hapticsEnabled)
        assertTrue(settings.keyPreviewEnabled)
        assertTrue(settings.automaticWordSpace)
        assertTrue(settings.autoCorrect)
        assertTrue(settings.animatesCompletions)
        assertEquals(KeyboardTheme.SYSTEM, settings.theme)
        val system = Resources.getSystem().configuration.locales.toLanguageTags().split(",")
        assertEquals(InputLanguage.preferred(system), settings.language)
        assertFalse(context.getSharedPreferences(suite, Context.MODE_PRIVATE).contains("clothtype.language"))
        assertEquals("selectric", settings.skin.id)
        assertEquals(366f, settings.skin.referenceWidth)

        val other = KeyboardSettings(context, suite)
        settings.setSoundEnabled(false)
        settings.setHapticsEnabled(false)
        settings.automaticWordSpace = false
        settings.autoCorrect = false
        settings.animatesCompletions = false
        settings.theme = KeyboardTheme.DARK
        settings.language = InputLanguage.CHINESE
        assertFalse(other.automaticWordSpace)
        assertFalse(other.autoCorrect)
        assertFalse(other.animatesCompletions)
        assertEquals(KeyboardTheme.DARK, other.theme)
        assertEquals(InputLanguage.CHINESE, other.language)
        other.reload()
        assertFalse(other.soundEnabled)
        assertFalse(other.hapticsEnabled)

        // 震动开关与原有按键音键值互不影响。
        settings.setHapticsEnabled(true)
        other.reload()
        assertTrue(other.hapticsEnabled)
        assertFalse(other.soundEnabled)

        // 按键预览：保存后键盘一侧在 reload 时读到。
        settings.setKeyPreviewEnabled(false)
        assertTrue(other.keyPreviewEnabled)
        other.reload()
        assertFalse(other.keyPreviewEnabled)
        assertFalse(context.getSharedPreferences(suite, Context.MODE_PRIVATE).getBoolean("clothtype.keyPreviewEnabled", true))
    }
}
