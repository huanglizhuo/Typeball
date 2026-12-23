package com.clothpath.typeball.data

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.core.ClipboardHistory
import com.clothpath.typeball.core.FieldTraits
import com.clothpath.typeball.ime.ClipboardWatcher
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/** R32.2: where the history lives, the setting's default, and what turning it off deletes. */
@RunWith(AndroidJUnit4::class)
class ClipboardTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val clipboard = Clipboard(context)
    private val file = File(context.noBackupFilesDir, "clipboard")

    @After
    fun clean() {
        clipboard.history.clear()
        context.getSharedPreferences(KeyboardSettings.SUITE_NAME, 0).edit().remove(Clipboard.HISTORY_KEY).apply()
    }

    @Test
    fun offByDefaultAndTurningOffDeletesWhatIsNotPinned() {
        clipboard.history.clear()
        assertFalse(clipboard.enabled)
        clipboard.enabled = true
        clipboard.history.add("one", System.currentTimeMillis())
        clipboard.history.add("two", System.currentTimeMillis())
        clipboard.history.setPinned("one", true)
        assertEquals(true, file.exists()) // In noBackupFilesDir: left out of backup and transfer.
        clipboard.enabled = false
        assertEquals(listOf("one"), Clipboard(context).history.items().map { it.text })
    }

    @Test
    fun openingTheKeyboardTakesExpiredTextOutOfTheFile() {
        val old = System.currentTimeMillis() - ClipboardHistory.KEPT_MILLIS - 1
        clipboard.history.clear()
        ClipboardHistory(file) { old }.add("stale", old)
        assertEquals(true, file.exists())
        ClipboardWatcher(context, clipboard) { false }.look(FieldTraits())
        assertFalse(file.exists())
    }
}
