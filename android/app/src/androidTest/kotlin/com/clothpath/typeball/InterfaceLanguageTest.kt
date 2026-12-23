package com.clothpath.typeball

import android.app.LocaleManager
import android.content.Context
import android.content.res.Configuration
import android.os.LocaleList
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.core.KeyboardTheme
import com.clothpath.typeball.data.KeyboardSettings
import com.clothpath.typeball.host.SettingsActivity
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

/** R27: which language the system's choice gives, and that the theme override keeps it. */
@RunWith(AndroidJUnit4::class)
class InterfaceLanguageTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext

    private fun speaking(tags: String, change: Configuration.() -> Unit = {}): Context =
        context.createConfigurationContext(Configuration().apply {
            fontScale = 0f
            setLocales(LocaleList.forLanguageTags(tags))
            change()
        })

    @Test
    fun chineseOfAnyKindIsSimplifiedAndEverythingElseEnglish() {
        for (tag in listOf("zh-CN", "zh-Hans-HK", "zh-SG", "zh-TW", "zh-HK", "zh-MO", "zh-Hant-CN")) {
            assertEquals(tag, "设置", speaking(tag).getString(R.string.settings))
        }
        for (tag in listOf("en-US", "en-GB", "ja-JP", "fr-FR", "ko-KR")) {
            assertEquals(tag, "Settings", speaking(tag).getString(R.string.settings))
        }
    }

    /** A page whose theme overrides light and dark keeps the language and the text size (R27.1). */
    @Test
    fun theDarkOverrideKeepsLanguageAndTextSize() {
        val automation = InstrumentationRegistry.getInstrumentation()
        fun shell(command: String) = ParcelFileDescriptor.AutoCloseInputStream(
            automation.uiAutomation.executeShellCommand(command)
        ).use { String(it.readBytes()).trim() }
        val scale = shell("settings get system font_scale")
        val settings = KeyboardSettings(context)
        val theme = settings.theme
        val locales = context.getSystemService(LocaleManager::class.java)
        val language = locales.applicationLocales
        try {
            shell("settings put system font_scale 1.3")
            locales.applicationLocales = LocaleList.forLanguageTags("ja-JP")
            settings.theme = KeyboardTheme.DARK
            SystemClock.sleep(1000)
            ActivityScenario.launch(SettingsActivity::class.java).use { page ->
                page.onActivity {
                    assertEquals("Settings", it.getString(R.string.settings))
                    assertEquals(1.3f, it.resources.configuration.fontScale)
                    assertEquals(Configuration.UI_MODE_NIGHT_YES,
                        it.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK)
                }
            }
        } finally {
            settings.theme = theme
            locales.applicationLocales = language
            shell(if (scale == "null") "settings delete system font_scale" else "settings put system font_scale $scale")
            SystemClock.sleep(1000)
        }
    }
}
