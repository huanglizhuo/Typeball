package com.clothpath.typeball.audio

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.audio.KeyboardSoundBank.Voice
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class KeyboardSoundBankTest {
    @Test
    fun everyKeyHasAShippedSampleAndEverySampleAKey() {
        val assets = InstrumentationRegistry.getInstrumentation().targetContext.assets
        val shipped = assets.list("Samples")!!.filter { it.endsWith(".wav") }.map { it.removeSuffix(".wav") }
        assertEquals(shipped.toSet(), KeyboardSoundBank.fileNames.values.toSet())
    }

    @Test
    fun voiceIsSameSampleThenIdleThenOldest() {
        val voices = List(3) { Voice(stream = it + 1, name = "v$it", started = 10L - it, ends = 100) }
        assertSame(voices[1], KeyboardSoundBank.pick(voices, "v1", 50))
        assertSame(voices[2], KeyboardSoundBank.pick(voices, "new", 50))
        voices[0].ends = 40
        assertSame(voices[0], KeyboardSoundBank.pick(voices, "new", 50))
    }
}
