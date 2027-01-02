package com.clothpath.typeball.core

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Runs one event script from testdata/candidate-commit.json against TypingSession. */
fun runCommitScenario(scenario: JSONObject): Map<String, Any> {
    val scheduler = FakeScheduler()
    val settings = FakeSettings().apply {
        language = InputLanguage.ENGLISH
        animatesCompletions = scenario.getBoolean("animates")
        automaticWordSpace = scenario.getBoolean("autoSpace")
        autoCorrect = false
    }
    val container = FakeContainer()
    val proxy = FakeProxy(scenario.getString("text"))
    proxy.after = if (scenario.isNull("after")) "" else scenario.getString("after")
    val window = scenario.getInt("partialWindow")
    if (window > 0) proxy.partialWindow = window

    val session = TypingSession(
        TypingSession.Host.KEYBOARD_EXTENSION, settings, FakeSounds(), scheduler,
        CandidateEngine(listOf("hello", "help", "pocket")),
    )
    session.attach(container, proxy)
    session.synchronizeField(force = true)
    session.textDidChange()
    scheduler.runBackground()

    val word = scenario.getString("word")
    session.placeCandidatesForTesting(listOf(CandidateItem(word, scenario.getInt("deleteCount"), word)))
    val startInserts = proxy.insertedPayloads.size
    val startDeletes = proxy.deletes
    session.selectCandidate(0)

    val texts = ArrayList<String>()
    val ops = scenario.getJSONArray("ops")
    for (i in 0 until ops.length()) {
        val step = ops.getJSONArray(i)
        scheduler.advance(step.getDouble(0) - scheduler.now())
        when (val action = step.getString(1)) {
            "snapshot" -> Unit
            "delete" -> session.handleKey("delete")
            "key:x" -> session.handleKey("x")
            "key:." -> session.handleKey(".")
            "key:space" -> session.handleKey("space")
            "undo" -> session.restoreCandidate()
            "moveLeft" -> {
                proxy.moveCursor(-1)
                session.textDidChange()
            }
            "switchField" -> {
                proxy.text = "other"
                proxy.after = ""
                proxy.documentID = java.util.UUID.randomUUID()
                session.textDidChange()
            }
            "send" -> {
                proxy.text = ""
                proxy.after = ""
                session.textDidChange()
            }
            "dismiss" -> session.keyboardWillDisappear()
            "cancelAnimation" -> session.stopCompletion()
            "manualTouch" -> container.keyboardView.onManualTouch?.invoke()
            else -> throw IllegalArgumentException("unknown step $action")
        }
        texts.add(proxy.text + proxy.after)
    }
    session.stopCompletion()
    return mapOf(
        "texts" to texts,
        "inserts" to (proxy.insertedPayloads.size - startInserts),
        "deletes" to (proxy.deletes - startDeletes),
    )
}

class EnglishCommitTest {
    private val scheduler = FakeScheduler()
    private val settings = FakeSettings()
    private val container = FakeContainer()
    private val proxy = FakeProxy()
    private val session = TypingSession(
        TypingSession.Host.KEYBOARD_EXTENSION, settings, FakeSounds(), scheduler,
        CandidateEngine(listOf("pocket", "pockets", "hello", "help"), mapOf("my" to listOf("pocket"))),
    )

    private fun start(text: String = "", animates: Boolean = true) {
        settings.animatesCompletions = animates
        settings.automaticWordSpace = true
        settings.language = InputLanguage.ENGLISH
        proxy.text = text
        proxy.insertedPayloads.clear()
        session.attach(container, proxy)
        session.synchronizeField(force = true)
        session.textDidChange()
        scheduler.runBackground()
    }

    private fun place(vararg words: String, deleteCount: Int, suffix: String? = null) {
        val items = words.map { CandidateItem(it, deleteCount, it) }
        session.placeCandidatesForTesting(items)
    }

    @Test
    fun candidateIsInHostDocumentAt0And50And115MsRegardlessOfAnimationSetting() {
        for (animates in listOf(true, false)) {
            start("hello hel", animates)
            val items = listOf(CandidateItem("hello", 3, "hello"), CandidateItem("help", 3, "help"))
            session.placeCandidatesForTesting(items)
            container.onCandidateSelected!!(0)
            assertEquals("hello hello ", proxy.text)
            assertEquals(listOf("lo "), proxy.insertedPayloads)
            scheduler.advance(0.05)
            assertEquals("hello hello ", proxy.text)
            scheduler.advance(0.065)
            assertEquals("hello hello ", proxy.text)
            scheduler.advance(5.0)
            assertEquals("hello hello ", proxy.text)
        }
    }

    @Test
    fun longSuffixCommitsInOneInsertAndOneNetCarriageMove() {
        start("", true)
        container.keyboardView.carets.clear()
        val long = "characteristically"
        session.placeCandidatesForTesting(listOf(CandidateItem(long, 0, long)))
        session.selectCandidate(0)
        assertEquals("$long ", proxy.text)
        assertEquals(listOf("$long "), proxy.insertedPayloads)
        assertEquals("18 格净位移一次完成", listOf((long.length + 1) % 19), container.keyboardView.carets)
        scheduler.advance(2.0)
        assertEquals(listOf((long.length + 1) % 19), container.keyboardView.carets)
    }

    @Test
    fun consecutiveSelectionsDoNotInterleaveOldTimers() {
        start("my poc", true)
        place("pocket", deleteCount = 3)
        session.selectCandidate(0)
        assertEquals("my pocket ", proxy.text)

        // 点完第一个候选后紧接着在正文里继续点第二个补全（模拟连续选词）。
        proxy.text = "my pocket doc"
        session.textDidChange()
        session.placeCandidatesForTesting(listOf(CandidateItem("document", 3, "document")))
        session.selectCandidate(0)
        assertEquals("my pocket document ", proxy.text)

        scheduler.advance(2.0)
        scheduler.runBackground()
        assertEquals("my pocket document ", proxy.text)
        assertEquals(listOf("ket ", "ument "), proxy.insertedPayloads)
    }

    @Test
    fun immediateUndoAndSixSecondExpiry() {
        start("my poc", true)
        place("pocket", deleteCount = 3)
        session.selectCandidate(0)
        assertNotNull(container.undoTitle)
        assertEquals("poc", container.undoTitle)
        container.undo()
        assertEquals("my poc", proxy.text)
        assertNull(container.undoTitle)

        start("my poc", true)
        place("pocket", deleteCount = 3)
        session.selectCandidate(0)
        scheduler.advance(5.9)
        container.undo()
        assertEquals("my poc", proxy.text)

        start("my poc", true)
        place("pocket", deleteCount = 3)
        session.selectCandidate(0)
        scheduler.advance(6.1)
        assertNull(container.undoTitle)
        container.undo()
        assertEquals("my pocket ", proxy.text)
    }

    @Test
    fun backspaceAtZeroDeletesOneCharacterAndTimersAddNothing() {
        start("hel", true)
        place("hello", deleteCount = 3)
        session.selectCandidate(0)
        session.handleKey("delete")
        assertEquals("hello", proxy.text)
        scheduler.advance(2.0)
        assertEquals("hello", proxy.text)
        assertEquals(listOf("lo "), proxy.insertedPayloads)
    }

    @Test
    fun candidateCommitInsertsDirectlyWithoutKeyReplayAnimation() {
        for (host in listOf(TypingSession.Host.KEYBOARD_EXTENSION, TypingSession.Host.IN_APP_DEMO)) {
            val s = TypingSession(
                host, FakeSettings().apply { animatesCompletions = true; automaticWordSpace = true },
                FakeSounds(), scheduler, CandidateEngine(listOf("hello", "help")),
            )
            val c = FakeContainer()
            val p = FakeProxy("hel")
            s.attach(c, p)
            s.synchronizeField(force = true)
            s.textDidChange()
            scheduler.runBackground()
            s.placeCandidatesForTesting(listOf(CandidateItem("hello", 3, "hello")))
            s.selectCandidate(0)
            assertEquals("hello ", p.text)
            assertTrue("点击单词应直接输入，不再回放按键动画", c.keyboardView.animated.isEmpty())
            scheduler.advance(1.0)
            assertEquals("hello ", p.text)
            assertTrue(c.keyboardView.animated.isEmpty())
        }
    }

    @Test
    fun floatingCursorProxyReceivesContinuous2DDragAndSkipsMidDragCandidateRefresh() {
        var began = 0
        var ended = 0
        val deltas = ArrayList<Pair<Float, Float>>()
        val floatingProxy = object : TypistTextProxy {
            override var contextBefore: String? = "line one\nline two"
            override val contextAfter: String? = ""
            override val supportsFloatingCursor = true
            override fun beginFloatingCursor() { began += 1 }
            override fun updateFloatingCursor(dxDp: Float, dyDp: Float) { deltas.add(dxDp to dyDp) }
            override fun endFloatingCursor() { ended += 1 }
            override fun moveCursor(steps: Int) {}
            override fun insertText(text: String) {}
            override fun deleteBackward() {}
        }
        val c = FakeContainer()
        var continuous = false
        var dragHandler: ((Float, Float) -> Unit)? = null
        val kb = object : TypingKeyboardView by c.keyboardView {
            override var usesContinuousCursorDrag: Boolean
                get() = continuous
                set(value) { continuous = value }
            override var onCursorDrag: ((Float, Float) -> Unit)?
                get() = dragHandler
                set(value) { dragHandler = value }
        }
        val wrapper = object : TypingContainer by c {
            override val keyboardView: TypingKeyboardView = kb
        }
        val demo = TypingSession(TypingSession.Host.IN_APP_DEMO, FakeSettings(), FakeSounds(), scheduler)
        demo.attach(wrapper, floatingProxy)
        assertTrue(continuous)
        kb.onCursorMode?.invoke(true)
        dragHandler?.invoke(-12f, -24f)
        demo.textDidChange()
        kb.onCursorMode?.invoke(false)
        assertEquals(1, began)
        assertEquals(1, ended)
        assertEquals(listOf(-12f to -24f), deltas)
    }

    @Test
    fun attachNewProxyAbandonsOldFieldAnimation() {
        start("hel", true)
        place("hello", deleteCount = 3)
        session.selectCandidate(0)
        val oldText = proxy.text
        val second = FakeProxy("second field")
        session.attach(container, second)
        scheduler.advance(2.0)
        assertEquals("hello ", proxy.text)
        assertEquals("second field", second.text)
        assertEquals("hello ", oldText)
    }

    @Test
    fun batchEditWrapsReplacementAndFakeProxySeesPairs() {
        start("helx", true)
        proxy.batchEvents.clear()
        session.placeCandidatesForTesting(listOf(CandidateItem("hello", 4, "hello")))
        session.selectCandidate(0)
        assertEquals("hello ", proxy.text)
        assertEquals(listOf("begin", "end"), proxy.batchEvents)
    }

    @Test
    fun candidateCommitWorksWithPartialContextWindow() {
        start("0123456789 prefix hel", true)
        proxy.partialWindow = 6
        session.textDidChange()
        scheduler.runBackground()
        place("hello", deleteCount = 3)
        session.selectCandidate(0)
        assertEquals("0123456789 prefix hello ", proxy.text)
        scheduler.advance(1.0)
        assertEquals("0123456789 prefix hello ", proxy.text)
    }

    @Test
    fun tenKeysPerSecondForSixtySimulatedSecondsHasNoLossDuplicationOrReorder() {
        start("", true)
        proxy.traits = FieldTraits(autocapitalizationType = AutocapitalizationType.NONE)
        session.synchronizeField(force = true)
        session.textDidChange()
        val expected = StringBuilder()
        val letters = "etaoinshrdlucmfwypvbgkjqxz"
        for (index in 0 until 600) {
            val t = index * 0.1
            scheduler.advance(t - scheduler.now())
            if (index > 0 && index % 15 == 0) {
                // 每 15 键插一次候选点选（开着补打动画，制造画面并发）。
                val word = "pocket"
                expected.append('z')
                session.handleKey("z")
                session.placeCandidatesForTesting(listOf(CandidateItem(word, 1, word)))
                session.selectCandidate(0)
                expected.deleteCharAt(expected.length - 1)
                expected.append(word).append(' ')
            } else {
                val ch = letters[(index * 7) % letters.length]
                expected.append(ch)
                session.handleKey(ch.toString())
            }
            assertEquals("at event $index (t=$t)", expected.toString(), proxy.text)
        }
        scheduler.advance(5.0)
        assertEquals(expected.toString(), proxy.text)
    }

    @Test
    fun traceIntervalsAreSeparatedAndClockControllable() {
        var fakeNow = 0.0
        val traceClockBackup = KeyboardPerfTrace.clock
        try {
            KeyboardPerfTrace.clock = { fakeNow }
            KeyboardPerfTrace.reset()
            KeyboardPerfTrace.mark(KeyboardPerfEvent.TOUCH)
            fakeNow += 0.008
            KeyboardPerfTrace.mark(KeyboardPerfEvent.KEY_DOWN_FIRST_FRAME)
            fakeNow += 0.004
            KeyboardPerfTrace.mark(KeyboardPerfEvent.TEXT_COMMIT)
            fakeNow += 0.012
            KeyboardPerfTrace.mark(KeyboardPerfEvent.CANDIDATES_SHOWN)
            fakeNow += 0.05
            KeyboardPerfTrace.mark(KeyboardPerfEvent.KEYBOARD_FOCUS)
            fakeNow += 0.03
            KeyboardPerfTrace.mark(KeyboardPerfEvent.KEYBOARD_READY)

            val m = KeyboardPerfTrace.intervals()
            assertEquals(0.008, m.touchToKeyDownFirstFrame.single(), 1e-9)
            assertEquals(0.012, m.touchToTextCommit.single(), 1e-9)
            assertEquals(0.024, m.touchToCandidatesShown.single(), 1e-9)
            assertEquals(0.03, m.keyboardAppearToReady.single(), 1e-9)
        } finally {
            KeyboardPerfTrace.clock = traceClockBackup
            KeyboardPerfTrace.reset()
        }
    }

    @Test
    fun performanceBaselineOnSimulatedHost() {
        val traceClockBackup = KeyboardPerfTrace.clock
        KeyboardPerfTrace.clock = { System.nanoTime() / 1_000_000_000.0 }
        KeyboardPerfTrace.reset()
        try {
            start("pock")
            val word = session.let { container.words }
            assertTrue(word.isNotEmpty())
            // 200 次候选点选 + 重打前缀，统计候选点选阶段的 touch->commit 与 touch->candidates。
            val lookupSamples = ArrayList<Double>()
            val commitSamples = ArrayList<Double>()
            val shownSamples = ArrayList<Double>()
            for (i in 0 until 200) {
                proxy.text = if (i % 2 == 0) "poc" else "hel"
                session.textDidChange()
                val t0 = System.nanoTime()
                scheduler.runBackground()
                lookupSamples.add((System.nanoTime() - t0) / 1e6)
                KeyboardPerfTrace.reset()
                session.placeCandidatesForTesting(listOf(CandidateItem("pocket", 3, "pocket")))
                session.selectCandidate(0)
                scheduler.runBackground()
                assertTrue(proxy.text.endsWith(" "))
                val m = KeyboardPerfTrace.intervals()
                commitSamples.addAll(m.touchToTextCommit)
            }
            for (i in 0 until 200) {
                proxy.text = if (i % 2 == 0) "po" else "he"
                session.textDidChange()
                scheduler.runBackground()
                KeyboardPerfTrace.reset()
                KeyboardPerfTrace.mark(KeyboardPerfEvent.TOUCH)
                session.handleKey(if (i % 2 == 0) "c" else "l")
                scheduler.runBackground()
                val snap = KeyboardPerfTrace.snapshot()
                val touch = snap.firstOrNull { it.event == KeyboardPerfEvent.TOUCH }
                val shown = snap.firstOrNull { it.event == KeyboardPerfEvent.CANDIDATES_SHOWN }
                if (touch != null && shown != null) shownSamples.add(shown.time - touch.time)
            }
            fun summary(values: List<Double>) = mapOf(
                "n" to values.size,
                "p50" to Math.round(KeyboardPerfTrace.percentile(0.5, values) * 1_000_000) / 1000.0,
                "p95" to Math.round(KeyboardPerfTrace.percentile(0.95, values) * 1_000_000) / 1000.0,
                "max" to Math.round((values.maxOrNull() ?: 0.0) * 1_000_000) / 1000.0,
            )
            val report = mapOf(
                "candidateCommitMs" to summary(commitSamples),
                "candidateShownAfterTouchMs" to summary(shownSamples),
                "lookupDispatchMs" to summary(lookupSamples),
            )
            println("04A_BASELINE_JSON_ANDROID=" + JSONObject(report as Map<String, Any>).toString())
            assertEquals(200, commitSamples.size)
            assertEquals(200, shownSamples.size)
        } finally {
            KeyboardPerfTrace.clock = traceClockBackup
            KeyboardPerfTrace.reset()
        }
    }
}
