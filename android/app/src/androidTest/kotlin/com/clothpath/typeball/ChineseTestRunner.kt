package com.clothpath.typeball

import android.animation.ValueAnimator
import android.app.LocaleManager
import android.os.Bundle
import android.os.LocaleList
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import androidx.test.runner.AndroidJUnitRunner

/**
 * The tests read the Chinese interface, so the app under test is set to zh-CN whatever the
 * device speaks (R27). Per-app language needs API 33; older devices have to speak Chinese.
 * Animations the device has turned off are turned on for the run, for the tests that watch them.
 */
class ChineseTestRunner : AndroidJUnitRunner() {
    private var previous: LocaleList? = null
    private var previousScale: String? = null

    override fun onStart() {
        if (android.os.Build.VERSION.SDK_INT >= 33) {
            val locales = targetContext.getSystemService(LocaleManager::class.java)
            previous = locales.applicationLocales
            locales.applicationLocales = LocaleList.forLanguageTags("zh-CN")
            // The process hears of it on the main thread.
            val until = SystemClock.uptimeMillis() + 5_000
            while (targetContext.resources.configuration.locales[0].language != "zh" && SystemClock.uptimeMillis() < until) {
                SystemClock.sleep(50)
            }
        }
        val scale = shell("settings get global $SCALE")
        if (scale.toFloatOrNull() == 0f) {
            previousScale = scale
            shell("settings put global $SCALE 1")
            // The process hears of this later too.
            val until = SystemClock.uptimeMillis() + 5_000
            while (!ValueAnimator.areAnimatorsEnabled() && SystemClock.uptimeMillis() < until) {
                SystemClock.sleep(50)
            }
        }
        super.onStart()
    }

    override fun finish(resultCode: Int, results: Bundle?) {
        previous?.let { targetContext.getSystemService(LocaleManager::class.java).applicationLocales = it }
        previousScale?.let { shell("settings put global $SCALE $it") }
        super.finish(resultCode, results)
    }

    /** Returns when the command has: its output is read to the end. */
    private fun shell(command: String): String =
        ParcelFileDescriptor.AutoCloseInputStream(uiAutomation.executeShellCommand(command))
            .use { String(it.readBytes()).trim() }

    private companion object {
        const val SCALE = "animator_duration_scale"
    }
}
