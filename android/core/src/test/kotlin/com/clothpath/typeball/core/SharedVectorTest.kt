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
    fun layout() {
        val json = load("layout")
        json.cases("rows").forEach { case ->
            val rows = KeyboardLayout.rows(page(case.getString("page")), case.getBoolean("shiftLocked"))
            same(case.get("rows"), rows.map { row -> row.map { listOf(it.id, it.label) } }, "rows ${case["page"]}")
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
            val bed = SelectricLayout.Keybed(
                LayoutSize(case.getFloat("width"), case.getFloat("height")), case.getBoolean("showsSideKey"),
            )
            same(case.get("bay"), rect(bed.bay), "keybed $i bay")
            same(case.get("keys"), bed.keys.map(::rect), "keybed $i keys")
            same(case.get("rows"), bed.rows.map(::rect), "keybed $i rows")
            same(case.get("elementFrame"), rect(bed.elementFrame), "keybed $i element")
            case.getJSONArray("carriage").arrays().forEach {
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
            val frame = SelectricLayout.keyPreviewFrame(key, case.getFloat("containerWidth"), case.getFloat("barBottom"))
            same(case.get("frame"), rect(frame), "key preview $i")
        }
    }

    private fun page(name: String) = KeyboardPage.valueOf(name.uppercase())

    private fun cell(cell: SelectricCharacterMap?) = cell?.let {
        mapOf("row" to it.row, "column" to it.column, "glyph" to it.glyph, "slot" to it.slot, "yaw" to it.yaw, "tilt" to it.tilt)
    }

    @Test
    fun selectric() {
        val json = load("selectric")
        json.cases("pages").forEach {
            val page = page(it.getString("page"))
            same(it.get("rows"), SelectricCharacterMap.rows(page), "rows $page")
            same(it.get("wheelRows"), SelectricCharacterMap.wheelRows(page), "wheelRows $page")
            same(it.get("initialGlyph"), SelectricCharacterMap.initialGlyph(page), "initialGlyph $page")
        }
        json.cases("cells").forEach {
            val key = it.getString("key")
            same(it.get("cell"), cell(SelectricCharacterMap(key, page(it.getString("page")))), "cell $key ${it["page"]}")
        }
        val ink = SelectricInk()
        json.cases("ink").forEachIndexed { i, step ->
            val page = page(step.getString("page"))
            val text = if (step.isNull("text")) null else step.getString("text")
            val result = when (step.getString("op")) {
                "select" -> ink.select(text!!, page)
                "restore" -> ink.restore(text, page)
                else -> ink.cell(page)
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
    }

    private fun items(items: List<CandidateItem>) = items.map { listOf(it.word, it.deleteCount, it.insertText) }

    private fun nearby(json: JSONObject) = json.keySet().associate { it.toInt() to json.getString(it) }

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
