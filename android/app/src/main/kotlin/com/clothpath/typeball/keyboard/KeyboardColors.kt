package com.clothpath.typeball.keyboard

/**
 * R25: every colour the keyboard draws in code, light and dark. The art of the dark set
 * carries the rest; the ball, the bay and the badge are the same in both.
 */
internal class KeyboardColors private constructor(
    val dark: Boolean,
    /** Backing under the casting, its rim and the paper of the strip and grid. */
    val enamel: Int,
    val edge: Int,
    val paper: Int,
    /** Candidates, grid, preedit and buttons; the views add their own alphas. */
    val ink: Int,
    /** Alpha of [ink] under a selected or pressed candidate. */
    val highlight: Float,
    val wellLip: Int,
    val wellShade: Int,
    val letterInk: Int,
    val functionInk: Int,
    val latchOn: Int,
    val latchOff: Int,
    val plate: Int,
    val plateInk: Int,
    val plateBorder: Int,
) {
    companion object {
        val LIGHT = KeyboardColors(
            dark = false, enamel = rgb(0xc0b8ac), edge = rgb(0xd9cdbf), paper = rgb(0xe1dcd2), ink = rgb(0x192932),
            highlight = 0.11f, wellLip = rgb(0xfffae8, 0.62f), wellShade = rgb(0x3b2917),
            letterInk = rgb(0x19292e), functionInk = rgb(0xf7f3eb), latchOn = rgb(0xff833d), latchOff = rgb(0x172832),
            plate = rgb(0xefe9dc), plateInk = rgb(0x1b2a33), plateBorder = rgb(0x2a3038, 0.35f),
        )
        val DARK = KeyboardColors(
            dark = true, enamel = rgb(0x212427), edge = rgb(0x2a2e31), paper = rgb(0x14171a), ink = rgb(0xf3ebdc),
            highlight = 0.14f, wellLip = rgb(0x6b7175, 0.35f), wellShade = rgb(0),
            letterInk = rgb(0xf3ebdc), functionInk = rgb(0xf3ebdc), latchOn = rgb(0xff833d), latchOff = rgb(0x0e161c),
            plate = rgb(0x5a6166), plateInk = rgb(0xf3ebdc), plateBorder = rgb(0, 0.45f),
        )

        fun of(dark: Boolean) = if (dark) DARK else LIGHT
    }
}
