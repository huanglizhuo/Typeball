package com.clothpath.typeball.data

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class RimeSmokeTest {
    @Test
    fun installedPinyinDataConvertsNihao() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val data = AssetInstaller.install(context).pinyinData
        var candidates = emptyList<String>()
        instrumentation.runOnMainSync {
            RimeNative.initialize(data, File(context.cacheDir, "rime-test"))
            val session = RimeNative.createSession()
            assertNotEquals(0L, session)
            assertTrue(RimeNative.selectSchema(session, "clothtype_pinyin"))
            "nihao".forEach { assertTrue(RimeNative.processKey(session, it.code)) }
            candidates = RimeNative.getContext(session)!!.candidates
            RimeNative.clearComposition(session)
        }
        assertEquals("你好", candidates.firstOrNull())
    }
}
