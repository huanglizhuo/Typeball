package com.clothpath.typeball.data

import android.content.Context
import com.clothpath.typeball.core.ClipboardHistory
import java.io.File

/**
 * R32: the history setting, the kept texts, and which clip was dealt with (by its timestamp,
 * never its text). The file is in noBackupFilesDir: left out of backup and device transfer.
 */
class Clipboard(context: Context) {
    private val store = context.getSharedPreferences(KeyboardSettings.SUITE_NAME, Context.MODE_PRIVATE)
    val history = ClipboardHistory(File(context.noBackupFilesDir, "clipboard"))

    /** 剪贴板历史。默认关闭。Turning it off deletes everything that is not pinned. */
    var enabled: Boolean
        get() = store.getBoolean(HISTORY_KEY, false)
        set(value) {
            store.edit().putBoolean(HISTORY_KEY, value).apply()
            if (!value) history.clearUnpinned()
        }

    /** The clip the history has already seen: a deleted item does not come back from it. */
    var seenAt: Long
        get() = store.getLong(SEEN_KEY, 0)
        set(value) = store.edit().putLong(SEEN_KEY, value).apply()

    /** The clip whose paste button was used or dismissed. */
    var offeredAt: Long
        get() = store.getLong(OFFERED_KEY, 0)
        set(value) = store.edit().putLong(OFFERED_KEY, value).apply()

    companion object {
        const val HISTORY_KEY = "clothtype.clipboardHistory"
        const val SEEN_KEY = "clothtype.clipboardSeen"
        const val OFFERED_KEY = "clothtype.clipboardOffered"
    }
}
