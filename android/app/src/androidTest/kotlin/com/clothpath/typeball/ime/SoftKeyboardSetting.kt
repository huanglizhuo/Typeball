package com.clothpath.typeball.ime

/**
 * A device with a hardware keyboard attached, as the emulator is, shows no soft keyboard by
 * default. Turns it on; the returned call puts back what was there.
 */
internal fun showSoftKeyboard(shell: (String) -> String): () -> Any {
    val name = "secure show_ime_with_hard_keyboard"
    val previous = shell("settings get $name")
    shell("settings put $name 1")
    return { shell(if (previous == "null") "settings delete $name" else "settings put $name $previous") }
}
