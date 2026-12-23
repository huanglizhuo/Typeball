package com.clothpath.typeball.data

import android.content.res.AssetManager
import android.content.res.Configuration
import com.clothpath.typeball.core.KeyboardTheme
import org.json.JSONArray

/** UIUserInterfaceStyle as a `Configuration.uiMode` night flag; UNDEFINED follows the system. */
val KeyboardTheme.style: Int
    get() = when (this) {
        KeyboardTheme.SYSTEM -> Configuration.UI_MODE_NIGHT_UNDEFINED
        KeyboardTheme.LIGHT -> Configuration.UI_MODE_NIGHT_NO
        KeyboardTheme.DARK -> Configuration.UI_MODE_NIGHT_YES
    }

/** R25: whether this theme draws dark while the system's `Configuration.uiMode` is [systemUiMode]. */
fun KeyboardTheme.isDark(systemUiMode: Int): Boolean {
    val night = style.takeIf { it != Configuration.UI_MODE_NIGHT_UNDEFINED } ?: (systemUiMode and Configuration.UI_MODE_NIGHT_MASK)
    return night == Configuration.UI_MODE_NIGHT_YES
}

/** One entry of the shared skins.json. Lengths are in points (= dp). */
data class TypewriterSkin(
    val id: String,
    val name: String,
    val artDirectory: String,
    val soundDirectory: String,
    val referenceWidth: Float,
    val referenceHeight: Float,
    val railInset: Float?,
    val model: String?,
    val barInk: String?,
    val caseColor: String?,
) {
    /** Asset path of one piece of this skin's art. */
    fun artwork(name: String, extension: String): String = "$artDirectory/$name.$extension"

    companion object {
        private var cache: List<TypewriterSkin>? = null

        @Synchronized
        fun available(assets: AssetManager): List<TypewriterSkin> = cache ?: run {
            val array = JSONArray(assets.open("skins.json").bufferedReader().use { it.readText() })
            List(array.length()) { index ->
                val skin = array.getJSONObject(index)
                fun optional(key: String) = if (skin.has(key)) skin.getString(key) else null
                TypewriterSkin(
                    id = skin.getString("id"),
                    name = skin.getString("name"),
                    artDirectory = skin.getString("artDirectory"),
                    soundDirectory = skin.getString("soundDirectory"),
                    referenceWidth = skin.getDouble("referenceWidth").toFloat(),
                    referenceHeight = skin.getDouble("referenceHeight").toFloat(),
                    railInset = optional("railInset")?.toFloat(),
                    model = optional("model"),
                    barInk = optional("barInk"),
                    caseColor = optional("caseColor"),
                )
            }.also {
                check(it.isNotEmpty()) { "Missing bundled typewriter skins" }
                cache = it
            }
        }

        fun selectric(assets: AssetManager): TypewriterSkin = available(assets)[0]

        fun resolve(assets: AssetManager, id: String?): TypewriterSkin =
            available(assets).find { it.id == id } ?: selectric(assets)
    }
}

/** UIColor(skinHex:): "rrggbb" to an opaque ARGB color, or null. */
fun skinColor(hex: String): Int? =
    hex.takeIf { it.length == 6 }?.toIntOrNull(16)?.takeIf { it >= 0 }?.let { it or (0xFF shl 24) }
