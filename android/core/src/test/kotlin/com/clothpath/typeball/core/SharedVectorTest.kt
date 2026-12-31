package com.clothpath.typeball.core

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.fail
import org.junit.Test

/** The vectors iOS/Tests/SharedVectorTests.swift generates from the Swift code. */
class SharedVectorTest {
    private val tolerance = 0.001

    private fun load(name: String) = JSONObject(repo.resolve("testdata/$name.json").readText())

    private fun JSONArray.values(): List<Any> = List(length()) { get(it) }
    private fun JSONArray.objects() = List(length()) { getJSONObject(it) }
    private fun JSONArray.arrays() = List(length()) { getJSONArray(it) }
    private fun JSONObject.cases(key: String) = getJSONArray(key).objects()

    /** [actual] is built from Kotlin maps and lists; numbers within [tolerance] are equal. */
    private fun same(expected: Any, actual: Any?, path: String) {
        when {
            expected == JSONObject.NULL -> assertEquals(path, null, actual)
            expected is JSONObject -> {
                val map = actual as? Map<*, *> ?: return fail("$path: $expected ≠ $actual")
                assertEquals(path, expected.keySet(), map.keys)
                for (key in expected.keySet()) same(expected.get(key), map[key], "$path.$key")
            }
            expected is JSONArray -> {
                val list = actual as? List<*> ?: return fail("$path: $expected ≠ $actual")
                assertEquals("$path: length of $list", expected.length(), list.size)
                list.forEachIndexed { i, item -> same(expected.get(i), item, "$path[$i]") }
            }
            expected is Number && actual is Number ->
                assertEquals(path, expected.toDouble(), actual.toDouble(), tolerance)
            else -> assertEquals(path, expected, actual)
        }
    }

    private fun rect(r: LayoutRect) = listOf(r.minX, r.minY, r.width, r.height)

    @Test
    fun nextWordRules() {
        val json = load("next-words")
        fun strings(a: org.json.JSONArray) = List(a.length()) { a.getString(it) }
        json.getJSONArray("contexts").arrays().forEach {
            assertEquals("$it", strings(it.getJSONArray(1)), NextWords.contexts(it.getString(0)))
        }
        json.getJSONArray("split").arrays().forEach {
            assertEquals("$it", strings(it.getJSONArray(1)), NextWords.split(it.getString(0)))
        }
    }

    @Test
    fun digitPunctuation() {
        load("punctuation").getJSONArray("cases").arrays().forEach {
            val mark = it.getString(0)
            val before = string(it, 1)
            assertEquals("$it", it.getString(2), ChinesePunctuation.convert(mark, before))
            assertEquals("$it", it.getBoolean(3), ChinesePunctuation.isRevisable(mark, before ?: ""))
        }
    }

    @Test
    fun gestures() {
        val json = load("gestures")
        fun pairs(key: String) = json.getJSONArray(key).let { arr ->
            (0 until arr.length()).map { arr.getJSONArray(it).let { pair -> pair.getString(0) to pair.getString(1) } }.toMap()
        }
        assertEquals(pairs("holdSymbols"), KeyboardLayout.holdSymbols(InputLanguage.ENGLISH))
        assertEquals(pairs("holdSymbolsChinese"), KeyboardLayout.holdSymbols(InputLanguage.CHINESE))
        val slides = json.getJSONArray("slideCounts")
        for (i in 0 until slides.length()) {
            val pair = slides.getJSONArray(i)
            assertEquals("$pair", pair.getInt(1), deleteSlideWords(pair.getDouble(0).toFloat()))
        }
        // One word of the ⌫ slide is one step of the held ⌫ after a second (R10, R29.3).
        val words = json.getJSONArray("wordSteps")
        for (i in 0 until words.length()) {
            val case = words.getJSONArray(i)
            val context = case.getString(0)
            val expected = case.getJSONArray(1).let { list -> (0 until list.length()).map { list.getInt(it) } }
            val session = TypingSession(TypingSession.Host.KEYBOARD_EXTENSION, FakeSettings(), FakeSounds(), FakeScheduler())
            val container = FakeContainer()
            val proxy = FakeProxy(context)
            session.attach(container, proxy)
            var taken = 0
            val steps = ArrayList<Int>()
            for (count in 1..expected.size + 1) {
                container.keyboardView.onDeleteSlide!!(count)
                val length = container.selection.orEmpty().graphemeCount()
                if (length > taken) steps.add(length - taken)
                taken = length
            }
            assertEquals("$case", expected, steps)
        }
    }

    @Test
    fun layout() {
        val json = load("layout")
        json.cases("rows").forEach { case ->
            val page = page(case.getString("page"))
            val language = InputLanguage(case.getString("language")) ?: error("Unknown language ${case["language"]}")
            val shift = shift(case.getString("shift"))
            val composing = case.getBoolean("composing")
            val rows = KeyboardLayout.rows(page, shift, language, composing)
            same(case.get("rows"), rows.map { row -> row.map { listOf(it.id, it.label) } },
                "rows ${case["page"]} $language $shift $composing")
        }
        json.cases("layouts").forEachIndexed { i, case ->
            val width = case.getFloat("width")
            val height = case.getFloat("height")
            val layout = SelectricLayout(LayoutSize(width, height), case.getFloat("clearance"))
            same(case.get("casting"), rect(layout.casting), "layout $i casting")
            same(case.get("bar"), rect(layout.bar), "layout $i bar")
            same(case.get("bed"), rect(layout.bed), "layout $i bed")
            same(case.get("phoneHeight"), SelectricLayout.phoneHeight(width, height * 2.5f), "layout $i phoneHeight")
        }
        json.cases("keybeds").forEachIndexed { i, case ->
            val secondRowTen = case.getBoolean("secondRowTen")
            val bed = SelectricLayout.Keybed(
                LayoutSize(case.getFloat("width"), case.getFloat("height")), case.getBoolean("showsSideKey"), secondRowTen,
            )
            same(case.get("bay"), rect(bed.bay), "keybed $i bay")
            same(case.get("keys"), bed.keys.map(::rect), "keybed $i keys")
            same(case.get("rows"), bed.rows.map(::rect), "keybed $i rows")
            same(case.get("elementFrame"), rect(bed.elementFrame), "keybed $i element")
            // The shared data comes from iOS, whose travel still ends elsewhere, so only the middle is
            // compared. Restore them all once iOS has R48 and testdata/layout.json is regenerated.
            case.getJSONArray("carriage").arrays().filter { it.getDouble(0) == 0.5 }.forEach {
                same(it.get(1), rect(bed.carriage(it.getFloat(0))), "keybed $i carriage ${it[0]}")
            }
            case.getJSONArray("hits").arrays().forEach {
                val expected = it.getInt(2)
                assertEquals("keybed $i hit $it", expected, bed.hit(LayoutPoint(it.getFloat(0), it.getFloat(1))) ?: -1)
            }
        }
    }

    @Test
    fun keyPreview() {
        val frames = load("key-preview").cases("frames")
        assertEquals(true, frames.isNotEmpty())
        frames.forEachIndexed { i, case ->
            val k = case.getJSONArray("key")
            val key = LayoutRect(k.getDouble(0).toFloat(), k.getDouble(1).toFloat(), k.getDouble(2).toFloat(), k.getDouble(3).toFloat())
            val pane = case.optJSONArray("pane")?.let {
                LayoutRect(it.getDouble(0).toFloat(), it.getDouble(1).toFloat(), it.getDouble(2).toFloat(), it.getDouble(3).toFloat())
            }
            val frame = SelectricLayout.keyPreviewFrame(key, case.getFloat("containerWidth"), case.getFloat("barBottom"), pane)
            same(case.get("frame"), rect(frame), "key preview $i")
        }
    }

    private fun page(name: String) = KeyboardPage.valueOf(name.uppercase())

    private fun shift(name: String): ShiftState = when (name) {
        "off" -> ShiftState.OFF
        "oneShot" -> ShiftState.ONE_SHOT
        "locked" -> ShiftState.LOCKED
        else -> throw IllegalArgumentException("Unknown shift $name")
    }

    private fun cell(cell: SelectricCharacterMap?) = cell?.let {
        mapOf("row" to it.row, "column" to it.column, "glyph" to it.glyph, "slot" to it.slot, "yaw" to it.yaw, "tilt" to it.tilt)
    }

    private fun wheel(name: String) = TypeWheel.entries.single { it.rawValue == name }

    @Test
    fun selectric() {
        val json = load("selectric")
        json.cases("wheels").forEach { entry ->
            val w = wheel(entry.getString("wheel"))
            same(entry.getJSONArray("bands"), w.bands, "bands $w")
            assertEquals(entry.getString("home"), w.home)
        }
        for (case in json.cases("cells")) {
            val w = wheel(case.getString("wheel"))
            val key = case.getString("key")
            same(case.get("cell"), cell(SelectricCharacterMap(key, w)), "cell $key $w")
        }
        val ink = SelectricInk()
        json.cases("ink").forEachIndexed { i, step ->
            val w = wheel(step.getString("wheel"))
            val text = if (step.isNull("text")) null else step.getString("text")
            val result = when (step.getString("op")) {
                "select" -> ink.select(text!!, w)
                "restore" -> ink.restore(text, w)
                else -> ink.cell(w)
            }
            same(step.get("cell"), cell(result), "ink $i")
        }
        json.cases("motion").forEach {
            val t = it.getDouble("t")
            val e = it.getDouble("elapsed")
            same(
                it,
                mapOf(
                    "t" to t, "elapsed" to e, "ease" to SelectricMotion.ease(t), "release" to SelectricMotion.release(t),
                    "carriage" to SelectricMotion.carriage(t), "turn" to SelectricMotion.turn(t),
                    "ribbon" to SelectricMotion.ribbon(e), "ink" to SelectricMotion.ink(e),
                    "strike" to SelectricMotion.strike(e),
                ),
                "motion $t",
            )
        }
        json.getJSONArray("cues").arrays().forEachIndexed { i, timeline ->
            val cues = SelectricStrikeCues()
            timeline.arrays().forEach {
                same(it.get(1), cues.advance(it.getDouble(0))?.name?.lowercase(), "cues $i at ${it[0]}")
            }
        }
        json.getJSONArray("rotations").arrays().forEach {
            same(it.get(2), SelectricSound.rotation(it.getFloat(0), it.getFloat(1))?.name?.lowercase(), "rotation $it")
        }
        same(json.get("sounds"), SelectricSound.entries.map { listOf(it.name.lowercase(), it.sample, it.gain) }, "sounds")
        json.cases("turnDuration").forEachIndexed { i, case ->
            val angle = case.getDouble("angle")
            same(case, mapOf("angle" to angle, "duration" to SelectricMotion.turnDuration(angle)), "turnDuration $i")
        }
        json.cases("carriedTurn").forEachIndexed { i, case ->
            val u = case.getDouble("u")
            val delta = case.getDouble("delta")
            val carry = case.getDouble("carry")
            same(
                case,
                mapOf(
                    "u" to u, "delta" to delta, "carry" to carry,
                    "value" to SelectricMotion.carriedTurn(0.0, delta, carry, u),
                    "slope" to SelectricMotion.carriedTurnRate(0.0, delta, carry, u),
                ),
                "carriedTurn $i",
            )
        }
        json.cases("exchange").forEachIndexed { i, case ->
            val u = case.getDouble("u")
            same(case, mapOf("u" to u, "e" to SelectricMotion.exchange(u)), "exchange $i")
        }
    }

    private fun items(items: List<CandidateItem>) = items.map { listOf(it.word, it.deleteCount, it.insertText) }

    private fun nearby(json: JSONObject) = json.keySet().associate { it.toInt() to json.getString(it) }

    @Test
    fun candidateCommit() {
        val json = load("candidate-commit")
        val cases = json.getJSONArray("cases")
        for (i in 0 until cases.length()) {
            val c = cases.getJSONObject(i)
            val expected = c.getJSONObject("expected")
            val expectedTexts = expected.getJSONArray("texts").let { arr ->
                List(arr.length()) { arr.getString(it) }
            }
            val actual = runCommitScenario(c)
            assertEquals(c.getString("name"), expectedTexts, actual["texts"])
            assertEquals(c.getString("name"), expected.getInt("inserts"), actual["inserts"])
            assertEquals(c.getString("name"), expected.getInt("deletes"), actual["deletes"])
        }
    }

    @Test
    fun candidates() {
        val json = load("candidates")
        val engine = CandidateEngine(englishStore)
        same(json.get("vocabularyCount"), listOf(engine.vocabularyCount), "vocabularyCount")
        json.cases("model").forEach {
            val context = it.getString("context")
            same(it.get("currentWord"), CandidateEngine.currentWord(context), "currentWord '$context'")
            same(it.get("items"), items(engine.candidates(context, nearby(it.getJSONObject("nearby")))), "'$context'")
        }
        val list = json.cases("wordList")[0]
        val next = list.getJSONObject("nextWords")
        val small = CandidateEngine(
            list.getJSONArray("words").values().map { it as String },
            next.keySet().associateWith { key -> next.getJSONArray(key).values().map { it as String } },
        )
        json.cases("fallback").forEach {
            val context = it.getString("context")
            same(it.get("items"), items(small.candidates(context, nearby(it.getJSONObject("nearby")))), "fallback '$context'")
        }
    }

    private val mixedEngine by lazy {
        CandidateEngine(englishStore, mixed = resources.resolve("mixed-words.txt").readText())
    }

    @Test
    fun correction() {
        val json = load("correction")
        val limits = json.cases("limits")[0]
        assertEquals(limits.getDouble("minScore"), CandidateEngine.CORRECTION_MIN_SCORE, 0.0)
        assertEquals(limits.getDouble("margin"), CandidateEngine.CORRECTION_MARGIN, 0.0)
        json.cases("cases").forEach {
            fun text(key: String) = if (it.isNull(key)) null else it.getString(key)
            val found = mixedEngine.correction(text("before"), text("after"), nearby(it.getJSONObject("nearby")))
            assertEquals("word $it", text("word"), found?.word)
            assertEquals("replaces $it", it.getInt("replaces"), found?.deleteCount ?: 0)
        }
    }

    @Test
    fun englishMix() {
        val json = load("english-mix")
        assertEquals(json.getJSONArray("syllables").values(), EnglishMix.syllables.sorted())
        assertEquals(json.getJSONArray("minLogFrequency").getDouble(0), EnglishMix.MIN_LOG_FREQUENCY, 0.0)
        json.getJSONArray("offers").arrays().forEach {
            val letters = it.getString(0)
            val found = mixedEngine.englishOffers(letters)
            assertEquals("full $letters", it.getBoolean(1), EnglishMix.isFullPinyin(letters))
            assertEquals("equal $letters", string(it, 2), found.equal)
            assertEquals("completion $letters", string(it, 3), found.completion)
        }
        json.getJSONArray("merge").arrays().forEach {
            val letters = it.getString(0)
            val chinese = it.getJSONArray(1).values().map { word -> word as String }
            val merged = EnglishMix.merge(letters, chinese, mixedEngine.englishOffers(letters))
            val expected = it.getJSONArray(2).arrays().map { entry ->
                entry.getString(0) to if (entry.isNull(1)) null else entry.getInt(1)
            }
            assertEquals("merge $it", expected, merged.map { entry -> entry.word to entry.index })
        }
    }

    private fun string(array: JSONArray, index: Int) = if (array.isNull(index)) null else array.getString(index)

    private fun keyboardType(name: String) =
        KeyboardType.entries.single { it.name.replace("_", "").equals(name, ignoreCase = true) }

    @Test
    fun rules() {
        val json = load("rules")
        json.getJSONArray("autoCapitalize").arrays().forEach { case ->
            val type = AutocapitalizationType.entries.single {
                it.name.replace("_", "").equals(case.getString(1), ignoreCase = true)
            }
            assertEquals("autocap $case", case.getBoolean(2), AutoCapitalize.shouldCapitalize(string(case, 0), type))
        }
        json.getJSONArray("punctuation").arrays().forEach {
            assertEquals("punctuation $it", it.getString(2), ChinesePunctuation.convert(it.getString(0), string(it, 1)))
        }
        json.cases("shortcuts").forEach { case ->
            val type = keyboardType(case.getString("type"))
            assertEquals(case.getString("type"), case.getBoolean("prefersNumbers"), type.prefersNumbers)
            val rule = SpaceShortcut()
            case.getJSONArray("presses").arrays().forEach {
                assertEquals("$case", it.getBoolean(2), rule.shouldInsertPeriod(it.getString(0), it.getDouble(1), type))
            }
        }
        json.getJSONArray("sharedPrefix").arrays().forEach {
            val item = CandidateItem(it.getString(0), it.getInt(1), it.getString(2))
            assertEquals("$it", it.getInt(4), item.sharedPrefixLength(it.getString(3)))
        }
        json.getJSONArray("engine").arrays().forEachIndexed { i, sequence ->
            val engine = KeyboardInputEngine()
            sequence.objects().forEachIndexed { step, case ->
                val key = case.getString("key")
                val time = case.getDouble("time")
                val event = when (key) {
                    "shiftHold" -> InputEvent(shiftChanged = engine.holdShift(true))
                    "shiftRelease" -> InputEvent(shiftChanged = engine.holdShift(false))
                    "shiftSlide" -> InputEvent(shiftChanged = engine.holdShift(false, slidToLetter = true))
                    else -> if (key.startsWith("auto:") || key.startsWith("noauto:")) {
                        val wanted = key.startsWith("auto:")
                        InputEvent(shiftChanged = engine.setAutoCapitalize(wanted, key.substringAfter(':')))
                    } else {
                        engine.handleKey(key, time)
                    }
                }
                val shift = engine.shift.name.split("_").joinToString("") { part ->
                    part.lowercase().replaceFirstChar { it.uppercase() }
                }.replaceFirstChar { it.lowercase() }
                same(
                    case,
                    mapOf(
                        "key" to key, "time" to time,
                        "insertedText" to event.insertedText, "deleteCount" to event.deleteCount,
                        "pageChanged" to event.pageChanged, "shiftChanged" to event.shiftChanged,
                        "openSettings" to event.openSettings, "page" to engine.page.name.lowercase(), "shift" to shift,
                    ),
                    "sequence $i step $step",
                )
            }
        }
    }
}
