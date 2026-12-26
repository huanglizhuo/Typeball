package com.clothpath.typeball.data

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.R
import com.clothpath.typeball.host.TrialDraftStore
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.xmlpull.v1.XmlPullParser
import java.io.File

/** R40: the two rule files name exactly the places the code writes typed content to. */
@RunWith(AndroidJUnit4::class)
class BackupRulesTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext

    /** "section/domain/path" of every exclude; any other rule shows up as an extra entry. */
    private fun rules(id: Int): Set<String> {
        val parser = context.resources.getXml(id)
        val found = mutableSetOf<String>()
        var section = ""
        while (parser.next() != XmlPullParser.END_DOCUMENT) {
            if (parser.eventType != XmlPullParser.START_TAG) continue
            if (parser.depth == 1) section = parser.name
            if (parser.name == "exclude" || parser.name == "include") {
                val kind = if (parser.name == "include") "include " else ""
                found += "$kind$section/" + parser.getAttributeValue(null, "domain") + "/" + parser.getAttributeValue(null, "path")
            } else if (parser.depth > 1) {
                section = parser.name
            }
        }
        return found
    }

    @Test
    fun excludesWhatTheCodeWrites() {
        // Where the code really puts them.
        val suite = KeyboardSettings.SUITE_NAME
        val kept = context.getSharedPreferences("$suite.kept", 0)
        val before = kept.all["clothtype.keptWords"] as String?
        KeyboardSettings(context).keptWords = listOf("teh")
        kept.edit().commit()
        assertTrue(File(context.dataDir, "shared_prefs/$suite.kept.xml").exists())
        kept.edit().putString("clothtype.keptWords", before).commit()
        TrialDraftStore.open(context).close()
        assertTrue(File(context.dataDir, "databases/trial-draft.sqlite").exists())
        assertEquals(File(context.dataDir, "files"), context.filesDir) // Engines: filesDir/Rime.

        val paths = listOf("file/Rime", "sharedpref/$suite.kept.xml") +
            listOf("", "-wal", "-shm", "-journal").map { "database/trial-draft.sqlite$it" }
        assertEquals(paths.map { "cloud-backup/$it" }.toSet(), rules(R.xml.data_extraction_rules))
        assertEquals(paths.map { "full-backup-content/$it" }.toSet(), rules(R.xml.backup_rules))
    }
}
