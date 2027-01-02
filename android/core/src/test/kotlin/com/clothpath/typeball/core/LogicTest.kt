package com.clothpath.typeball.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.atan
import kotlin.math.min
import kotlin.math.tan

/**
 * The iOS XCTest logic cases. SettingsTests and theme/skin storage belong to :app; the
 * height calibration tests have no Android counterpart.
 */
class InputLanguageTest {
    @Test
    fun languageDefaultFollowsTheSystemLanguage() {
        for (tag in listOf("zh-Hans-CN", "zh-CN", "zh", "zh-Hans-HK", "zh-Hans", "zh_CN")) {
            assertEquals(tag, InputLanguage.CHINESE, InputLanguage.preferred(listOf(tag)))
        }
        for (tag in listOf("zh-Hant-TW", "zh-Hant", "zh-TW", "zh-HK", "zh-MO", "en-US", "ja", "")) {
            assertEquals(tag, InputLanguage.ENGLISH, InputLanguage.preferred(listOf(tag)))
        }
        assertEquals(InputLanguage.ENGLISH, InputLanguage.preferred(emptyList()))
        assertEquals(InputLanguage.ENGLISH, InputLanguage.preferred(listOf("en-US", "zh-Hans-CN")))
    }
}

class AutoCapitalizeTest {
    private fun caps(context: String?, type: AutocapitalizationType = AutocapitalizationType.SENTENCES) =
        AutoCapitalize.shouldCapitalize(context, type)

    @Test
    fun rules() {
        for (context in listOf("", "Hello. ", "Wow! ", "Really?\n", "line one\n", "   ")) assertTrue(context, caps(context))
        for (context in listOf("Hello wor", "Hello ", null)) assertFalse("$context", caps(context))
        assertTrue(caps("", AutocapitalizationType.WORDS))
        assertTrue(caps("hello ", AutocapitalizationType.WORDS))
        assertFalse(caps("hel", AutocapitalizationType.WORDS))
        assertFalse(caps("Hello. ", AutocapitalizationType.NONE))
        assertTrue(caps("mid word ", AutocapitalizationType.ALL_CHARACTERS))
    }
}

class CandidateEngineTest {
    private val engine = CandidateEngine(englishStore)
    private fun items(context: String?, nearby: Map<Int, String> = emptyMap()) = engine.candidates(context, nearby)
    private fun first(context: String, nearby: Map<Int, String> = emptyMap()) = items(context, nearby).first().word

    @Test
    fun vocabulary() {
        assertTrue(engine.vocabularyCount > 30_000)
        assertTrue(engine.words.containsAll(listOf("pocket", "typewriter", "world")))
    }

    @Test
    fun wordListFallbackWithoutADatabase() {
        val list = CandidateEngine(null, resources.resolve("wordlist.txt").readText())
        assertTrue(list.words.size > 500 && "pocket" in list.words)
        assertEquals(CandidateEngine.fallbackWords, CandidateEngine(null).words)
    }

    @Test
    fun completionAndReplacement() {
        val item = items("my pock").first()
        assertEquals(CandidateItem("pocket", 4, "pocket"), item)
        assertEquals("my pocket", CandidateEngine.apply(item, "my pock"))
        assertEquals("a pocket", CandidateEngine.apply(items("a pock").first(), "a pock"))
        assertTrue(items("my pock").size <= CandidateEngine.maxCompletionCount)
        assertTrue(items("ty").isNotEmpty() && items("ty").all { it.word.startsWith("ty") && it.word != "ty" })
        assertEquals("Pocket", first("Pock"))
        assertEquals("POCKET", first("POCK"))
        assertTrue(items("hello worl").any { it.word == "world" })
        val small = CandidateEngine(listOf("pock", "pocket", "pockets", "pocketbook", "poem"))
        assertEquals(listOf("pocket", "pockets"), small.candidates("my pock").map { it.word })
        assertEquals(1, CandidateEngine(listOf("pocket", "poem")).candidates("poc").size)
    }

    @Test
    fun currentWord() {
        assertEquals("pock", CandidateEngine.currentWord("my pock"))
        assertEquals("Pock", CandidateEngine.currentWord("Pock"))
        assertEquals("worl", CandidateEngine.currentWord("hello worl"))
        assertEquals("don’t", CandidateEngine.currentWord("I don’t"))
        for (context in listOf("my ", "hello.", null, "")) assertNull(CandidateEngine.currentWord(context))
    }

    @Test
    fun chineseBoundaryBeforeEnglishWord() {
        assertEquals("hel", CandidateEngine.currentWord("你好hel"))
        assertNull(CandidateEngine.currentWord("你好"))
        val modelItems = items("你好hel")
        assertTrue(modelItems.isNotEmpty())
        for (item in modelItems) {
            assertEquals(3, item.deleteCount)
            assertEquals("你好" + item.word, CandidateEngine.apply(item, "你好hel"))
        }
        val hello = CandidateEngine(listOf("help", "hello")).candidates("你好hel").first { it.word == "hello" }
        assertEquals("你好hello", CandidateEngine.apply(hello, "你好hel"))
        assertEquals("don't", CandidateEngine.currentWord("你好don't"))
        assertEquals("don’t", CandidateEngine.currentWord("你好I don’t"))
        assertEquals("café", CandidateEngine.currentWord("你好café"))
        assertEquals("teh", CandidateEngine.correctableWord("你好teh", null))
        assertEquals("teh", CandidateEngine.correctableWord("teh", "你好"))
        assertEquals("teh", CandidateEngine.correctableWord("𠀀teh", "𠀀"))
        assertNull(CandidateEngine.correctableWord("teh", "x"))
        assertNull(CandidateEngine.correctableWord("teh", "2"))
    }

    @Test
    fun correctionsAndNextWords() {
        val correction = items("my pockrt").first()
        assertEquals("my pocket", CandidateEngine.apply(correction, "my pockrt"))
        assertEquals(6, correction.deleteCount)
        assertEquals("hello", first("gello"))
        assertEquals("book", first("vook"))
        assertEquals("cook", first("vook", mapOf(0 to "c")))
        assertEquals("look", first("to vook"))
        assertEquals("for", first("thank you "))
        assertNotEquals(items("are you "), items("can you "))
        assertTrue(items("pockte").any { it.word == "pocket" })
        assertTrue(items("teh").any { it.word == "the" })
        val next = items("my ")
        assertEquals(2, next.size)
        assertTrue(next.any { it.word == "own" })
        assertTrue(next.all { it.deleteCount == 0 && it.insertText == it.word + " " })
        for (context in listOf(null, "", "hello.", "zzzzz ", "my\n")) assertTrue("$context", items(context).isEmpty())
    }
}

class InputEngineTest {
    private fun type(
        keys: List<String>,
        buffer: FakeProxy = FakeProxy(),
        engine: KeyboardInputEngine = KeyboardInputEngine(),
        caps: AutocapitalizationType = AutocapitalizationType.SENTENCES,
        start: Double = 0.0,
        interval: Double = 0.05,
    ): String {
        var time = start
        fun sync() = engine.setAutoCapitalize(
            AutoCapitalize.shouldCapitalize(buffer.contextBefore, caps), buffer.contextBefore)
        for (key in keys) {
            sync()
            val event = engine.handleKey(key, time)
            if (event.deleteCount > 0) buffer.deleteBackward()
            event.insertedText?.let { buffer.insertText(it) }
            sync()
            time += interval
        }
        return buffer.text
    }

    private fun letters(text: String) = text.map { if (it == ' ') "space" else it.toString() }

    @Test
    fun sequences() {
        val keys = listOf("t", "space", "t", "delete", "t")
        assertEquals("T t", type(keys))
        assertEquals("t t", type(keys, caps = AutocapitalizationType.NONE))
        val line1 = letters("a typewriter in my pocket") + listOf("numbers", ".", "letters", "return")
        val line2 = letters("it") + listOf("numbers", "'", "letters", "s", "space", "numbers", "1", "0", ".", "4", "2", "!")
        assertEquals("A typewriter in my pocket.\nIt's 10.42!", type(line1 + line2))
        // 不自动大写，只看手动 Shift（句首亮着时再按是取消）。
        val none = AutocapitalizationType.NONE
        assertEquals("Hello", type(listOf("shift") + letters("hello"), caps = none))
        assertEquals("HE", type(listOf("shift", "h", "shift", "e"), caps = none))
        assertEquals("Hello. World ", type(letters("world "), FakeProxy("Hello. "), start = 100.0))
        assertEquals("Hello. w", type(listOf("w"), FakeProxy("Hello. "), caps = AutocapitalizationType.NONE))
        assertEquals("123[]4abc", type(listOf("numbers", "1", "2", "3", "symbols", "[", "]", "numbers", "4", "letters", "a", "b", "c")))
        assertEquals("type".repeat(60), type(List(60) { letters("type") }.flatten(), caps = AutocapitalizationType.NONE))
        assertEquals("t".repeat(50), type(List(50) { "t" }, caps = AutocapitalizationType.NONE))
        assertEquals(" \n", type(listOf("symbols", "space", "return", "letters")))
    }

    @Test
    fun shiftLockAndReset() {
        val engine = KeyboardInputEngine()
        engine.handleKey("shift", 0.0)
        engine.handleKey("shift", 0.2)
        assertEquals(ShiftState.LOCKED, engine.shift)
        assertEquals("⇪", KeyboardLayout.rows(engine.page, engine.shift)[2].first().label)
        assertEquals("E", engine.handleKey("e", 0.25).insertedText)
        assertEquals(ShiftState.LOCKED, engine.shift)
        engine.handleKey("numbers", 1.0)
        assertEquals(ShiftState.OFF, engine.shift)
        engine.handleKey("letters", 1.1)
        for (key in listOf(FunctionKeyID.nextKeyboard, "emoji", "😀")) assertNull(engine.handleKey(key).insertedText)
    }

    @Test
    fun manualOneShotShiftSlowTapTurnsItOffFastTapLocks() {
        val engine = KeyboardInputEngine()
        assertEquals(ShiftState.OFF, engine.shift)

        fun tap(at: Double, expected: ShiftState) {
            val event = engine.handleKey("shift", at)
            assertEquals(expected, engine.shift)
            assertTrue(event.shiftChanged)
        }

        // 关 → 单击亮 → 慢速单击灭 → 单击亮 → 快速再击锁定 → 单击灭。
        tap(0.0, ShiftState.ONE_SHOT)
        tap(0.5, ShiftState.OFF)
        tap(1.0, ShiftState.ONE_SHOT)
        tap(1.1, ShiftState.LOCKED)
        tap(2.0, ShiftState.OFF)
        assertEquals("a", engine.handleKey("a", 2.1).insertedText)
    }
}

class LayoutTest {
    @Test
    fun keyIDContract() {
        for (language in InputLanguage.entries) {
            for (page in KeyboardPage.entries) {
                val ten = page != KeyboardPage.LETTERS
                val rows = KeyboardLayout.rows(page, language = language)
                assertEquals(if (ten) listOf(10, 9, 9, 7) else listOf(10, 9, 9, 6), rows.map { it.size })
                assertEquals(FunctionKeyID.delete, rows[2].last().id)
                assertEquals(listOf(FunctionKeyID.nextKeyboard, FunctionKeyID.space), rows[3].slice(1..2).map { it.id })
                assertEquals(FunctionKeyID.`return`, rows[3][3].id)
                assertTrue(rows.flatten().all { it.id.length == 1 || it.id in FunctionKeyID.allIDs })
                if (ten) {
                    val secondTenth = KeyboardLayout.rows(page).let { row2 ->
                        // 第十键在末尾槽 34，键面与 id 相同。
                        row2[3].last().id
                    }
                    assertEquals(secondTenth, rows[3].last().id)
                    assertEquals(rows[3].last().id, KeyboardLayout.rows(page, language = language)[3].last().id)
                }
                val engine = KeyboardInputEngine()
                rows.flatten().forEach { key ->
                    engine.handleKey(FunctionKeyID.letters, 1.0)
                    val event = engine.handleKey(key.id, 1.0)
                    if (key.id.length == 1) assertEquals(key.id.length, event.insertedText?.length)
                    engine.reset()
                }
            }
        }
    }
}

class SelectricTest {
    @Test
    fun soundFollowsContactAndRecoil() {
        for (fps in listOf(30, 60, 120)) {
            val cues = SelectricStrikeCues()
            assertEquals(
                listOf(SelectricSound.RIBBON, SelectricSound.IMPACT, SelectricSound.SPRING),
                (-2..fps).mapNotNull { cues.advance(it.toDouble() / fps) },
            )
        }
        assertTrue(SelectricMotion.escapement > SelectricMotion.contact)
        assertTrue(SelectricMotion.escapement < SelectricMotion.rebound)
    }

    /** R61: the plate sits between the opening and the first row, covers neither and blocks no touch. */
    private data class Reference(val bed: SelectricLayout.Keybed, val bay: Float, val first: Float, val pitch: Float)

    @Test
    fun nameplateSitsInTheGapAndNeverBlocksATouch() {
        fun check(bed: SelectricLayout.Keybed, expected: Boolean, name: String) {
            val plate = bed.nameplate
            assertEquals(name, expected, plate != null)
            if (plate == null) return
            assertTrue(name, plate.minY > bed.bay.maxY)
            assertTrue(name, plate.maxY < bed.keys[0].minY)
            assertTrue(name, bed.keys.filterNot { it.isEmpty }.none {
                it.minX < plate.maxX && plate.minX < it.maxX && it.minY < plate.maxY && plate.minY < it.maxY
            })
            assertTrue(name, bed.hit(LayoutPoint(plate.midX, (plate.minY + plate.maxY) / 2)) in 0 until 10)
        }
        for ((phone, expected) in listOf(
            Triple(320f, 568f, 0f) to false, Triple(360f, 780f, 34f) to false, Triple(375f, 667f, 0f) to false,
            Triple(375f, 812f, 34f) to true, Triple(390f, 844f, 34f) to true, Triple(412f, 915f, 34f) to true,
            Triple(430f, 932f, 34f) to true, Triple(440f, 956f, 34f) to true,
        )) {
            val (w, screenH, safe) = phone
            val size = SelectricLayout(LayoutSize(w, SelectricLayout.phoneHeight(w, screenH) + safe), safe).bed.size
            check(SelectricLayout.Keybed.forDisplay(size), expected, "${w}x$screenH")
        }
        for ((host, expected) in listOf(
            Triple(768f, 340f, 20f) to true, Triple(1024f, 360f, 20f) to true, Triple(1366f, 394f, 20f) to true,
            Triple(844f, 190f, 12f) to false, Triple(568f, 160f, 0f) to false,
        )) {
            val (w, h, safe) = host
            val size = SelectricLayout(LayoutSize(w, h), safe).displayed().bed.size
            val bed = if (h < 215) SelectricLayout.Keybed.forDisplay(size, compactLandscape = true)
                else SelectricLayout.Keybed.forDisplay(size)
            check(bed, expected, "${w}x$h")
        }
    }

    @Test
    fun touchGeometryAcrossHostSizes() {
        fun inside(outer: LayoutSize, r: LayoutRect) =
            r.minX >= 0 && r.minY >= 0 && r.maxX <= outer.width + 0.001f && r.maxY <= outer.height + 0.001f
        for ((width, height, safe) in listOf(
            Triple(320, 216, 0), Triple(375, 291, 0), Triple(390, 336, 34), Triple(393, 320, 34), Triple(430, 355, 34),
            Triple(440, 370, 34), Triple(844, 190, 12), Triple(320, 360, 20), Triple(768, 360, 20),
            Triple(1024, 360, 20), Triple(1366, 394, 20),
        )) {
            val layout = SelectricLayout(LayoutSize(width.toFloat(), height.toFloat()), safe.toFloat())
            assertTrue(layout.bed.maxY <= height - safe + 0.001f)
            val bed = SelectricLayout.Keybed(layout.bed.size)
            assertNull(bed.hit(LayoutPoint(bed.bay.midX, bed.bay.midY)))
            assertEquals(35, bed.keys.size)
            assertTrue(bed.keys[34].isEmpty)
            bed.keys.forEachIndexed { index, key ->
                if (key.isEmpty) return@forEachIndexed
                assertTrue(inside(layout.bed.size, key))
                assertTrue(key.minY > bed.bay.maxY)
                assertFalse(bed.keys.take(index).any {
                    min(it.maxX, key.maxX) > maxOf(it.minX, key.minX) && min(it.maxY, key.maxY) > maxOf(it.minY, key.minY)
                })
                for (offset in listOf(0.05f, 0.5f, 0.95f)) {
                    assertEquals(index, bed.hit(LayoutPoint(key.minX + offset * key.width, key.midY)))
                }
            }
            val left = bed.carriage(0f)
            val right = bed.carriage(1f)
            assertEquals(left, bed.carriage(-1f))
            assertEquals(right, bed.carriage(2f))
            assertEquals(0f, bed.pane(0f).minX, 0.001f)
            assertEquals(bed.bay.width, bed.pane(1f).maxX, 0.001f)
            assertEquals(left.midX, bed.pane(0f).midX, 0.001f)
            assertEquals(right.midX, bed.pane(1f).midX, 0.001f)
            assertTrue(bed.pane(0f).width > bed.elementFrame.width)
            assertTrue(left.midX < right.midX)
            assertTrue(inside(left.size, bed.elementFrame))
        }
    }

    @Test
    fun portraitPitchSharesBayAndGapWithoutGrowingTotalHeight() {
        val phones = listOf(
            Triple(320f, 568f, 0f), Triple(360f, 780f, 34f), Triple(375f, 667f, 0f), Triple(375f, 812f, 34f),
            Triple(390f, 844f, 34f), Triple(412f, 915f, 34f), Triple(430f, 932f, 34f)
        )
        for ((w, screenH, safe) in phones) {
            val body = SelectricLayout.phoneHeight(w, screenH)
            val layout = SelectricLayout(LayoutSize(w, body + safe), safe)
            val bed = SelectricLayout.Keybed(layout.bed.size)
            val sy = layout.bed.height / 286
            val sx = w / 390
            assertEquals(body * 38 / 324, layout.bar.height, 0.001f)
            assertEquals(body, layout.bed.maxY, 0.001f)
            val pitch = bed.rows[0].height
            assertTrue(bed.keys[0].minY - bed.bay.height >= 3.5f * sy - 0.001f)
            val unit = min(bed.bay.height / 56, bed.bay.width / 368)
            assertTrue(unit >= 0.85f * min(sy, sx) - 0.0001f)
            val maxPitch = ((71 + 4 * 52.5f) * sy - (0.85f * min(sy, sx) * 56 + 3.5f * sy)) / 4
            // R61：矮屏首行让位给行距 51。
            val wanted = if (sy < 1) maxOf(51f, 52.5f * sy) else 52.5f * sy
            if (pitch < wanted - 0.0001f) {
                assertEquals("width $w", maxPitch, pitch, 0.001f)
            } else {
                assertEquals(wanted, pitch, 0.001f)
            }
            if (w == 390f) assertEquals(52.5f, pitch, 0.001f)
            for (fraction in listOf(-1f, 0f, 0.5f, 1f, 2f)) {
                val c = bed.carriage(fraction)
                val e = bed.elementFrame
                val x = bed.bay.minX + c.minX + e.minX
                val y = bed.bay.minY + c.minY + e.minY
                val ball = LayoutRect(x, y, e.width, e.height)
                // In container coordinates the ball stays below the candidate bar.
                assertTrue(ball.minY + layout.bar.maxY >= layout.bar.maxY - 0.001f)
                assertTrue(ball.maxY <= bed.bay.maxY + 0.001f)
                assertTrue(ball.maxY < bed.keys[0].minY)
                assertTrue(ball.minX >= bed.bay.minX - 0.001f)
                assertTrue(ball.maxX <= bed.bay.maxX + 0.001f)
            }
        }
    }

    @Test
    fun displayedPortraitPhoneTrimsTheBayIntoTallerRows() {
        for ((w, screenH, safe) in listOf(
            Triple(320f, 568f, 0f), Triple(360f, 780f, 34f), Triple(390f, 844f, 34f), Triple(430f, 932f, 34f),
        )) {
            val size = SelectricLayout(LayoutSize(w, SelectricLayout.phoneHeight(w, screenH) + safe), safe).bed.size
            val full = SelectricLayout.Keybed(size)
            val bed = SelectricLayout.Keybed.forDisplay(size)
            assertEquals(full.bay.height * 48 / 56, bed.bay.height, 0.001f)
            assertEquals(full.keys[31].maxY, bed.keys[31].maxY, 0.001f)
            for (slot in listOf(0, 10, 19, 30)) assertTrue(bed.keys[slot].height > full.keys[slot].height)
            // The ball is as large as the untrimmed bay allows.
            assertTrue(bed.elementFrame.width >= full.elementFrame.width - 0.001f)
            val frame = bed.elementFrame
            val centre = bed.carriage(0.5f).minY + frame.midY
            assertEquals(bed.bay.height / 2, centre, 0.001f)
            // The lens, 0.56 of the ball radius, is never cut.
            assertTrue(0.56f * frame.width / SelectricLayout.Keybed.cameraSpan <= bed.bay.height / 2)
        }
        // R61 on the 390 x 286 reference bed: trimmed opening 48, first row 63, pitch 54.5, keys 45.5;
        // untrimmed 56, 71, 52.5, 43.5. The last row ends at 272 in both.
        for ((reference, bay, first, pitch) in listOf(
            Reference(SelectricLayout.Keybed.forDisplay(LayoutSize(390f, 286f)), 48f, 63f, 54.5f),
            Reference(SelectricLayout.Keybed(LayoutSize(390f, 286f)), 56f, 71f, 52.5f),
        )) {
            assertEquals(bay, reference.bay.height, 0.001f)
            assertEquals(first, reference.keys[0].minY, 0.001f)
            for (r in 0 until 4) assertEquals(pitch, reference.rows[r].height, 0.001f)
            for (slot in listOf(0, 10, 19, 30)) assertEquals(pitch - 9, reference.keys[slot].height, 0.001f)
            assertEquals(272f, reference.keys[31].maxY, 0.001f)
            val plate = reference.nameplate!!
            assertEquals(152f / 3, plate.width, 0.001f)
            assertEquals(29f / 3, plate.height, 0.001f)
            assertEquals(195f, plate.midX, 0.001f)
            assertEquals((bay + first) / 2, (plate.minY + plate.maxY) / 2, 0.001f)
        }
        for ((w, h, safe) in listOf(Triple(844f, 190f, 12f), Triple(768f, 340f, 20f), Triple(1366f, 394f, 20f))) {
            val size = SelectricLayout(LayoutSize(w, h), safe).bed.size
            val bed = SelectricLayout.Keybed.forDisplay(size)
            val full = SelectricLayout.Keybed(size, compactLandscape = bed.compactLandscape)
            assertEquals(full.bay, bed.bay)
            assertEquals(full.keys, bed.keys)
            assertEquals(full.rows, bed.rows)
            assertEquals(full.elementFrame, bed.elementFrame)
            assertEquals(full.carriage(0.3f), bed.carriage(0.3f))
        }
    }

    @Test
    fun bottomRowOrderAndWidthsWithAndWithoutASideKey() {
        val order = listOf(28, 32, 29, 30, 33, 31)
        assertEquals(listOf("numbers", ",", "nextKeyboard", "space", ".", "return"),
            order.map { KeyboardLayout.rows(KeyboardPage.LETTERS).flatten()[it].id })
        // Narrow phone, phone, landscape, tablet.
        for ((w, h) in listOf(320f to 190f, 390f to 286f, 844f to 130f, 1024f to 300f)) {
            val column = 362.7f * (w / 390) / 9.88f
            for ((side, columns) in listOf(true to listOf(1.4f, 1f, 1f, 3.9f, 1f, 1.7f), false to listOf(1.4f, 1f, 0f, 4.9f, 1f, 1.7f))) {
                val bed = SelectricLayout.Keybed(LayoutSize(w, h), side)
                val faces = order.map { bed.keys[it] }.filter { !it.isEmpty }
                assertEquals(columns.filter { it > 0 }.map { (it - 0.12f) * column }.size, faces.size)
                columns.filter { it > 0 }.zip(faces).forEach { (c, f) -> assertEquals((c - 0.12f) * column, f.width, 0.001f) }
                faces.zipWithNext().forEach { (a, b) -> assertEquals(0.12f * column, b.minX - a.maxX, 0.001f) }
                assertTrue(faces.all { it.width >= bed.keys[0].width - 0.001f })
                assertEquals(bed.keys[30], faces.maxBy { it.width })
            }
        }
    }

    @Test
    fun compactLandscapeGivesKeysTheHeightAndTabletsKeepTheirGeometry() {
        for ((w, h, safe) in listOf(
            Triple(844f, 190f, 12f), Triple(932f, 204f, 21f), Triple(667f, 175f, 0f), Triple(568f, 160f, 0f),
            Triple(768f, 340f, 20f), Triple(1024f, 360f, 20f), Triple(1366f, 394f, 20f), Triple(820f, 360f, 20f)
        )) {
            val size = SelectricLayout(LayoutSize(w, h), safe).bed.size
            val sy = size.height / 286
            for (side in listOf(true, false)) {
                val bed = SelectricLayout.Keybed.forDisplay(size, side)
                if (h <= 204f) {
                    assertTrue(bed.usesVerticalBands)
                    assertNull(bed.nameplate)
                    assertTrue(bed.keys[0].height > 43.9f * sy)
                    assertTrue(bed.bay.maxY < bed.keys[0].minY)
                    assertTrue(bed.keys[31].maxY <= size.height)
                    continue
                }
                assertFalse(bed.usesVerticalBands)
                assertEquals(11 * w / 390, bed.bay.minX, 0.0001f)
                assertEquals(368 * w / 390, bed.bay.width, 0.0001f)
                assertEquals(56 * sy, bed.bay.height, 0.0001f)
                for (r in 0 until 4) {
                    assertEquals(52.5f * sy, bed.rows[r].height, 0.0001f)
                    for (slot in bed.slotRanges[r]) {
                        if (bed.keys[slot].isEmpty) continue
                        assertEquals((71 + r * 52.5f) * sy, bed.keys[slot].minY, 0.0001f)
                        assertEquals(43.5f * sy, bed.keys[slot].height, 0.0001f)
                    }
                }
            }
        }
    }

    @Test
    fun bottomRowReturnNarrowerSpaceWiderAndSlotsKept() {
        for (size in listOf(LayoutSize(390f, 286f), LayoutSize(320f, 208f), LayoutSize(844f, 171f))) {
            val column = 362.7f * (size.width / 390) / 9.88f
            val gap = column * 0.12f
            val regular = SelectricLayout.Keybed(size)
            val hidden = SelectricLayout.Keybed(size, showsSideKey = false)
            assertEquals(1.4f * column - gap, regular.keys[28].width, 0.001f)
            assertEquals(1.0f * column - gap, regular.keys[32].width, 0.001f)
            assertEquals(1.0f * column - gap, regular.keys[29].width, 0.001f)
            assertEquals(3.9f * column - gap, regular.keys[30].width, 0.001f)
            assertEquals(1.7f * column - gap, regular.keys[31].width, 0.001f)
            assertTrue(hidden.keys[29].isEmpty)
            assertEquals(1.0f * column - gap, hidden.keys[32].width, 0.001f)
            assertEquals(regular.keys[32].minX, hidden.keys[32].minX, 0.001f)
            assertEquals(regular.keys[30].maxX, hidden.keys[30].maxX, 0.001f)
            assertEquals(1.7f * column - gap, hidden.keys[31].width, 0.001f)
            for (slot in 28..33) {
                assertEquals(slot, regular.hit(LayoutPoint(regular.keys[slot].midX, regular.keys[slot].midY)))
            }
        }
    }

    @Test
    fun edgeBandsAndHoldTolerance() {
        for (size in listOf(LayoutSize(390f, 286f), LayoutSize(320f, 225f), LayoutSize(844f, 171f))) {
            val bed = SelectricLayout.Keybed(size)
            val key = bed.keys[3]
            assertEquals(3, bed.hit(LayoutPoint(key.midX, bed.bay.maxY + 1)))
            assertNull(bed.hit(LayoutPoint(key.midX, bed.bay.maxY - 1)))
            val bottomKey = bed.keys[30]
            assertEquals(30, bed.hit(LayoutPoint(bottomKey.midX, size.height - 0.5f)))

            val next = bed.keys[4]
            val midX = (key.maxX + next.minX) / 2
            assertTrue(bed.holds(3, LayoutPoint(midX + 7, key.midY)))
            assertFalse(bed.holds(3, LayoutPoint(midX + 9, key.midY)))
            assertEquals(4, bed.hit(LayoutPoint(midX + 9, key.midY)))

            val row1Key = bed.keys[12]
            val boundaryY = (bed.keys[3].maxY + bed.keys[12].minY) / 2
            assertTrue(bed.holds(3, LayoutPoint(key.midX, boundaryY + 7)))
            assertFalse(bed.holds(3, LayoutPoint(key.midX, boundaryY + 9)))
            assertTrue(bed.hit(LayoutPoint(key.midX, boundaryY + 9)) in 10 until 19)
            assertTrue(bed.holds(12, LayoutPoint(row1Key.midX, bed.rows[1].minY - 7)))
            assertFalse(bed.holds(12, LayoutPoint(row1Key.midX, bed.rows[1].minY - 9)))

            assertTrue(bed.holds(3, LayoutPoint(key.midX, bed.bay.maxY - 7)))
            assertFalse(bed.holds(3, LayoutPoint(key.midX, bed.bay.maxY - 9)))
            assertTrue(bed.holds(30, LayoutPoint(bottomKey.midX, size.height + 7)))
            assertFalse(bed.holds(30, LayoutPoint(bottomKey.midX, size.height + 9)))
        }
        val noSide = SelectricLayout.Keybed(LayoutSize(390f, 286f), showsSideKey = false)
        assertFalse(noSide.holds(29, LayoutPoint(noSide.keys[29].midX, 30f)))
    }

    @Test
    fun globeSocketAndSideKeys() {
        assertEquals(SelectricSideKey.LANGUAGE, SelectricSideKey(showsGlobe = true, showsLanguageKey = true))
        assertEquals(SelectricSideKey.GLOBE, SelectricSideKey(showsGlobe = true, showsLanguageKey = false))
        assertEquals(SelectricSideKey.LANGUAGE, SelectricSideKey(showsGlobe = false, showsLanguageKey = true))
        assertEquals(SelectricSideKey.HIDDEN, SelectricSideKey(showsGlobe = false, showsLanguageKey = false))
        val globe = SelectricLayout.Keybed.globe
        val space = SelectricLayout.Keybed.space
        for (size in listOf(LayoutSize(390f, 286f), LayoutSize(320f, 225f), LayoutSize(844f, 171f), LayoutSize(1024f, 340f))) {
            val regular = SelectricLayout.Keybed(size)
            val wide = SelectricLayout.Keybed(size, showsSideKey = false)
            assertTrue(wide.keys[globe].isEmpty)
            assertEquals(regular.keys[SelectricLayout.Keybed.comma].minX, wide.keys[SelectricLayout.Keybed.comma].minX, 0.001f)
            assertEquals(regular.keys[space].maxX, wide.keys[space].maxX, 0.001f)
            val bar = wide.keys[space]
            assertEquals(globe, regular.hit(LayoutPoint(regular.keys[globe].midX, bar.midY)))
            var x = bar.minX
            while (x < bar.maxX) {
                assertEquals(space, wide.hit(LayoutPoint(x, bar.midY)))
                x += 1
            }
        }
    }

    @Test
    fun charactersAndInk() {
        for (wheel in TypeWheel.entries) {
            assertEquals(3, wheel.bands.size)
            assertTrue(wheel.bands.all { it.size == 14 })
            val home = SelectricCharacterMap(wheel.home, wheel)!!
            assertEquals(wheel.home, home.glyph)
        }
        assertEquals(6, SelectricCharacterMap("t", TypeWheel.LOWERCASE)!!.slot)
        assertEquals(6, SelectricCharacterMap("T", TypeWheel.LETTERS)!!.slot)
        assertNull(SelectricCharacterMap("t", TypeWheel.LETTERS))
        assertEquals(",", SelectricCharacterMap("，", TypeWheel.LOWERCASE)!!.glyph)
        assertEquals(".", SelectricCharacterMap("…", TypeWheel.LOWERCASE)!!.glyph)
        assertEquals("<", SelectricCharacterMap("《", TypeWheel.SYMBOLS)!!.glyph)

        val ink = SelectricInk()
        assertNull(ink.cell(TypeWheel.LOWERCASE))
        ink.select("t", TypeWheel.LOWERCASE)
        assertEquals("t", ink.cell(TypeWheel.LOWERCASE)?.glyph)
        assertNull(ink.select("space", TypeWheel.LOWERCASE))
        assertEquals("A", ink.select("a", TypeWheel.LETTERS)?.glyph)
        assertNull(ink.restore("word A", TypeWheel.LOWERCASE))
        assertEquals("a", ink.restore("word a", TypeWheel.LOWERCASE)?.glyph)
        assertNull(ink.cell(TypeWheel.LETTERS))
        assertEquals("5", ink.restore("T5", TypeWheel.NUMBERS)?.glyph)
    }
}

class PinyinEngineTest {
    private val rime = FakeRime()
    private val engine = PinyinEngine(rime)
    private fun type(text: String) = text.forEach { assertTrue(engine.type(it)) }

    // Conversion quality needs real librime (PinyinEngineTests.swift); these cover our own logic.
    @Test
    fun selectionDeletionAndUnconvertibleInput() {
        type("nihao")
        assertNull(engine.select(1))
        assertTrue(engine.state.preedit.startsWith("你"))
        assertEquals("你好", engine.select(0))
        assertEquals(PinyinEngine.State(), engine.state)
        type("ni")
        engine.deleteBackward()
        assertEquals("n", engine.rawInput)
        engine.deleteBackward()
        assertFalse(engine.isComposing)
        type("vvv")
        assertEquals("vvv", engine.commitFirst())
        assertFalse(engine.isComposing)
    }

    @Test
    fun loadsFurtherCandidatesToTheEnd() {
        type("yi")
        assertEquals(50, engine.state.candidates.size)
        assertTrue(engine.state.hasMore)
        engine.loadMore()
        engine.loadMore()
        assertEquals(120, engine.state.candidates.size)
        assertFalse(engine.state.hasMore)
        assertEquals("一119", engine.select(119))
        type("ni")
        assertFalse(engine.state.hasMore)
    }

    @Test
    fun configurationNamesTheSchemaAndTheFieldWins() {
        type("ni")
        engine.configure(learns = true, fuzzy = emptySet())
        assertEquals("ni", engine.rawInput)
        engine.configure(learns = true, fuzzy = setOf(FuzzyPinyin.NL, FuzzyPinyin.ZCS))
        assertEquals("clothtype_pinyin_zl", rime.schema)
        assertFalse(engine.isComposing)
        engine.fieldAllowsLearning = false
        engine.configure(learns = true, fuzzy = FuzzyPinyin.entries.toSet())
        assertEquals("clothtype_pinyin_znlfr_private", rime.schema)
        assertFalse(engine.learns)
        engine.fieldAllowsLearning = true
        assertEquals("clothtype_pinyin_znlfr", rime.schema)
        engine.configure(learns = false, fuzzy = emptySet())
        engine.fieldAllowsLearning = true
        assertEquals("clothtype_pinyin_private", rime.schema)
    }

    @Test
    fun fuzzyDefaultExcludesFhAndRlAndKeepsFixedOrder() {
        assertEquals(
            setOf(FuzzyPinyin.ZCS, FuzzyPinyin.NASAL, FuzzyPinyin.NL),
            FuzzyPinyin.DEFAULT,
        )
        assertFalse(FuzzyPinyin.FH in FuzzyPinyin.DEFAULT)
        assertFalse(FuzzyPinyin.RL in FuzzyPinyin.DEFAULT)
        assertEquals("znlfr", FuzzyPinyin.letters(FuzzyPinyin.entries.toSet()))
        assertEquals(
            setOf(FuzzyPinyin.ZCS, FuzzyPinyin.NASAL, FuzzyPinyin.NL, FuzzyPinyin.FH, FuzzyPinyin.RL),
            FuzzyPinyin.parse("rfnlz"),
        )
    }

    @Test
    fun shuangpinAndNineKeySchemaRoutingAndPrivateFallback() {
        val allFuzzy = FuzzyPinyin.entries.toSet()
        for (scheme in listOf(PinyinScheme.XIAOHE, PinyinScheme.ZRM, PinyinScheme.MS, PinyinScheme.SOGOU)) {
            engine.configure(learns = true, fuzzy = allFuzzy, scheme = scheme)
            assertEquals("clothtype_sp_${scheme.rawValue}_znlfr", rime.schema)

            engine.configure(learns = true, fuzzy = emptySet(), scheme = scheme)
            assertEquals("clothtype_sp_${scheme.rawValue}", rime.schema)

            // Password / no-learning fields win over user preference for Shuangpin too.
            engine.fieldAllowsLearning = false
            assertEquals("clothtype_sp_${scheme.rawValue}_private", rime.schema)
            engine.fieldAllowsLearning = true
            assertEquals("clothtype_sp_${scheme.rawValue}", rime.schema)
        }

        // Nine-key always uses clothtype_t9 regardless of Shuangpin scheme.
        engine.configure(learns = true, fuzzy = setOf(FuzzyPinyin.FH, FuzzyPinyin.RL), nineKey = true, scheme = PinyinScheme.XIAOHE)
        assertEquals("clothtype_t9_fr", rime.schema)
        engine.configure(learns = false, fuzzy = allFuzzy, nineKey = true, scheme = PinyinScheme.SOGOU)
        assertEquals("clothtype_t9_znlfr_private", rime.schema)

        // Fallback chain never switches to a non-_private schema when learns = false.
        rime.missing += "clothtype_sp_xiaohe_f_private"
        rime.missing += "clothtype_sp_xiaohe_private"
        rime.schemaHistory.clear()
        engine.configure(learns = false, fuzzy = setOf(FuzzyPinyin.FH), nineKey = false, scheme = PinyinScheme.XIAOHE)
        assertEquals(
            listOf("clothtype_sp_xiaohe_f_private", "clothtype_sp_xiaohe_private", "clothtype_pinyin_private"),
            rime.schemaHistory,
        )
        assertEquals("clothtype_pinyin_private", rime.schema)
    }

    @Test
    fun runtimeOptionsApplyAfterSchemaSelectAndDoNotSwitchSchemaAlone() {
        engine.configure(learns = true, fuzzy = emptySet(), scheme = PinyinScheme.XIAOHE, emoji = false)
        assertEquals("clothtype_sp_xiaohe", rime.schema)
        assertEquals(false, rime.options["emoji"])

        rime.schemaHistory.clear()
        rime.optionHistory.clear()
        type("ni")
        engine.configure(learns = true, fuzzy = emptySet(), scheme = PinyinScheme.XIAOHE, emoji = true)
        // Toggling options alone must NOT re-select schema or drop composition.
        assertEquals(emptyList<String>(), rime.schemaHistory)
        assertEquals("ni", engine.rawInput)
        assertEquals(listOf("emoji" to true), rime.optionHistory)

        // Switching schema re-applies current options automatically.
        rime.optionHistory.clear()
        engine.configure(learns = true, fuzzy = emptySet(), scheme = PinyinScheme.ZRM, emoji = true)
        assertEquals("clothtype_sp_zrm", rime.schema)
        assertEquals(listOf("emoji" to true), rime.optionHistory)
    }

    @Test
    fun shuangpinSkipsFullPinyinNeighborCorrectionsAndPreservesEnglishMixOrder() {
        engine.configure(learns = true, fuzzy = emptySet(), scheme = PinyinScheme.XIAOHE)
        type("nihap")
        assertNull(engine.corrections(listOf(null, null, null, null, 'o')))

        // Full pinyin behavior unchanged: non-pinyin 2-letter word ("to") stays at index 1.
        val offers = EnglishMix.Offers(equal = "to")
        val fullMix = EnglishMix.merge("to", listOf("一", "二", "三"), offers, shuangpin = false)
        assertEquals(listOf("一", "to", "二", "三"), fullMix.map { it.word })

        // Shuangpin mode: ≤3-letter input does not steal position 0 or 1.
        val spMix = EnglishMix.merge("to", listOf("一", "二", "三"), offers, shuangpin = true)
        assertEquals(listOf("一", "二", "to", "三"), spMix.map { it.word })
        val spThree = EnglishMix.merge("the", listOf("他", "她", "它"), EnglishMix.Offers(equal = "the"), shuangpin = true)
        assertEquals(listOf("他", "她", "the", "它"), spThree.map { it.word })
    }

    @Test
    fun aMissingVariantFallsBackWithoutTurningLearningOn() {
        rime.missing += "clothtype_pinyin_z_private"
        engine.configure(learns = false, fuzzy = setOf(FuzzyPinyin.ZCS))
        assertEquals("clothtype_pinyin_private", rime.schema)
    }

    @Test
    fun clearingKeepsTheConfiguration() {
        engine.configure(learns = false, fuzzy = setOf(FuzzyPinyin.NASAL))
        type("ni")
        assertTrue(engine.clearLearnedWords())
        assertEquals(1, rime.deletions)
        assertEquals("clothtype_pinyin_n_private", rime.schema)
        assertEquals(PinyinEngine.State(), engine.state)
    }
}

class GraphemeTest {
    @Test
    fun countsLikeSwiftCharacters() {
        assertEquals(3, "a👨‍👩‍👧e\u0301".graphemeCount())
        assertEquals("a", "ae\u0301".dropLastGraphemes(1))
        assertEquals("\r\n", "a\r\n".lastGrapheme())
    }
}
