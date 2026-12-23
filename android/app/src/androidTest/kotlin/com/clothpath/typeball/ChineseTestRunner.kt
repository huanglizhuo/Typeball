package com.clothpath.typeball

import android.app.LocaleManager
import android.os.Bundle
import android.os.LocaleList
import android.os.SystemClock
import androidx.test.runner.AndroidJUnitRunner

/**
 * The tests read the Chinese interface, so the app under test is set to zh-CN whatever the
 * device speaks (R27). Per-app language needs API 33; older devices have to speak Chinese.
 */
class ChineseTestRunner : AndroidJUnitRunner() {
    private var previous: LocaleList? = null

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
        super.onStart()
    }

    override fun finish(resultCode: Int, results: Bundle?) {
        previous?.let { targetContext.getSystemService(LocaleManager::class.java).applicationLocales = it }
        super.finish(resultCode, results)
    }
}
