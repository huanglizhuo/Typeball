package com.clothpath.typeball.data

import android.content.Context
import android.content.res.AssetManager
import android.os.Handler
import android.os.Looper
import android.util.Log
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import kotlin.concurrent.thread

/**
 * Copies the word database and the pinyin data out of the APK, because SQLite and librime need
 * real files. A copy is built aside and renamed into place, so an installed directory is always
 * complete; a copy cut off by a kill or a full disk is discarded and redone on the next call.
 */
object AssetInstaller {
    class Installed(val directory: File) {
        val database = File(directory, "english.sqlite")
        /** librime shared data: the yaml files and `build/`. */
        val pinyinData = File(directory, "pinyin-data")
    }

    private val assets = listOf("english.sqlite", "pinyin-data")

    /** The finished install for this build of the app, or null. Cheap enough for the main thread. */
    fun installed(context: Context): Installed? =
        target(context).takeIf { it.isDirectory }?.let(::Installed)

    /** Blocks; call off the main thread. */
    @Synchronized
    @Throws(IOException::class)
    fun install(context: Context): Installed {
        installed(context)?.let { return it }
        val target = target(context)
        val root = target.parentFile!!
        // Leftovers of an interrupted copy and of older versions.
        root.deleteRecursively()
        val staging = File(root, "staging")
        if (!staging.mkdirs()) throw IOException("Cannot create $staging")
        assets.forEach { copy(context.assets, it, File(staging, it)) }
        if (!staging.renameTo(target)) throw IOException("Cannot rename $staging to $target")
        return Installed(target)
    }

    /** [completion] runs on the main thread, with null if the copy failed. */
    fun installAsync(context: Context, completion: (Installed?) -> Unit) {
        val app = context.applicationContext
        thread(name = "AssetInstaller") {
            val result = try {
                install(app)
            } catch (e: IOException) {
                Log.e("AssetInstaller", "Install failed", e)
                null
            }
            Handler(Looper.getMainLooper()).post { completion(result) }
        }
    }

    // lastUpdateTime changes with every install of the APK, so rebuilt data is picked up too.
    private fun target(context: Context): File {
        val info = context.packageManager.getPackageInfo(context.packageName, 0)
        return File(context.noBackupFilesDir, "shared/${info.lastUpdateTime}")
    }

    private fun copy(assets: AssetManager, path: String, destination: File) {
        val children = assets.list(path).orEmpty()
        if (children.isNotEmpty()) {
            if (!destination.mkdirs()) throw IOException("Cannot create $destination")
            children.forEach { copy(assets, "$path/$it", File(destination, it)) }
            return
        }
        assets.open(path).use { input ->
            FileOutputStream(destination).use { output ->
                input.copyTo(output, 1 shl 17)
                output.fd.sync()
            }
        }
    }
}
