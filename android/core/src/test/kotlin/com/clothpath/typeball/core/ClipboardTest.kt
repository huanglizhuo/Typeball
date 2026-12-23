package com.clothpath.typeball.core

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** R32: what is kept and offered, and the paste button. */
class ClipboardTest {
    @get:Rule val folder = TemporaryFolder()
    private var time = 1_000_000_000L
    private val file by lazy { File(folder.root, "clipboard") }
    private fun history() = ClipboardHistory(file) { time }
    private fun texts() = history().items().map { it.text }

    @Test
    fun keepsTheLastTwentyForOneHourAndPinnedUntilRemoved() {
        for (i in 1..25) history().add("t$i", ++time)
        assertEquals((25 downTo 6).map { "t$it" }, texts())
        history().setPinned("t6", true)
        time += ClipboardHistory.KEPT_MILLIS + 1
        assertEquals(listOf("t6"), texts())
        // Expired text is gone from the file, not only hidden.
        assertFalse(file.readBytes().toString(Charsets.UTF_8).contains("t25"))
        history().setPinned("t6", false)
        assertEquals(listOf("t6"), texts())
        time += ClipboardHistory.KEPT_MILLIS
        assertEquals(emptyList<String>(), texts())
        assertFalse(file.exists())
    }

    @Test
    fun theSameTextOnceLongTextNeverPinnedOnTop() {
        history().add("a", ++time)
        history().add("b", ++time)
        history().setPinned("a", true)
        history().add("a", ++time)
        history().add("x".repeat(ClipboardHistory.MAX_LENGTH + 1), ++time)
        history().add("  \n", ++time)
        assertEquals(listOf("a" to true, "b" to false), history().items().map { it.text to it.pinned })
    }

    @Test
    fun clearingDeletesAndOffKeepsOnlyPinned() {
        history().add("a", ++time)
        history().add("b", ++time)
        history().setPinned("a", true)
        history().clearUnpinned()
        assertEquals(listOf("a"), texts())
        history().delete("a")
        assertFalse(file.exists())
        history().add("c", ++time)
        history().clear()
        assertFalse(file.exists())
    }

    @Test
    fun aCorruptedFileIsDropped() {
        file.writeBytes(byteArrayOf(0, 0, 0, 3, 1, 2))
        assertEquals(emptyList<String>(), texts())
        assertFalse(file.exists())
        history().add("a", ++time)
        assertEquals(listOf("a"), texts())
    }

    @Test
    fun whatIsKeptAndOffered() {
        val plain = FieldTraits()
        val password = FieldTraits(isPassword = true)
        val private = FieldTraits(noPersonalizedLearning = true)
        assertTrue(ClipboardHistory.keeps(false, plain))
        assertFalse(ClipboardHistory.keeps(true, plain))
        assertFalse(ClipboardHistory.keeps(false, password))
        assertFalse(ClipboardHistory.keeps(false, private))
        assertTrue(ClipboardHistory.offers(0, false, false, plain))
        assertTrue(ClipboardHistory.offers(0, false, true, plain))
        assertTrue(ClipboardHistory.offers(0, false, false, private))
        assertFalse(ClipboardHistory.offers(0, false, true, private))
        assertFalse(ClipboardHistory.offers(0, false, false, password))
        assertFalse(ClipboardHistory.offers(0, true, false, plain))
        assertFalse(ClipboardHistory.offers(ClipboardHistory.OFFERED_MILLIS, false, false, plain))
    }

    private val scheduler = FakeScheduler()
    private val container = FakeContainer()
    private val proxy = FakeProxy("x ")
    private var done = 0

    private fun session() = TypingSession(
        TypingSession.Host.KEYBOARD_EXTENSION, FakeSettings(), FakeSounds(), scheduler,
        CandidateEngine(listOf("pocket")), PinyinEngine(FakeRime()),
    ).also {
        it.attach(container, proxy)
        scheduler.runBackground()
    }

    @Test
    fun pasteIsOneInsertionWithOneUndo() {
        val session = session()
        val long = "copied ".repeat(2000)
        session.offerPaste("copied", 100.0, { long }) { done++ }
        assertEquals("paste:copied", container.undoTitle)
        container.undo()
        assertEquals("x $long", proxy.text)
        assertEquals(1, done)
        assertEquals("", container.undoTitle)
        container.undo()
        assertEquals("x ", proxy.text)
    }

    @Test
    fun typingDismissesAndTimeRemovesTheButton() {
        val session = session()
        session.offerPaste(null, 100.0, { "secret" }) { done++ }
        container.onKey!!("a")
        assertNull(container.undoTitle)
        assertEquals(1, done)

        session.offerPaste(null, 5.0, { "secret" }) { done++ }
        scheduler.advance(6.0)
        assertNull(container.undoTitle)
        assertEquals(1, done)
    }
}
