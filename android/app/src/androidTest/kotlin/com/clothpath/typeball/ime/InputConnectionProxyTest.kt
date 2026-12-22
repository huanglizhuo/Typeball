package com.clothpath.typeball.ime

import android.text.InputFilter
import android.text.InputType
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import android.widget.EditText
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.core.AutocapitalizationType
import com.clothpath.typeball.core.KeyboardType
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Against the InputConnection of a real EditText. */
@RunWith(AndroidJUnit4::class)
class InputConnectionProxyTest {
    private class Field(text: String = "", configure: EditText.() -> Unit = {}) {
        val view = EditText(InstrumentationRegistry.getInstrumentation().targetContext).apply {
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE
            setText(text)
            configure()
            setSelection(this.text.length)
        }
        val info = EditorInfo()
        val connection: InputConnection = view.onCreateInputConnection(info)!!
        val proxy = InputConnectionProxy { connection }.apply { start(info, false) }
        val text get() = view.text.toString()

        fun report() = proxy.selectionChanged(view.selectionStart, view.selectionEnd)
    }

    private fun onMain(block: () -> Unit) = InstrumentationRegistry.getInstrumentation().runOnMainSync(block)

    @Test
    fun ownEditsAreVisibleAtOnceAndTheirLateEchoesAreNotChanges() = onMain {
        val field = Field("ab")
        val reports = ArrayList<Int>()
        for (c in listOf("c", "d", "e")) {
            field.proxy.insertText(c)
            reports.add(field.view.selectionStart)
        }
        field.proxy.deleteBackward()
        reports.add(field.view.selectionStart)
        assertEquals("abcd", field.proxy.contextBefore)
        assertEquals("abcd", field.text)
        for (at in reports) assertFalse(field.proxy.selectionChanged(at, at))
        assertFalse(field.proxy.verify())
    }

    @Test
    fun aRealCaretMoveIsReadAgain() = onMain {
        val field = Field("hello world")
        field.proxy.insertText("!")
        field.view.setSelection(5)
        assertTrue(field.report())
        assertEquals("hello", field.proxy.contextBefore)
        assertEquals(" world!", field.proxy.contextAfter)
    }

    @Test
    fun aLongDocumentDoesNotSlide() = onMain {
        val field = Field("x".repeat(3000))
        val start = field.proxy.contextBefore!!
        field.proxy.insertText("abc")
        assertFalse(field.report())
        assertEquals(start + "abc", field.proxy.contextBefore)
        repeat(3) { field.proxy.deleteBackward() }
        assertEquals(start, field.proxy.contextBefore)
    }

    @Test
    fun deletingPastTheWindowRefills() = onMain {
        val field = Field("y".repeat(1500))
        repeat(1400) { field.proxy.deleteBackward() }
        assertEquals("y".repeat(100), field.text)
        assertTrue(field.proxy.contextBefore!!.length >= 64)
    }

    @Test
    fun deletesWholeGraphemes() = onMain {
        val family = "\uD83D\uDC68‍\uD83D\uDC69‍\uD83D\uDC67"
        val field = Field("a$family\uD83C\uDDEF\uD83C\uDDF5é")
        repeat(3) { field.proxy.deleteBackward() }
        assertEquals("a", field.text)
        assertEquals("a", field.proxy.contextBefore)
    }

    @Test
    fun typingReplacesASelectionAndDeleteRemovesIt() = onMain {
        val field = Field("one two three")
        field.view.setSelection(4, 7)
        assertTrue(field.report())
        assertNull(field.proxy.contextBefore)
        field.proxy.insertText("2")
        assertEquals("one 2 three", field.text)
        assertEquals("one 2", field.proxy.contextBefore)
        field.view.setSelection(0, 4)
        field.report()
        field.proxy.deleteBackward()
        assertEquals("2 three", field.text)
        assertEquals("", field.proxy.contextBefore)
    }

    @Test
    fun movesByGraphemes() = onMain {
        val field = Field("a\uD83D\uDE00b")
        field.proxy.moveCursor(-2)
        assertEquals(1, field.view.selectionStart)
        assertEquals("a", field.proxy.contextBefore)
        assertEquals("\uD83D\uDE00b", field.proxy.contextAfter)
        field.proxy.moveCursor(1)
        assertEquals(3, field.view.selectionStart)
        assertFalse(field.report())
    }

    @Test
    fun aRefusedEditIsNoticed() = onMain {
        val field = Field("abc") { filters = arrayOf(InputFilter.LengthFilter(3)) }
        field.proxy.insertText("d")
        assertTrue(field.proxy.verify())
        assertEquals("abc", field.proxy.contextBefore)
    }

    @Test
    fun returnPerformsTheActionOrInsertsANewline() = onMain {
        var action = 0
        val search = Field("q") {
            inputType = InputType.TYPE_CLASS_TEXT
            imeOptions = EditorInfo.IME_ACTION_SEARCH
            setOnEditorActionListener { _, id, _ -> action = id; true }
        }
        search.proxy.insertText("\n")
        assertEquals(EditorInfo.IME_ACTION_SEARCH, action)
        assertEquals("q", search.proxy.contextBefore)
        val plain = Field("q")
        plain.proxy.insertText("\n")
        assertEquals("q\n", plain.text)
    }

    @Test
    fun fieldTraitsAndDocumentIdentity() = onMain {
        fun traits(type: Int, options: Int = 0) = InputConnectionProxy { null }.apply {
            start(EditorInfo().apply { inputType = type; imeOptions = options }, false)
        }.traits
        val text = InputType.TYPE_CLASS_TEXT
        assertTrue(traits(text or InputType.TYPE_TEXT_VARIATION_PASSWORD).isPassword)
        assertTrue(traits(InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD).isPassword)
        assertEquals(KeyboardType.NUMBER_PAD, traits(InputType.TYPE_CLASS_NUMBER).keyboardType)
        assertEquals(KeyboardType.URL, traits(text or InputType.TYPE_TEXT_VARIATION_URI).keyboardType)
        assertEquals(
            AutocapitalizationType.SENTENCES,
            traits(text or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES).autocapitalizationType,
        )
        assertTrue(traits(text, EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING).noPersonalizedLearning)

        val field = Field()
        val first = field.proxy.documentID
        field.proxy.start(field.info, true)
        assertEquals(first, field.proxy.documentID)
        field.proxy.start(field.info, false)
        assertNotEquals(first, field.proxy.documentID)
    }
}
