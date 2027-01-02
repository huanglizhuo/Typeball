package com.clothpath.typeball.data

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class RimeSmokeTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext

    private fun withSession(block: (Long) -> Unit) {
        val data = AssetInstaller.install(context).pinyinData
        instrumentation.runOnMainSync {
            RimeNative.initialize(data, File(context.cacheDir, "rime-test"))
            val session = RimeNative.createSession()
            assertNotEquals(0L, session)
            try {
                block(session)
            } finally {
                RimeNative.clearComposition(session)
            }
        }
    }

    private fun typeAndContext(
        session: Long,
        schema: String,
        input: String,
        emoji: Boolean = false,
    ): RimeNative.Context {
        assertTrue("selectSchema($schema)", RimeNative.selectSchema(session, schema))
        RimeNative.setOption(session, "emoji", emoji)
        RimeNative.clearComposition(session)
        input.forEach { assertTrue("processKey($it) on $schema", RimeNative.processKey(session, it.code)) }
        return RimeNative.getContext(session)!!
    }

    @Test
    fun installedPinyinDataConvertsNihao() {
        var candidates = emptyList<String>()
        withSession { session ->
            candidates = typeAndContext(session, "clothtype_pinyin", "nihao").candidates
        }
        assertEquals("你好", candidates.firstOrNull())
    }

    @Test
    fun grammarModelConvertsLongSentence() {
        var candidates = emptyList<String>()
        withSession { session ->
            candidates = typeAndContext(session, "clothtype_pinyin", "woxiangqingjiayitian").candidates
        }
        assertEquals("我想请假一天", candidates.firstOrNull())
    }

    @Test
    fun extendedHotwordsAndRareCharactersAreAvailable() {
        var hotword = emptyList<String>()
        var rare = emptyList<String>()
        withSession { session ->
            hotword = typeAndContext(session, "clothtype_pinyin", "damoxing").candidates
            typeAndContext(session, "clothtype_pinyin", "zhe")
            rare = RimeNative.getCandidates(session, 0, 100)
        }
        assertEquals("大模型", hotword.firstOrNull())
        assertTrue("expected 喆 in top 100 for zhe", "喆" in rare)
    }

    @Test
    fun emojiOptionTogglesEmojiCandidates() {
        var withEmoji = emptyList<String>()
        var withoutEmoji = emptyList<String>()
        withSession { session ->
            withEmoji = typeAndContext(session, "clothtype_pinyin", "kaixin", emoji = true).candidates
            withoutEmoji = typeAndContext(session, "clothtype_pinyin", "kaixin", emoji = false).candidates
        }
        assertTrue("expected 😄 when emoji=true, got $withEmoji", "😄" in withEmoji)
        assertFalse("expected no 😄 when emoji=false, got $withoutEmoji", "😄" in withoutEmoji)
    }

    @Test
    fun nineKeyRetainsCommentWithEmoji() {
        var emojiCtx: RimeNative.Context? = null
        withSession { session ->
            emojiCtx = typeAndContext(session, "clothtype_t9", "64426", emoji = true)
        }
        assertTrue("expected non-empty comment with emoji=true", emojiCtx!!.comment.isNotEmpty())
    }

    @Test
    fun allFourShuangpinSchemasConvert() {
        val cases = listOf(
            Triple("clothtype_sp_xiaohe", "nihc", "你好"),
            Triple("clothtype_sp_zrm", "nihk", "你好"),
            Triple("clothtype_sp_ms", "bzj;", "北京"),
            Triple("clothtype_sp_sogou", "bzj;", "北京"),
        )
        withSession { session ->
            for ((schema, input, expected) in cases) {
                val first = typeAndContext(session, schema, input).candidates.firstOrNull()
                assertEquals("$schema $input", expected, first)
            }
        }
    }

    @Test
    fun fuzzyFhAndRlSchemasConvert() {
        withSession { session ->
            val fh = typeAndContext(session, "clothtype_pinyin_f", "heiji").candidates
            assertTrue("expected 飞机 in top 5 for heiji under f/h fuzzy, got $fh", "飞机" in fh.take(5))
            val rl = typeAndContext(session, "clothtype_pinyin_r", "len").candidates
            assertTrue("expected 人 in top 5 for len under r/l fuzzy, got $rl", "人" in rl.take(5))
        }
    }

    @Test
    fun privateSchemaConvertsNormally() {
        withSession { session ->
            val full = typeAndContext(session, "clothtype_pinyin_private", "nihao").candidates
            val ms = typeAndContext(session, "clothtype_sp_ms_private", "bzj;").candidates
            assertEquals("你好", full.firstOrNull())
            assertEquals("北京", ms.firstOrNull())
        }
    }
}
