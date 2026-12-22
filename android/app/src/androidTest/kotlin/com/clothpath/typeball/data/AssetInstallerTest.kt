package com.clothpath.typeball.data

import android.database.sqlite.SQLiteDatabase
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import java.security.MessageDigest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class AssetInstallerTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val root = File(context.noBackupFilesDir, "shared")

    private fun digest(stream: java.io.InputStream): String = stream.use {
        val sha = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(1 shl 16)
        while (true) {
            val count = it.read(buffer)
            if (count < 0) break
            sha.update(buffer, 0, count)
        }
        sha.digest().joinToString("") { byte -> "%02x".format(byte) }
    }

    private fun assetFiles(path: String): List<String> {
        val children = context.assets.list(path).orEmpty()
        return if (children.isEmpty()) listOf(path) else children.flatMap { assetFiles("$path/$it") }
    }

    @Test
    fun installsOnceAndRecoversFromAnInterruptedCopy() {
        // What a kill in the middle of a copy leaves behind, plus an older version.
        root.deleteRecursively()
        File(root, "staging/pinyin-data").mkdirs()
        File(root, "staging/english.sqlite").writeText("half")
        File(root, "1").mkdirs()
        assertNull(AssetInstaller.installed(context))

        val installed = AssetInstaller.install(context)

        assertEquals(listOf(installed.directory.name), root.list()!!.toList())
        val files = assetFiles("english.sqlite") + assetFiles("pinyin-data")
        assertTrue(files.size > 3)
        files.forEach {
            assertEquals(it, digest(context.assets.open(it)), digest(File(installed.directory, it).inputStream()))
        }
        SQLiteDatabase.openDatabase(installed.database.path, null, SQLiteDatabase.OPEN_READONLY).use { db ->
            db.rawQuery("SELECT count(*) FROM sqlite_master WHERE type = 'table'", null).use {
                assertTrue(it.moveToFirst() && it.getInt(0) > 0)
            }
        }

        val stamp = installed.database.lastModified()
        assertEquals(installed.directory, AssetInstaller.install(context).directory)
        assertEquals(stamp, installed.database.lastModified())
    }

    @Test
    fun sharedResourcesAreBundled() {
        listOf("skins.json", "wordlist.txt", "LaunchAnimation.mp4", "LaunchPoster.jpg", "WorkbenchBrand.png",
            "selectric/typeball-shell.bin", "Samples/a.wav", "licenses/arimo.txt").forEach {
            context.assets.open(it).use { stream -> assertTrue(it, stream.read() >= 0) }
        }
        // SoundPool and MediaPlayer need these stored uncompressed.
        context.assets.openFd("Samples/a.wav").close()
        context.assets.openFd("LaunchAnimation.mp4").close()
    }
}
