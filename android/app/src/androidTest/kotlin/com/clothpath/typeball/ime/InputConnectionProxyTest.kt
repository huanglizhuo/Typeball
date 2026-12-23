package com.clothpath.typeball.ime

import android.content.res.Configuration
import android.text.InputFilter
import android.text.InputType
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import android.widget.EditText
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.core.AutocapitalizationType
import com.clothpath.typeball.core.KeyboardType
import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** The application's own resources do not keep the runner's zh-CN through every test. */
private val chinese by lazy {
    InstrumentationRegistry.getInstrumentation().targetContext
        .createConfigurationContext(Configuration().apply { fontScale = 0f; setLocale(Locale.SIMPLIFIED_CHINESE) })
}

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
        val proxy = InputConnectionProxy(chinese) { connection }.apply { start(info, false) }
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
    fun deletesMultipleGraphemesInOneCall() = onMain {
        val family = "\uD83D\uDC68\u200D\uD83D\uDC69\u200D\uD83D\uDC67"
        val field = Field("ab$family cd")
        field.proxy.deleteBackward(4)
        assertEquals("ab", field.text)
        assertEquals("ab", field.proxy.contextBefore)
        assertFalse(field.report())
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
    fun returnFaceMatchesTheActionPerformed() = onMain {
        fun face(imeOptions: Int, label: CharSequence? = null, actionId: Int = 0) = InputConnectionProxy(chinese) { null }.apply {
            start(EditorInfo().apply {
                this.imeOptions = imeOptions
                actionLabel = label
                this.actionId = actionId
            }, false)
        }.returnFace

        assertEquals("前往", face(EditorInfo.IME_ACTION_GO))
        assertEquals("搜索", face(EditorInfo.IME_ACTION_SEARCH))
        assertEquals("发送", face(EditorInfo.IME_ACTION_SEND))
        assertEquals("下一项", face(EditorInfo.IME_ACTION_NEXT))
        assertEquals("完成", face(EditorInfo.IME_ACTION_DONE))
        assertEquals("上一项", face(EditorInfo.IME_ACTION_PREVIOUS))
        assertEquals("⏎", face(EditorInfo.IME_ACTION_NONE))
        assertEquals("⏎", face(EditorInfo.IME_ACTION_UNSPECIFIED))
        assertEquals("⏎", face(EditorInfo.IME_ACTION_SEND or EditorInfo.IME_FLAG_NO_ENTER_ACTION))

        assertEquals("打卡", face(EditorInfo.IME_ACTION_SEND, "打卡", actionId = EditorInfo.IME_ACTION_SEND))
        // 自定义 actionLabel 超过 4 字时用 enterAction 同一结果的面；无对应动作则 ⏎。
        assertEquals("发送", face(EditorInfo.IME_ACTION_SEND, "发送一条消息", actionId = EditorInfo.IME_ACTION_SEND))
        assertEquals("前往", face(EditorInfo.IME_ACTION_GO, "很长很长的标签", actionId = EditorInfo.IME_ACTION_GO))
        assertEquals("⏎", face(EditorInfo.IME_ACTION_GO, "很长很长的标签", actionId = 4242))

        // 输入框声明只换行时显示 ⏎ 且按下插入换行；显示“搜索”时按下执行搜索。
        var action = 0
        val search = Field("q") {
            inputType = InputType.TYPE_CLASS_TEXT
            imeOptions = EditorInfo.IME_ACTION_SEARCH
            setOnEditorActionListener { _, id, _ -> action = id; true }
        }
        assertEquals("搜索", search.proxy.returnFace)
        search.proxy.insertText("\n")
        assertEquals(EditorInfo.IME_ACTION_SEARCH, action)
        val noAction = Field("q") { inputType = InputType.TYPE_CLASS_TEXT; imeOptions = EditorInfo.IME_FLAG_NO_ENTER_ACTION }
        assertEquals("⏎", noAction.proxy.returnFace)
        noAction.proxy.insertText("\n")
        assertEquals("q\n", noAction.text)
    }

    @Test
    fun fieldTraitsAndDocumentIdentity() = onMain {
        fun traits(type: Int, options: Int = 0) = InputConnectionProxy(chinese) { null }.apply {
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
        field.view.id = 12345
        val infoWithId = EditorInfo().apply {
            inputType = field.info.inputType
            packageName = "com.example.host"
            fieldId = 12345
        }
        field.proxy.start(infoWithId, false)
        val identity = field.proxy.fieldIdentity
        assertEquals("com.example.host", identity.packageName)
        assertEquals(12345, identity.fieldId)
        assertEquals(field.info.inputType, identity.inputType)
        val first = field.proxy.documentID
        field.proxy.start(infoWithId, true)
        assertEquals(first, field.proxy.documentID)
        assertEquals(identity, field.proxy.fieldIdentity)
        field.proxy.start(infoWithId, false)
        assertNotEquals(first, field.proxy.documentID)
        assertEquals(identity, field.proxy.fieldIdentity)
    }
}
