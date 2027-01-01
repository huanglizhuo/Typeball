package com.clothpath.typeball.ime

import android.content.Context
import com.clothpath.typeball.R
import android.text.InputType
import android.view.KeyCharacterMap
import android.view.KeyEvent
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.ExtractedTextRequest
import android.view.inputmethod.InputConnection
import com.clothpath.typeball.core.AutocapitalizationType
import com.clothpath.typeball.core.FieldIdentity
import com.clothpath.typeball.core.FieldTraits
import com.clothpath.typeball.core.KeyboardType
import com.clothpath.typeball.core.TypistTextProxy
import com.clothpath.typeball.core.dropLastGraphemes
import com.clothpath.typeball.core.lastGrapheme
import com.clothpath.typeball.core.firstGrapheme
import java.util.UUID

/**
 * An InputConnection as a [TypistTextProxy]. The text around the caret is cached and own edits
 * update it at once. The cache is only re-read when the field reports something that is not an
 * echo of an own edit, so it never changes just because a fixed-size window would have moved.
 * Never log anything read here.
 */
class InputConnectionProxy(private val context: Context, private val connection: () -> InputConnection?) : TypistTextProxy {
    /** Called after every own edit, so that the owner can [verify] once typing pauses. */
    var onEdit: () -> Unit = {}

    override var documentID: UUID? = null
        private set
    override var traits = FieldTraits()
        private set

    private var before: StringBuilder? = null
    private var after: String? = null
    private var selected = false
    private var selStart = -1
    private var selEnd = -1
    /** Selections that own edits will produce and the field has not reported yet. */
    private val echoes = ArrayDeque<Pair<Int, Int>>()
    /** TYPE_NULL: the target only understands key events and has no text to read. */
    private var raw = false
    /** The editor action Return performs, or null for a newline. */
    private var enterAction: Int? = null
    override var returnFace: String = "⏎"
        private set
    override var fieldIdentity: FieldIdentity = FieldIdentity(null, 0, 0)
        private set

    override val contextBefore: String? get() = if (selected) null else before?.toString()
    override val contextAfter: String? get() = after

    fun start(info: EditorInfo, restarting: Boolean, labels: Context = context) {
        if (!restarting || documentID == null) documentID = UUID.randomUUID()
        traits = traits(info)
        raw = info.inputType == InputType.TYPE_NULL
        enterAction = enterAction(info)
        returnFace = enterFace(labels, info)
        fieldIdentity = FieldIdentity(info.packageName, info.fieldId, info.inputType)
        echoes.clear()
        before = null
        after = null
        setSelection(info.initialSelStart, info.initialSelEnd)
        selected = selStart != selEnd
        if (!raw) read()
    }

    /** onUpdateSelection. True if the caret or the text is not what the cache said. */
    fun selectionChanged(start: Int, end: Int): Boolean {
        if (raw) return false
        val report = minOf(start, end) to maxOf(start, end)
        val echo = echoes.indexOf(report)
        if (echo >= 0) {
            repeat(echo + 1) { echoes.removeFirst() }
            return false
        }
        echoes.clear()
        val moved = report.first != selStart || report.second != selEnd
        setSelection(start, end)
        val wasSelected = selected
        selected = selStart != selEnd
        val old = before?.toString()
        val oldAfter = after
        read()
        val new = before?.toString()
        val same = !moved && wasSelected == selected && old != null && new != null &&
            (old.endsWith(new) || new.endsWith(old)) && consistent(oldAfter, after)
        // Keep the longer string: a re-read must not look like a change.
        if (same && old!!.length > new!!.length) before = StringBuilder(old)
        return !same
    }

    /**
     * A field may refuse or rewrite an edit (maxLength, formatters) without reporting a new
     * selection. True if the cache was wrong and has been replaced.
     */
    fun verify(): Boolean {
        if (raw || selected) return false
        val cached = before ?: return false
        val actual = connection()?.getTextBeforeCursor(CHECK, 0)?.toString() ?: return false
        val expected = cached.substring(maxOf(0, cached.length - CHECK))
        val length = minOf(actual.length, expected.length)
        // An editor may return less than asked for, but not nothing when there is text.
        if (actual.takeLast(length) == expected.takeLast(length) && (length > 0 || actual == expected)) return false
        echoes.clear()
        val extracted = connection()?.getExtractedText(ExtractedTextRequest(), 0)
        if (extracted == null) setSelection(-1, -1) else setSelection(
            extracted.startOffset + extracted.selectionStart, extracted.startOffset + extracted.selectionEnd,
        )
        selected = selStart != selEnd
        read()
        return true
    }

    /** Inside a batch, every edit uses the exact connection that began it, never a newer one. */
    private var batchConnection: InputConnection? = null
    private var batchDepth = 0
    private var batchFailed = false

    override fun beginBatchEdit() {
        if (batchDepth == 0) {
            batchFailed = false
            val current = connection()
            batchConnection = if (current != null && current.beginBatchEdit()) current else null
        }
        batchDepth += 1
    }

    override fun endBatchEdit() {
        if (batchDepth == 0) return
        batchDepth -= 1
        if (batchDepth == 0) {
            batchConnection?.endBatchEdit()
            batchConnection = null
            batchFailed = false
        }
    }

    private fun editConnection(): InputConnection? {
        if (batchDepth > 0) return if (batchFailed) null else batchConnection
        return connection()
    }

    private fun refused() {
        if (batchDepth > 0) batchFailed = true
    }

    override fun insertText(text: String) {
        val connection = editConnection() ?: return
        if (raw) {
            val events = KeyCharacterMap.load(KeyCharacterMap.VIRTUAL_KEYBOARD).getEvents(text.toCharArray())
            if (text == "\n") sendKey(KeyEvent.KEYCODE_ENTER)
            else if (events == null) { if (!connection.commitText(text, 1)) refused() }
            else events.forEach { if (!connection.sendKeyEvent(it)) { refused(); return } }
            return
        }
        val action = enterAction
        if (text == "\n" && action != null) {
            if (!connection.performEditorAction(action)) refused()
            return
        }
        if (!connection.commitText(text, 1)) { refused(); return }
        before?.append(text)
        selected = false
        if (selStart >= 0) expect(selStart + text.length)
        onEdit()
    }

    override fun deleteBackward() {
        val connection = editConnection() ?: return
        if (selected) {
            if (!connection.commitText("", 1)) { refused(); return }
            selected = false
            if (selStart >= 0) expect(selStart)
            onEdit()
            return
        }
        val cached = before
        // Nothing to measure: the field decides what DEL removes (also for empty chip fields).
        if (raw || cached.isNullOrEmpty()) {
            sendKey(KeyEvent.KEYCODE_DEL)
            onEdit()
            return
        }
        val length = cached.substring(maxOf(0, cached.length - CLUSTER)).lastGrapheme()!!.length
        deleteBefore(connection, cached, length)
    }

    override fun deleteBackward(count: Int) {
        if (count <= 1 || selected) {
            if (count > 0) deleteBackward()
            return
        }
        val connection = editConnection() ?: return
        val cached = before
        if (raw || cached.isNullOrEmpty()) {
            repeat(count) {
                if (batchFailed) return
                sendKey(KeyEvent.KEYCODE_DEL)
            }
            onEdit()
            return
        }
        val length = cached.length - cached.toString().dropLastGraphemes(count).length
        if (length <= 0) { refused(); return }
        deleteBefore(connection, cached, length)
    }

    private fun deleteBefore(connection: InputConnection, cached: StringBuilder, length: Int) {
        if (!connection.deleteSurroundingText(length, 0)) { refused(); return }
        cached.setLength(cached.length - length)
        if (selStart >= 0) expect(maxOf(0, selStart - length))
        refill()
        onEdit()
    }

    override fun moveCursor(steps: Int) {
        val connection = connection() ?: return
        val cached = before
        if (raw || selStart < 0 || cached == null) {
            val key = if (steps < 0) KeyEvent.KEYCODE_DPAD_LEFT else KeyEvent.KEYCODE_DPAD_RIGHT
            repeat(kotlin.math.abs(steps)) { sendKey(key) }
            return
        }
        if (selected) {
            val edge = if (steps < 0) selStart else selEnd
            if (!connection.setSelection(edge, edge)) return
            selected = false
            expect(edge)
            read()
        }
        var position = selStart
        var left: String = before?.toString() ?: return
        var right: String = after ?: ""
        repeat(kotlin.math.abs(steps)) {
            if (steps < 0) {
                val cluster = left.takeLast(CLUSTER).lastGrapheme() ?: return@repeat
                left = left.dropLast(cluster.length)
                right = cluster + right
                position -= cluster.length
            } else {
                val cluster = right.take(CLUSTER).firstGrapheme() ?: return@repeat
                right = right.drop(cluster.length)
                left += cluster
                position += cluster.length
            }
        }
        if (position == selStart || !connection.setSelection(position, position)) return
        before = StringBuilder(left)
        after = right
        expect(position)
        refill()
    }

    private fun expect(position: Int) {
        selStart = position
        selEnd = position
        echoes.addLast(position to position)
        // A field that never reports must not grow this without bound.
        if (echoes.size > 64) echoes.removeFirst()
    }

    private fun setSelection(start: Int, end: Int) {
        selStart = if (start < 0 || end < 0) -1 else minOf(start, end)
        selEnd = if (start < 0 || end < 0) -1 else maxOf(start, end)
    }

    private fun read() {
        val connection = connection()
        before = connection?.getTextBeforeCursor(WINDOW, 0)?.let { StringBuilder(it.toString()) }
        after = connection?.getTextAfterCursor(WINDOW, 0)?.toString()
        if (selStart < 0) selected = !connection?.getSelectedText(0).isNullOrEmpty()
    }

    /** Deleting or moving left used up the cache. The context changes anyway, so re-read now. */
    private fun refill() {
        val cached = before ?: return
        if (cached.length >= CHECK || (selStart >= 0 && cached.length >= selStart)) return
        val more = editConnection()?.getTextBeforeCursor(WINDOW, 0)?.toString() ?: return
        if (more.length > cached.length && more.endsWith(cached)) before = StringBuilder(more)
    }

    private fun sendKey(code: Int) {
        val connection = editConnection() ?: return
        connection.sendKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, code))
        connection.sendKeyEvent(KeyEvent(KeyEvent.ACTION_UP, code))
    }

    private fun consistent(a: String?, b: String?) = a == b || (a != null && b != null && (a.startsWith(b) || b.startsWith(a)))

    private companion object {
        const val WINDOW = 1024
        const val CHECK = 64
        const val CLUSTER = 64

        fun enterAction(info: EditorInfo): Int? {
            if (info.imeOptions and EditorInfo.IME_FLAG_NO_ENTER_ACTION != 0) return null
            if (info.actionLabel != null) return info.actionId
            val action = info.imeOptions and EditorInfo.IME_MASK_ACTION
            return action.takeIf { it != EditorInfo.IME_ACTION_NONE && it != EditorInfo.IME_ACTION_UNSPECIFIED }
        }

        /** 键面取自 [enterAction] 同一个结果，保证显示的作用与按下后执行的一致。 */
        fun enterFace(context: Context, info: EditorInfo): String {
            val action = enterAction(info) ?: return "⏎"
            val label = info.actionLabel
            if (!label.isNullOrEmpty() && label.length <= 4) return label.toString()
            return faceForAction(action)?.let(context::getString) ?: "⏎"
        }

        private fun faceForAction(action: Int): Int? = when (action) {
            EditorInfo.IME_ACTION_GO -> R.string.return_go
            EditorInfo.IME_ACTION_SEARCH -> R.string.return_search
            EditorInfo.IME_ACTION_SEND -> R.string.return_send
            EditorInfo.IME_ACTION_NEXT -> R.string.return_next
            EditorInfo.IME_ACTION_DONE -> R.string.return_done
            EditorInfo.IME_ACTION_PREVIOUS -> R.string.return_previous
            else -> null
        }

        fun traits(info: EditorInfo): FieldTraits {
            val type = info.inputType
            val kind = type and InputType.TYPE_MASK_CLASS
            val variation = type and InputType.TYPE_MASK_VARIATION
            val noLearning = info.imeOptions and EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING != 0
            if (type == InputType.TYPE_NULL) {
                return FieldTraits(KeyboardType.ASCII_CAPABLE, AutocapitalizationType.NONE, noPersonalizedLearning = true)
            }
            val password = when (kind) {
                InputType.TYPE_CLASS_TEXT -> variation == InputType.TYPE_TEXT_VARIATION_PASSWORD ||
                    variation == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD ||
                    variation == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD
                InputType.TYPE_CLASS_NUMBER -> variation == InputType.TYPE_NUMBER_VARIATION_PASSWORD
                else -> false
            }
            val keyboard = when (kind) {
                InputType.TYPE_CLASS_NUMBER -> when {
                    type and InputType.TYPE_NUMBER_FLAG_SIGNED != 0 -> KeyboardType.NUMBERS_AND_PUNCTUATION
                    type and InputType.TYPE_NUMBER_FLAG_DECIMAL != 0 -> KeyboardType.DECIMAL_PAD
                    else -> KeyboardType.NUMBER_PAD
                }
                InputType.TYPE_CLASS_PHONE -> KeyboardType.PHONE_PAD
                InputType.TYPE_CLASS_DATETIME -> KeyboardType.NUMBERS_AND_PUNCTUATION
                else -> when {
                    variation == InputType.TYPE_TEXT_VARIATION_URI -> KeyboardType.URL
                    variation == InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS ||
                        variation == InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS -> KeyboardType.EMAIL_ADDRESS
                    info.imeOptions and EditorInfo.IME_FLAG_FORCE_ASCII != 0 -> KeyboardType.ASCII_CAPABLE
                    else -> KeyboardType.DEFAULT
                }
            }
            val caps = when {
                kind != InputType.TYPE_CLASS_TEXT || password -> AutocapitalizationType.NONE
                type and InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS != 0 -> AutocapitalizationType.ALL_CHARACTERS
                type and InputType.TYPE_TEXT_FLAG_CAP_WORDS != 0 -> AutocapitalizationType.WORDS
                type and InputType.TYPE_TEXT_FLAG_CAP_SENTENCES != 0 -> AutocapitalizationType.SENTENCES
                else -> AutocapitalizationType.NONE
            }
            val noSuggestions = kind == InputType.TYPE_CLASS_TEXT &&
                type and InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS != 0
            return FieldTraits(keyboard, caps, password, noLearning, noSuggestions)
        }
    }
}
