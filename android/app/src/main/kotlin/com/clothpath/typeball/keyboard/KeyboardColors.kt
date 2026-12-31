package com.clothpath.typeball.keyboard

/**
 * R25: every colour the keyboard draws in code, light and dark. The art of the dark set
 * carries the rest; the ball and the bay are the same in both.
 */
internal class KeyboardColors private constructor(
    val dark: Boolean,
    /** Backing under the casting, its rim and the paper of the strip and grid. */
    val enamel: Int,
    val edge: Int,
    val paper: Int,
    /** Candidates, grid, preedit and buttons; the views add their own alphas. */
    val ink: Int,
    /** R59: the pinyin in the strip, the hairlines and the backing of the first candidate. */
    val mute: Int,
    val line: Int,
    val pill: Int,
    /** R60: the engraved name under the keys, and the highlight below its letters. */
    val mark: Int,
    val markHighlight: Int,
    /** Alpha of [ink] under a selected or pressed candidate. */
    val highlight: Float,
    val wellLip: Int,
    val wellShade: Int,
    val letterInk: Int,
    val functionInk: Int,
    /** The language on the space bar: quieter than a letter, still 4.5:1 on the cap. */
    val spaceLegend: Int,
    /** R28: the hold symbol in a letter cap's corner; quieter than the letter. */
    val holdHint: Int,
    val latchOn: Int,
    val latchOff: Int,
    /** R57: the preview plate's keycap material, face and skirt from top to bottom. */
    val plateFaceTop: Int,
    val plateFaceBottom: Int,
    val plateSkirtTop: Int,
    val plateSkirtBottom: Int,
    val plateHighlight: Int,
    val plateShadow: Int,
    val plateInk: Int,
) {
    companion object {
        val LIGHT = KeyboardColors(
            dark = false, enamel = rgb(0xc0b8ac), edge = rgb(0xd9cdbf), paper = rgb(0xe1dcd2), ink = rgb(0x192932),
            mute = rgb(0x4a575d), line = rgb(0x192932, 0.16f), pill = rgb(0x192932, 0.09f),
            mark = rgb(0x8d8476), markHighlight = rgb(0xffffff, 0.55f),
            highlight = 0.11f, wellLip = rgb(0xfffae8, 0.62f), wellShade = rgb(0x3b2917),
            letterInk = rgb(0x19292e), functionInk = rgb(0xf7f3eb), spaceLegend = rgb(0x3a464b), holdHint = rgb(0x465359), latchOn = rgb(0xff833d), latchOff = rgb(0x172832),
            plateFaceTop = rgb(0xddd8ce), plateFaceBottom = rgb(0xe9e5dc),
            plateSkirtTop = rgb(0xf0ece3), plateSkirtBottom = rgb(0xb3a999),
            plateHighlight = rgb(0xffffff, 0.95f), plateShadow = rgb(0x281e12, 0.45f), plateInk = rgb(0x1b2a33),
        )
        val DARK = KeyboardColors(
            dark = true, enamel = rgb(0x212427), edge = rgb(0x2a2e31), paper = rgb(0x14171a), ink = rgb(0xf3ebdc),
            mute = rgb(0xb5b0a6), line = rgb(0xf3ebdc, 0.13f), pill = rgb(0xf3ebdc, 0.12f),
            mark = rgb(0x6a7074), markHighlight = rgb(0, 0.8f),
            highlight = 0.14f, wellLip = rgb(0x6b7175, 0.35f), wellShade = rgb(0),
            letterInk = rgb(0xf3ebdc), functionInk = rgb(0xf3ebdc), spaceLegend = rgb(0xd8d2c6), holdHint = rgb(0xd8d2c6), latchOn = rgb(0xff833d), latchOff = rgb(0x0e161c),
            plateFaceTop = rgb(0x4c5357), plateFaceBottom = rgb(0x575e62),
            plateSkirtTop = rgb(0x788085), plateSkirtBottom = rgb(0x2b3033),
            plateHighlight = rgb(0xffffff, 0.35f), plateShadow = rgb(0, 0.75f), plateInk = rgb(0xf3ebdc),
        )

        fun of(dark: Boolean) = if (dark) DARK else LIGHT
    }
}
