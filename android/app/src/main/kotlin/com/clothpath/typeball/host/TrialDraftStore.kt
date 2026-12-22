package com.clothpath.typeball.host

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase

/** The manuscript and its selection (UTF-16 units, like NSRange). */
data class TrialDraft(val text: String, val location: Int, val length: Int)

/** One row in the app's own SQLite file; a save is durable against process death. */
class TrialDraftStore private constructor(private val db: SQLiteDatabase) : AutoCloseable {
    private var last: TrialDraft? = null

    fun load(): TrialDraft? = db.rawQuery("SELECT ink, pos, len FROM manuscript WHERE id = 1", null).use {
        if (!it.moveToFirst()) return null
        val text = it.getString(0)
        val location = it.getInt(1).coerceIn(0, text.length)
        TrialDraft(text, location, it.getInt(2).coerceIn(0, text.length - location)).also { draft -> last = draft }
    }

    fun save(text: String, location: Int, length: Int) {
        val next = TrialDraft(text, location, length)
        if (next == last) return
        val values = ContentValues()
        values.put("pos", location)
        values.put("len", length)
        // A caret move does not rewrite the manuscript.
        if (last?.text == text) {
            db.update("manuscript", values, "id = 1", null)
        } else {
            values.put("id", 1)
            values.put("ink", text)
            db.insertWithOnConflict("manuscript", null, values, SQLiteDatabase.CONFLICT_REPLACE)
        }
        last = next
    }

    override fun close() = db.close()

    companion object {
        fun open(context: Context, name: String = "trial-draft.sqlite"): TrialDraftStore {
            val file = context.getDatabasePath(name)
            file.parentFile?.mkdirs()
            val db = SQLiteDatabase.openOrCreateDatabase(file, null)
            db.enableWriteAheadLogging()
            db.execSQL("PRAGMA synchronous=NORMAL")
            db.execSQL(
                "CREATE TABLE IF NOT EXISTS manuscript (id INTEGER PRIMARY KEY CHECK(id=1), " +
                    "ink TEXT NOT NULL, pos INTEGER NOT NULL, len INTEGER NOT NULL)"
            )
            return TrialDraftStore(db)
        }
    }
}
