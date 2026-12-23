package com.clothpath.typeball.ime

import android.content.ClipboardManager
import android.content.Context
import com.clothpath.typeball.core.ClipboardHistory
import com.clothpath.typeball.core.FieldTraits
import com.clothpath.typeball.data.Clipboard

/**
 * R32: the only place that reads the clipboard, and only as the default input method.
 * The description is looked at first; the content is read only when it will be shown or kept.
 * Never log anything read here.
 */
class ClipboardWatcher(context: Context, private val clipboard: Clipboard, private val isDefault: () -> Boolean) {
    private val manager = context.getSystemService(ClipboardManager::class.java)

    /** A paste button: [preview] is null for a sensitive clip, which is read only on the tap. */
    class Offer(val preview: String?, val seconds: Double, val text: () -> String?, val done: () -> Unit)

    /** Keeps the clip if the history may, and returns the button to show in [field], if any. */
    fun look(field: FieldTraits, now: Long = System.currentTimeMillis()): Offer? {
        clipboard.history.items() // Expired text leaves the file when the keyboard opens, too.
        if (!isDefault()) return null
        val description = manager.primaryClipDescription ?: return null
        if (!description.hasMimeType("text/*")) return null
        val at = description.timestamp
        // ClipDescription.EXTRA_IS_SENSITIVE, named from API 33; password managers set it.
        val sensitive = description.extras?.getBoolean("android.content.extra.IS_SENSITIVE") == true

        if (clipboard.enabled && clipboard.seenAt != at) {
            if (ClipboardHistory.keeps(sensitive, field)) read(at)?.let { clipboard.history.add(it, at) }
            clipboard.seenAt = at
        }

        val age = now - at
        if (!ClipboardHistory.offers(age, clipboard.offeredAt == at, sensitive, field)) return null
        val preview = if (sensitive) null else {
            read(at)?.trim()?.lineSequence()?.first()?.take(PREVIEW) ?: return null
        }
        return Offer(preview, (ClipboardHistory.OFFERED_MILLIS - age) / 1000.0, { read(at) }, { clipboard.offeredAt = at })
    }

    /** Text only: a picture or a file has none, and nothing is opened to make some. */
    private fun read(at: Long): String? {
        val clip = manager.primaryClip?.takeIf { it.description.timestamp == at && it.itemCount > 0 } ?: return null
        return clip.getItemAt(0).text?.toString()?.takeIf { it.isNotBlank() }
    }

    private companion object {
        const val PREVIEW = 40
    }
}
