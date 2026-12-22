package com.clothpath.typeball.data

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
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
    fun aPrivateSessionLeavesRankingAndUserDataAlone() {
        load()
        val input = "pangqiuzhe"
        instrumentation.runOnMainSync {
            val pinyin = Engines.pinyin!!
            pinyin.learns = false
            val ranking = pinyin.candidatesFor(input)
            val data = userData()
            var phrase = ""
            repeat(5) { phrase = pinyin.commitUnusual(input) }
            assertEquals(ranking, pinyin.candidatesFor(input))
            assertEquals(data, userData())
            assertNotEquals(phrase, ranking.first())

            // Control: the same commits are remembered once learning is on.
            pinyin.learns = true
            repeat(5) { pinyin.commitUnusual(input) }
            assertEquals(phrase, pinyin.candidatesFor(input).first())
            assertNotEquals(data, userData())
        }
    }
}
