package com.clothpath.typeball.audio

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.SoundPool
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import android.util.Log
import com.clothpath.typeball.core.FunctionKeyID
import com.clothpath.typeball.core.KeyboardSounds
import com.clothpath.typeball.core.NineKey
import com.clothpath.typeball.core.SelectricSound
import java.io.IOException

/**
 * Eight voices over SoundPool. Like the iOS .ambient session it takes no audio focus, so other
 * apps keep playing, follows the media volume and is silent unless the ringer mode is normal.
 * All SoundPool work runs on one thread.
 */
class KeyboardSoundBank(context: Context) : KeyboardSounds {
    private val assets = context.applicationContext.assets
    private val audio = context.applicationContext.getSystemService(AudioManager::class.java)
    private val queue = Handler(HandlerThread("KeyboardSound").apply { start() }.looper)

    private class Sample(val id: Int, val millis: Long)
    internal class Voice(var stream: Int = 0, var name: String = "", var started: Long = 0, var ends: Long = 0)

    private var pool: SoundPool? = null
    private val samples = HashMap<String, Sample>()
    private val voices = List(VOICE_COUNT) { Voice() }
    /** 总音量 0…1。 */
    /** Bumped by [stop] so that strikes already queued stay silent. */
    @Volatile private var generation = 0

    override fun prepare() {
        queue.post { load() }
    }

    override fun play(keyID: String, gain: Float) {
        val requested = generation
        queue.post {
            if (requested != generation || audio.ringerMode != AudioManager.RINGER_MODE_NORMAL) return@post
            val name = fileNames[keyID.lowercase()] ?: return@post
            val pool = load()
            val sample = samples[name] ?: return@post
            val now = SystemClock.uptimeMillis()
            val voice = pick(voices, name, now)
            if (voice.stream != 0) pool.stop(voice.stream)
            val level = 0.82f * gain.coerceIn(0f, 1f)
            voice.stream = pool.play(sample.id, level, level, 1, 0, 1f)
            voice.name = name
            voice.started = now
            voice.ends = if (voice.stream == 0) 0 else now + sample.millis // 0: not decoded yet.
        }
    }

    override fun stop() {
        generation++
        queue.post {
            voices.forEach {
                if (it.stream != 0) pool?.stop(it.stream)
                it.stream = 0
                it.ends = 0
            }
        }
    }

    /** Frees the decoded samples (memory pressure, service destroyed); the next use reloads. */
    fun release() {
        generation++
        queue.post {
            pool?.release()
            pool = null
            samples.clear()
            voices.forEach { it.stream = 0; it.ends = 0 }
        }
    }

    private fun load(): SoundPool = pool ?: SoundPool.Builder()
        .setMaxStreams(VOICE_COUNT)
        .setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build(),
        )
        .build()
        .also { new ->
            pool = new
            for (name in fileNames.values) {
                try {
                    assets.openFd("Samples/$name.wav").use {
                        // All samples are 48 kHz mono 16-bit behind a 44-byte header.
                        samples[name] = Sample(new.load(it, 1), (it.length - 44) / 96)
                    }
                } catch (e: IOException) {
                    Log.w("KeyboardSoundBank", "Missing sample $name", e)
                }
            }
        }

    internal companion object {
        const val VOICE_COUNT = 8

        /** The voice already playing this sample, else an idle one, else the oldest. */
        fun pick(voices: List<Voice>, name: String, now: Long): Voice =
            voices.firstOrNull { it.ends > now && it.name == name }
                ?: voices.firstOrNull { it.ends <= now }
                ?: voices.minBy { it.started }

        /** Key ID to Samples/<name>.wav; see SOUND-MANIFEST.md. */
        val fileNames: Map<String, String> = buildMap {
            SelectricSound.entries.forEach { put(it.sample, it.sample) }
            (('a'..'z') + ('0'..'9')).forEach { put("$it", "$it") }
            listOf("space", "shift", "delete", "return", "numbers", "letters", "symbols", "settings", "bell")
                .forEach { put(it, it) }
            put("nextkeyboard", "nextKeyboard")
            val punctuation = "- hyphen / slash : colon ; semicolon ( paren-left ) paren-right $ dollar @ at " +
                "\" quote . period , comma & ampersand ? question ! exclamation ' apostrophe ’ curly-apostrophe " +
                "[ bracket-left ] bracket-right { brace-left } brace-right # hash % percent ^ caret * asterisk " +
                "+ plus = equal _ underscore \\ backslash | bar ~ tilde < less > greater € euro £ sterling " +
                "¥ yen · middot • bullet"
            punctuation.split(" ").chunked(2).forEach { put(it[0], it[1]) }
            // R69: a nine-key sounds like a letter of its group; '1' is the separator key.
            ('2'..'9').forEach { put(NineKey.id(it), NineKey.groups.getValue(it)[1].toString()) }
            put(NineKey.id('1'), "apostrophe")
            put(FunctionKeyID.clear, "delete") // 重输清掉拼音，听同退格
        }
    }
}
