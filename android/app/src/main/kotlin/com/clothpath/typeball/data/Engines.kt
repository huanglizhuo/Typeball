package com.clothpath.typeball.data

import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteException
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.clothpath.typeball.core.CandidateEngine
import com.clothpath.typeball.core.DictionaryStatus
import com.clothpath.typeball.core.EngineLoader
import com.clothpath.typeball.core.InputLanguage
import com.clothpath.typeball.core.PinyinEngine
import com.clothpath.typeball.core.RimeSession
import com.clothpath.typeball.core.SqliteStore
import java.io.File
import kotlin.concurrent.thread

/**
 * The word database and librime, shared by the input method and the app. Main thread only.
 * Until the assets are installed English completes from wordlist.txt and there is no pinyin.
 */
object Engines {
    var candidates: CandidateEngine? = null
        private set
    var pinyin: PinyinEngine? = null
        private set

    private val loader = EngineLoader(::install)
    private lateinit var app: Context
    private var openedDatabase = false

    val status: DictionaryStatus get() = loader.status

    /**
     * Fills [candidates] at once; [completion] runs when an attempt ends, well or badly, and
     * is called again by later attempts until one succeeds.
     */
    fun load(context: Context, completion: () -> Unit) {
        app = context.applicationContext
        if (candidates == null) {
            val words = app.assets.open("wordlist.txt").bufferedReader().use { it.readText() }
            candidates = CandidateEngine(null, words, mixedWords())
        }
        loader.load(completion)
    }

    private fun mixedWords() = app.assets.open("mixed-words.txt").bufferedReader().use { it.readText() }

    fun forget(completion: () -> Unit) = loader.forget(completion)

    /** Like [load], but [completion] runs once only. */
    fun loadOnce(context: Context, completion: () -> Unit) = load(context, object : () -> Unit {
        override fun invoke() {
            forget(this)
            completion()
        }
    })

    private fun install(done: (Boolean) -> Unit) {
        AssetInstaller.installAsync(app) { result ->
            if (result != null) {
                createEngines(result.database.takeUnless { openedDatabase }, result.pinyinData, done)
            } else {
                done(false)
            }
        }
    }

    // 开英文词库、librime 建引擎和读方案要几十到上百毫秒：放到后台线程，建好后只在主线程用（R42.1）。
    // [database] 为 null 表示英文词库已打开过。
    private fun createEngines(database: File?, shared: File, done: (Boolean) -> Unit) {
        // 第一次就选对方案：关了记词时绝不碰记词方案。
        val settings = KeyboardSettings(app)
        val learns = settings.learnsWords
        val fuzzy = settings.fuzzyPinyin
        // R69：九宫格方案只打中文时用，同会话的算法，免得键盘一连上就再换一次方案。
        val nineKey = settings.nineKey && settings.language == InputLanguage.CHINESE
        val scheme = settings.pinyinScheme
        val emoji = settings.emojiSuggestions
        thread(name = "EngineLoader") {
            val english = database?.let(::open)?.let { CandidateEngine(it, mixed = mixedWords()) }
            val engine = try {
                NativeRimeSession.create(shared, File(app.filesDir, "Rime"))
                    ?.let { PinyinEngine(it, learns, fuzzy, nineKey, scheme, emoji) }
                    ?.takeIf { it.selectSchema() }
                    ?.also { it.nextTable = open(File(shared, "next.sqlite")) } // R44
            } catch (e: LinkageError) {
                Log.e("Engines", "librime is missing", e)
                null
            }
            if (engine == null) Log.e("Engines", "librime cannot load the pinyin schema")
            Handler(Looper.getMainLooper()).post {
                if (english != null) {
                    candidates = english
                    openedDatabase = true
                }
                pinyin = engine
                done(engine != null)
            }
        }
    }

    private fun open(file: File): SqliteStore? {
        val database = try {
            SQLiteDatabase.openDatabase(
                file.path, null, SQLiteDatabase.OPEN_READONLY or SQLiteDatabase.NO_LOCALIZED_COLLATORS,
            )
        } catch (e: SQLiteException) {
            Log.e("Engines", "Cannot open ${file.name}", e)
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
    override fun setOption(option: String, value: Boolean) {
        RimeNative.setOption(id, option, value)
    }
    override fun getOption(option: String) = RimeNative.getOption(id, option)
    override fun selectCandidate(index: Int) = RimeNative.selectCandidate(id, index)
    override fun commitComposition() {
        RimeNative.commitComposition(id)
    }
    override fun clearComposition() = RimeNative.clearComposition(id)
    override fun getCommit() = RimeNative.getCommit(id)
    override fun commitPreview(index: Int) = RimeNative.commitPreview(id, index)
    override fun getContext() = RimeNative.getContext(id)?.let { RimeSession.Context(it.preedit, it.candidates, it.comment) }

    companion object {
        // 方案和用户词典保留旧名，学过的词才还在。
        private const val SCHEMA = "clothtype_pinyin"

        /** Blocks; call off the main thread. No schema is selected yet. */
        fun create(shared: File, user: File): NativeRimeSession? {
            check(Looper.myLooper() != Looper.getMainLooper())
            RimeNative.initialize(shared, user)
            val id = RimeNative.createSession()
            return if (id == 0L) null else NativeRimeSession(id)
        }
    }
}
