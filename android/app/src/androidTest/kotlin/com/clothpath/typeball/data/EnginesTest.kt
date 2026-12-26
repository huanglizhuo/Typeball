package com.clothpath.typeball.data

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.core.FuzzyPinyin
import com.clothpath.typeball.core.PinyinEngine
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class EnginesTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext

    private fun load() {
        val done = CountDownLatch(1)
        instrumentation.runOnMainSync { Engines.load(context) { done.countDown() } }
        assertTrue(done.await(60, TimeUnit.SECONDS))
    }

    @Test
    fun englishComesFromTheInstalledDatabase() {
        load()
        assertTrue(Engines.candidates!!.vocabularyCount > 1000)
        assertTrue(Engines.candidates!!.candidates("I am go").isNotEmpty())
    }

    /** Every file of the user dictionaries, wherever librime was initialised in this process. */
    private fun userData() = listOf(File(context.filesDir, "Rime"), File(context.cacheDir, "rime-test"))
        .flatMap { root -> root.walk().filter { it.isFile && it.parent!!.endsWith(".userdb") } }
        .associate { it.path to it.readBytes().contentHashCode() }

    private fun PinyinEngine.candidatesFor(pinyin: String): List<String> {
        reset()
        pinyin.forEach { type(it) }
        return state.candidates.also { reset() }
    }

    /** An unusual phrase: a rare candidate for each syllable, picked one after another. */
    private fun PinyinEngine.commitUnusual(pinyin: String): String {
        pinyin.forEach { type(it) }
        var text: String? = null
        while (text == null) {
            val single = state.candidates.indices.filter { state.candidates[it].length == 1 }
            text = select(single[minOf(6, single.size - 1)])
        }
        return text
    }

    @Test
    fun everyConfigurationLoadsAndAllCandidatesCanBeSelected() {
        load()
        instrumentation.runOnMainSync {
            val pinyin = Engines.pinyin!!
            val sets = FuzzyPinyin.entries.fold(listOf(emptySet<FuzzyPinyin>())) { sets, group ->
                sets + sets.map { it + group }
            }
            for (learns in listOf(true, false)) for (fuzzy in sets) {
                pinyin.configure(learns, fuzzy)
                assertEquals("你好", pinyin.candidatesFor("nihao").first())
                assertEquals(FuzzyPinyin.ZCS in fuzzy, pinyin.candidatesFor("cifan").first() == "吃饭")
                assertEquals(FuzzyPinyin.NASAL in fuzzy, pinyin.candidatesFor("fanbian").first() == "方便")
                assertEquals(FuzzyPinyin.NL in fuzzy, pinyin.candidatesFor("liunai").first() == "牛奶")
            }
            pinyin.configure(learns = false, fuzzy = emptySet())
            "yi".forEach { pinyin.type(it) }
            while (pinyin.state.hasMore) pinyin.loadMore()
            val all = pinyin.state.candidates
            assertTrue(all.size > 50)
            assertEquals(all.last(), pinyin.select(all.size - 1))
            pinyin.configure(learns = true, fuzzy = emptySet())
        }
    }

    private fun PinyinEngine.compose(pinyin: String) {
        reset()
        pinyin.forEach { type(it) }
    }

    private fun flagged(size: Int, at: Int, neighbor: Char) = List(size) { if (it == at) neighbor else null }

    @Test
    fun aCorrectionLeavesTheCompositionExactAndSelects() {
        load()
        instrumentation.runOnMainSync {
            val pinyin = Engines.pinyin!!
            for ((letters, at, neighbor) in listOf(Triple("nihso", 3, 'a'), Triple("zhobg", 3, 'n'), Triple("yiv", 2, 'n'))) {
                val neighbors = flagged(letters.length, at, neighbor)
                pinyin.compose(letters)
                val before = pinyin.state
                assertTrue(letters, before.hasMore)
                pinyin.loadMore()
                val more = pinyin.state
                pinyin.compose(letters)
                assertTrue(letters, pinyin.corrections(neighbors) != null)
                assertEquals(before, pinyin.state)
                assertEquals(letters, pinyin.rawInput)
                pinyin.loadMore()
                assertEquals(more, pinyin.state)
                assertTrue(letters, pinyin.corrections(neighbors) != null)
                assertEquals(more, pinyin.state)
                // librime's own list is back too: a late index still selects the same word.
                val last = more.candidates.lastIndex
                val word = more.candidates[last]
                assertEquals(word, pinyin.select(last) ?: pinyin.state.preedit.take(word.length))
            }
            pinyin.compose("nihso")
            val hello = pinyin.corrections(flagged(5, 3, 'a'))!!.items.first()
            assertEquals("你好", hello.word)
            assertEquals("你好", pinyin.select(hello))
            assertEquals(PinyinEngine.State(), pinyin.state)
            pinyin.compose("shj")
            assertEquals(null, pinyin.corrections(flagged(3, 2, 'i')))
        }
    }

    @Test
    fun aCorrectionIsLearnedOnlyWhenLearning() {
        load()
        instrumentation.runOnMainSync {
            val pinyin = Engines.pinyin!!
            for (learns in listOf(false, true)) {
                assertTrue(pinyin.clearLearnedWords())
                val original = pinyin.candidatesFor("jin").first()
                pinyin.configure(learns, emptySet())
                var word = ""
                repeat(5) {
                    pinyin.compose("jiv")
                    val item = pinyin.corrections(flagged(3, 2, 'n'))!!.items.first { it.word != original }
                    word = pinyin.select(item)!!
                }
                pinyin.configure(learns = false, fuzzy = emptySet())
                pinyin.configure(learns = true, fuzzy = emptySet())
                assertEquals(if (learns) word else original, pinyin.candidatesFor("jin").first())
            }
            assertTrue(pinyin.clearLearnedWords())
        }
    }

    @Test
    fun clearingForgetsLearnedWords() {
        load()
        val input = "pangqiuzhe"
        instrumentation.runOnMainSync {
            val pinyin = Engines.pinyin!!
            assertTrue(pinyin.clearLearnedWords())
            val ranking = pinyin.candidatesFor(input)
            var phrase = ""
            repeat(5) { phrase = pinyin.commitUnusual(input) }
            assertEquals(phrase, pinyin.candidatesFor(input).first())

            assertTrue(pinyin.clearLearnedWords())
            assertEquals(ranking, pinyin.candidatesFor(input))
            // Reopening the user dictionary does not bring them back.
            pinyin.configure(learns = false, fuzzy = emptySet())
            pinyin.configure(learns = true, fuzzy = emptySet())
            assertEquals(ranking, pinyin.candidatesFor(input))
        }
    }

    @Test
    fun aPrivateSessionLeavesRankingAndUserDataAlone() {
        load()
        val input = "pangqiuzhe"
        instrumentation.runOnMainSync {
            val pinyin = Engines.pinyin!!
            pinyin.configure(learns = false, fuzzy = emptySet())
            val ranking = pinyin.candidatesFor(input)
            val data = userData()
            var phrase = ""
            repeat(5) { phrase = pinyin.commitUnusual(input) }
            assertEquals(ranking, pinyin.candidatesFor(input))
            assertEquals(data, userData())
            assertNotEquals(phrase, ranking.first())

            // Control: the same commits are remembered once learning is on.
            pinyin.configure(learns = true, fuzzy = emptySet())
            repeat(5) { pinyin.commitUnusual(input) }
            assertEquals(phrase, pinyin.candidatesFor(input).first())
            assertNotEquals(data, userData())
        }
    }

    @Test
    fun nextWordsComeFromTheInstalledDatabase() {
        load()
        instrumentation.runOnMainSync {
            val pinyin = Engines.pinyin!!
            assertEquals(listOf("的", "我们", "是", "早上", "晚上"), pinyin.nextWords("今天"))
            assertEquals(emptyList<String>(), pinyin.nextWords("中国人"))
        }
    }

    /** R43.2 on real librime: reverting right after a commit leaves the ranking as it was. */
    @Test
    fun revertingACommitForgetsIt() {
        load()
        val input = "pangqiuzhe"
        instrumentation.runOnMainSync {
            val pinyin = Engines.pinyin!!
            pinyin.configure(learns = true, fuzzy = emptySet())
            assertTrue(pinyin.clearLearnedWords())
            val ranking = pinyin.candidatesFor(input)
            val phrase = pinyin.commitUnusual(input)
            pinyin.revertLearning()
            assertEquals(ranking, pinyin.candidatesFor(input))
            pinyin.configure(learns = false, fuzzy = emptySet())
            pinyin.configure(learns = true, fuzzy = emptySet())
            assertEquals(ranking, pinyin.candidatesFor(input))

            // Control: the same commit without the revert is remembered.
            assertEquals(phrase, pinyin.commitUnusual(input))
            assertEquals(phrase, pinyin.candidatesFor(input).first())
            assertTrue(pinyin.clearLearnedWords())
        }
    }
}
