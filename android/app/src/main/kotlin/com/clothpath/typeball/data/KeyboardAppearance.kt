package com.clothpath.typeball.data

import android.content.res.Configuration
import com.clothpath.typeball.core.KeyboardTheme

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
