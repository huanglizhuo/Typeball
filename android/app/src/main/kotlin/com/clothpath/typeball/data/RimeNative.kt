package com.clothpath.typeball.data

import java.io.File

/**
 * The librime C API calls that iOS PinyinEngine makes. librime is a process-wide
 * singleton: call everything from the main thread only.
 */
object RimeNative {
    /** First page of the current composition; [comment] is the first candidate's, empty without one. */
    class Context(val preedit: String, val comment: String, val candidates: List<String>)

    init {
        System.loadLibrary("rimejni")
    }

    /** The directory librime was initialised with: it holds the learned words. */
    var userDataDir: File? = null
        private set

    /** setup + initialize, once per process. [sharedDataDir] holds the yaml files and `build/`. */
    fun initialize(sharedDataDir: File, userDataDir: File) {
        if (this.userDataDir != null) return
        userDataDir.mkdirs()
        nativeInitialize(sharedDataDir.path.utf8(), userDataDir.path.utf8())
        this.userDataDir = userDataDir
    }

    /** 0 on failure. */
    external fun createSession(): Long

    /** False if [schema] cannot be loaded; the session is switched to it either way. */
    fun selectSchema(session: Long, schema: String): Boolean = nativeSelectSchema(session, schema.utf8())

    fun getCandidates(session: Long, from: Int, limit: Int): List<String> =
        nativeGetCandidates(session, from, limit).map { String(it, Charsets.UTF_8) }

    external fun cleanupAllSessions()

    external fun processKey(session: Long, keycode: Int): Boolean

    fun getInput(session: Long): String = String(nativeGetInput(session), Charsets.UTF_8)

    fun setInput(session: Long, input: String): Boolean = nativeSetInput(session, input.utf8())

    fun setOption(session: Long, option: String, value: Boolean) {
        nativeSetOption(session, option.utf8(), value)
    }

    fun getOption(session: Long, option: String): Boolean = nativeGetOption(session, option.utf8())

    external fun selectCandidate(session: Long, index: Int): Boolean

    external fun commitComposition(session: Long): Boolean

    external fun clearComposition(session: Long)

    /** Text committed since the last call (get_commit + free_commit), or null. */
    fun getCommit(session: Long): String? = nativeGetCommit(session)?.let { String(it, Charsets.UTF_8) }

    /** get_context + free_context in one crossing, or null if there is none: [preedit, comment, candidate 0, ...]. */
    fun getContext(session: Long): Context? {
        val items = nativeGetContext(session) ?: return null
        val strings = items.map { String(it, Charsets.UTF_8) }
        return Context(strings[0], strings.getOrElse(1) { "" }, strings.drop(2))
    }

    /** commit_text_preview with candidate [index] highlighted, or null. */
    fun commitPreview(session: Long, index: Int): String? =
        nativeCommitPreview(session, index)?.let { String(it, Charsets.UTF_8) }

    private fun String.utf8() = toByteArray(Charsets.UTF_8)

    private external fun nativeInitialize(sharedDataDir: ByteArray, userDataDir: ByteArray)
    private external fun nativeSelectSchema(session: Long, schema: ByteArray): Boolean
    private external fun nativeGetInput(session: Long): ByteArray
    private external fun nativeSetInput(session: Long, input: ByteArray): Boolean
    private external fun nativeSetOption(session: Long, option: ByteArray, value: Boolean)
    private external fun nativeGetOption(session: Long, option: ByteArray): Boolean
    private external fun nativeGetCommit(session: Long): ByteArray?
    private external fun nativeCommitPreview(session: Long, index: Int): ByteArray?
    private external fun nativeGetContext(session: Long): Array<ByteArray>?
    private external fun nativeGetCandidates(session: Long, from: Int, limit: Int): Array<ByteArray>
}
