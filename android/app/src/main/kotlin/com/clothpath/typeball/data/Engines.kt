package com.clothpath.typeball.data

import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteException
import android.util.Log
import com.clothpath.typeball.core.CandidateEngine
import com.clothpath.typeball.core.PinyinEngine
import com.clothpath.typeball.core.RimeSession
import com.clothpath.typeball.core.SqliteStore
import java.io.File

/**
 * The word database and librime, shared by the input method and the app. Main thread only.
 * Until the assets are installed English completes from wordlist.txt and there is no pinyin.
 */
object Engines {
    var candidates: CandidateEngine? = null
        private set
    var pinyin: PinyinEngine? = null
        private set

    private var installed = false
    private var installing = false
    private val waiting = ArrayList<() -> Unit>()

    /** Fills [candidates] at once; [completion] runs when the full engines are in place. */
    fun load(context: Context, completion: () -> Unit) {
        if (installed) return completion()
        val app = context.applicationContext
        if (candidates == null) {
            val words = app.assets.open("wordlist.txt").bufferedReader().use { it.readText() }
            candidates = CandidateEngine(null, words)
        }
        waiting.add(completion)
        if (installing) return
        installing = true
        AssetInstaller.installAsync(app) { result ->
            installing = false
            if (result == null) {
                waiting.clear() // Tried again on the next load.
                return@installAsync
            }
            installed = true
            open(result.database)?.let { candidates = CandidateEngine(it) }
            pinyin = NativeRimeSession.create(result.pinyinData, File(app.filesDir, "Rime"))?.let(::PinyinEngine)
            waiting.forEach { it() }
            waiting.clear()
        }
    }

    private fun open(file: File): SqliteStore? {
        val database = try {
            SQLiteDatabase.openDatabase(
                file.path, null, SQLiteDatabase.OPEN_READONLY or SQLiteDatabase.NO_LOCALIZED_COLLATORS,
            )
        } catch (e: SQLiteException) {
            Log.e("Engines", "Cannot open the word database", e)
            return null
        }
        return SqliteStore { sql, parameters ->
            try {
                database.rawQuery(sql, parameters.toTypedArray()).use { cursor ->
                    buildList {
                        while (cursor.moveToNext()) add(
                            List(cursor.columnCount) {
                                when (cursor.getType(it)) {
                                    Cursor.FIELD_TYPE_NULL -> null
                                    Cursor.FIELD_TYPE_STRING -> cursor.getString(it)
                                    else -> cursor.getDouble(it)
                                }
                            },
                        )
                    }
                }
            } catch (e: SQLiteException) {
                emptyList() // No message: it would carry the typed words.
            }
        }
    }
}

class NativeRimeSession private constructor(private var id: Long) : RimeSession {
    override fun selectSchema(schema: String) = RimeNative.selectSchema(id, schema)
    override fun candidates(from: Int, limit: Int) = RimeNative.getCandidates(id, from, limit)

    override fun deleteUserDictionary(): Boolean {
        // The sessions hold the LevelDB open: close them first, then start a new one.
        RimeNative.cleanupAllSessions()
        val removed = RimeNative.userDataDir?.listFiles().orEmpty()
            .filter { it.name.startsWith("$SCHEMA.userdb") }
            .all { it.deleteRecursively() }
        id = RimeNative.createSession()
        return removed && id != 0L
    }

    override fun processKey(keycode: Int) = RimeNative.processKey(id, keycode)
    override fun getInput() = RimeNative.getInput(id)
    override fun setInput(input: String) {
        RimeNative.setInput(id, input)
    }
    override fun selectCandidate(index: Int) = RimeNative.selectCandidate(id, index)
    override fun commitComposition() {
        RimeNative.commitComposition(id)
    }
    override fun clearComposition() = RimeNative.clearComposition(id)
    override fun getCommit() = RimeNative.getCommit(id)
    override fun getContext() = RimeNative.getContext(id)?.let { RimeSession.Context(it.preedit, it.candidates) }

    companion object {
        private const val SCHEMA = "clothtype_pinyin"

        fun create(shared: File, user: File): NativeRimeSession? {
            RimeNative.initialize(shared, user)
            val id = RimeNative.createSession()
            if (id == 0L || !RimeNative.selectSchema(id, SCHEMA)) {
                Log.e("Engines", "librime cannot load the pinyin schema")
                return null
            }
            return NativeRimeSession(id)
        }
    }
}
