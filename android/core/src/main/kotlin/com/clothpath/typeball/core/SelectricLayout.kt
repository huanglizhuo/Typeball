package com.clothpath.typeball.core

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan
import kotlin.math.max
import kotlin.math.min
import kotlin.math.tan

/** What occupies the bottom-row socket beside the space bar. */
enum class SelectricSideKey {
    GLOBE, LANGUAGE, HIDDEN;

    companion object {
        /** R26: the language key wins; a long press on it switches the input method. */
        operator fun invoke(showsGlobe: Boolean, showsLanguageKey: Boolean): SelectricSideKey =
            if (showsLanguageKey) LANGUAGE else if (showsGlobe) GLOBE else HIDDEN
    }
}

/**
 * Geometry is in points. The keyboard host owns the height, including any reserved
 * bottom inset. Only the lengths of the rails and key faces vary.
 */
data class SelectricLayout(val casting: LayoutRect, val bar: LayoutRect, val bed: LayoutRect) {
    class Keybed(size: LayoutSize, showsSideKey: Boolean = true) {
        val bay: LayoutRect
        val keys: List<LayoutRect>
        val rows: List<LayoutRect>
        /** The housing is drawn in bands because the bay or the first row moved (R18). */
        val usesVerticalBands: Boolean
        val showsBadge: Boolean
        private val fullHeight: Float
        private val columnPitch: Float
        private val rowGap: Float

        init {
            val w = max(0f, size.width)
            val h = max(0f, size.height)
            val sx = w / 390
            val sy = h / 286
            val rowGap = 7.1f * sy
            val portraitPhone = w > 0 && w < 600 && h > w * 0.5f && h < w * 1.05f
            var bayHeight = 56 * sy
            var first = 76.65f * sy
            var badgeInGap = true
            if (portraitPhone && 51 * sy < 51) {
                // Keep the bottom row's face bottom and total bed height fixed. Spend the
                // bay-to-row gap first, then bay height down to the 85% ball-scale limit.
                val bottomSpace = (76.65f + 4 * 51) * sy
                val targetFirst = bottomSpace - 4 * 51
                val minBayHeight = 0.85f * min(sy, sx) * 56
                val minGap = 3.5f * sy
                val minBadgeGap = 12.2f * sy
                badgeInGap = false
                if (targetFirst >= bayHeight + minBadgeGap) {
                    first = targetFirst
                    badgeInGap = true
                } else if (targetFirst >= bayHeight + minGap) {
                    first = targetFirst
                } else {
                    bayHeight = max(minBayHeight, targetFirst - minGap)
                    first = bayHeight + minGap
                }
            }
            bay = LayoutRect(11 * sx, 0f, 368 * sx, bayHeight)
            val bottomSpace = (76.65f + 4 * 51) * sy
            val pitch = if (first != 76.65f * sy) (bottomSpace - first) / 4 else 51 * sy
            usesVerticalBands = abs(bayHeight - 56 * sy) > 0.0001f || abs(first - 76.65f * sy) > 0.0001f
            showsBadge = badgeInGap
            val column = 362.7f * sx / 9.88f
            val gap = column * 0.12f
            val left = (w - 10 * column) / 2
            val weights = listOf(
                List(10) { 1f },
                List(9) { 1f },
                listOf(1.5f) + List(7) { 1f } + 1.5f,
                // Without a side key its width goes to the space bar.
                listOf(1.4f, if (showsSideKey) 1.1f else 0f, 1.0f, if (showsSideKey) 3.5f else 4.6f, 1.0f, 2.0f),
            )
            // Indexed by slot; the bottom row is not in slot order.
            val faces = MutableList(slotCount) { LayoutRect.zero }
            val bands = ArrayList<LayoutRect>()
            weights.forEachIndexed { r, widths ->
                var x = left + if (r == 1) column / 2 else 0f
                val y = first + r * pitch
                val edge = max(0f, left - column / 2)
                bands.add(LayoutRect(edge, y - rowGap / 2, w - edge * 2, pitch))
                widths.forEachIndexed { i, width ->
                    // An absent key keeps its slot, for live touches and page changes.
                    if (width > 0) faces[slotRanges[r][i]] = LayoutRect(x + gap / 2, y, width * column - gap, pitch - rowGap)
                    x += width * column
                }
            }
            keys = faces
            rows = bands
            fullHeight = h
            columnPitch = column
            this.rowGap = rowGap
        }

        private fun hitBand(row: Int): LayoutRect {
            val band = rows[row]
            if (row == 0) return LayoutRect(band.minX, bay.maxY, band.width, band.maxY - bay.maxY)
            if (row == rows.size - 1) return LayoutRect(band.minX, band.minY, band.width, fullHeight - band.minY)
            return band
        }

        fun hit(point: LayoutPoint): Int? {
            val row = (rows.indices).firstOrNull { hitBand(it).contains(point) } ?: return null
            return slotRanges[row].filter { !keys[it].isEmpty }
                .minByOrNull { abs(keys[it].midX - point.x) - keys[it].width / 2 }
        }

        /** 手指按住后越过原键命中格边界 8 dp 以内仍算原键。 */
        fun holds(slot: Int, point: LayoutPoint): Boolean {
            if (slot !in keys.indices || keys[slot].isEmpty) return false
            val row = slotRanges.indexOfFirst { slot in it }.takeIf { it >= 0 } ?: return false
            val face = keys[slot]
            var cell = LayoutRect(
                face.minX - columnPitch * 0.12f / 2, face.minY - rowGap / 2,
                face.width + columnPitch * 0.12f, face.height + rowGap,
            )
            if (row == 0) {
                cell = LayoutRect(cell.minX, bay.maxY, cell.width, cell.maxY - bay.maxY)
            } else if (row == slotRanges.lastIndex) {
                cell = LayoutRect(cell.minX, cell.minY, cell.width, fullHeight - cell.minY)
            }
            return LayoutRect(cell.minX - 8, cell.minY - 8, cell.width + 16, cell.height + 16).contains(point)
        }

        /**
         * Local position in the rail housing. Both end bearings and both sliding
         * brackets must clear the sphere even on a narrow split view.
         */
        fun carriage(at: Float): LayoutRect {
            val d = 56 * carrierScale
            val margin = 58 * carrierScale
            val x = margin + (bay.width - 2 * margin) * min(1f, max(0f, at))
            return LayoutRect(x - d, bay.height - d, 2 * d, d)
        }

        // Keep the saddle seated on the lower rail without stretching the sphere.
        private val carrierScale: Float get() = min(bay.height / 56, bay.width / 368)

        val elementFrame: LayoutRect
            get() {
                val unit = carrierScale
                val side = 22.93f * 1.095f * 0.92f * cameraSpan * unit
                return LayoutRect(56 * unit - side / 2, 29.94f * unit - side / 2, side, side)
            }

        companion object {
            const val globe = 29
            const val space = 30
            const val comma = 32
            const val period = 33
            const val slotCount = 34
            const val cameraSpan = 2.24f
            /** The slots of each row, left to right. */
            val slotRanges: List<List<Int>> = listOf(
                (0 until 10).toList(), (10 until 19).toList(), (19 until 28).toList(), listOf(28, globe, comma, space, period, 31),
            )
        }
    }

    companion object {
        operator fun invoke(size: LayoutSize, clearance: Float): SelectricLayout {
            val w = max(0f, size.width)
            val h = max(0f, size.height)
            val safe = min(max(0f, clearance), h * 0.32f)
            val usable = h - safe
            val barHeight = usable * 38 / 324
            return SelectricLayout(
                casting = LayoutRect(0f, 0f, w, usable * 420 / 324),
                bar = LayoutRect(0f, 0f, w, barHeight),
                bed = LayoutRect(0f, barHeight, w, usable - barHeight),
            )
        }

        /**
         * R20: the preview plate above a pressed key, in container points. [face] is the key
         * face, [barBottom] the lower edge of the candidate bar. Short of room, first the gap
         * goes, then height down to 32, then the plate covers the top of its own key.
         */
        fun keyPreviewFrame(face: LayoutRect, containerWidth: Float, barBottom: Float): LayoutRect {
            val width = max(1.3f * face.width, 40f)
            val room = face.minY - barBottom
            val height = min(min(52f, 1.15f * face.height), max(32f, room))
            val gap = min(4f, max(0f, room - height))
            val x = min(max(face.midX - width / 2, 3f), containerWidth - 3 - width)
            return LayoutRect(x, max(barBottom, face.minY - gap - height), width, height)
        }

        /** Coordinates are measured from the 390 × 324 pt Low cradle camera. */
        fun phoneHeight(width: Float, screenHeight: Float): Float = min(width * 324 / 390, screenHeight * 0.42f)
    }
}

/**
 * Centers of the raised dies on the Blender shell. The third keyboard row contains two
 * controls, which do not occupy cells on the ball.
 */
class SelectricCharacterMap private constructor(val row: Int, val column: Int, val glyph: String) {
    val slot: Int get() = row * columns + column
    val yaw: Float get() = (0.5f - (column + 0.5f) / columns) * 2 * PI.toFloat()
    val tilt: Float get() = atan(0.975f * tan(latitudes[row] * PI.toFloat() / 180))

    companion object {
        /** Same ordering as the vertex slots written by Typeball/mobile.py. */
        const val columns = 14

        // Centre latitudes of the three engraved bands on the slightly flattened shell.
        private val latitudes = floatArrayOf(29.5815625f, -7.0625f, -43.7065625f)

        // Physical bands in Keyboard.blend. Alternate wheels use the same detents.
        private val bands = listOf("1234RETYZUQW56", "7890FGHIJPOX&+", "?!#@VALKMNBCDS")
            .map { band -> band.map { it.toString() } }

        fun rows(page: KeyboardPage): List<List<String>> =
            KeyboardLayout.rows(page).take(3).map { row -> row.filter { it.id.length == 1 }.map { it.label } }

        private val pages = KeyboardPage.entries.associateWith { rows(it) }

        internal fun wheelRows(page: KeyboardPage): List<List<String>> {
            if (page == KeyboardPage.LETTERS) return bands
            val keys = rows(page).flatten()
            val mapping = rows(KeyboardPage.LETTERS).flatten().zip(keys).toMap()
            return bands.map { band -> band.mapIndexed { index, letter -> mapping[letter] ?: keys[index] } }
        }

        fun initialGlyph(page: KeyboardPage): String = when (page) {
            KeyboardPage.LETTERS -> "T"
            KeyboardPage.NUMBERS -> "5"
            KeyboardPage.SYMBOLS -> "#"
        }

        operator fun invoke(key: String, page: KeyboardPage): SelectricCharacterMap? {
            if (key.graphemeCount() != 1) return null
            val symbol = key.uppercase()
            pages.getValue(page).forEachIndexed { r, letters ->
                val c = letters.indexOf(symbol)
                if (c >= 0) {
                    val letter = pages.getValue(KeyboardPage.LETTERS)[r].getOrNull(c) ?: return null
                    val band = bands.indexOfFirst { letter in it }
                    if (band < 0) return null
                    return SelectricCharacterMap(band, bands[band].indexOf(letter), symbol)
                }
            }
            return null
        }
    }
}

/**
 * Only the latest printable key carries ink, and keeps it. Switching wheels hides that selection until
 * its wheel returns or a different character is struck.
 */
class SelectricInk {
    private var last: Pair<KeyboardPage, SelectricCharacterMap>? = null

    fun select(key: String, page: KeyboardPage): SelectricCharacterMap? {
        val cell = SelectricCharacterMap(key, page) ?: return null
        last = page to cell
        return cell
    }

    /** Use the editor's result. Never guess a character when context is withheld. */
    fun restore(before: String?, page: KeyboardPage): SelectricCharacterMap? {
        last = null
        val character = before?.lastGrapheme() ?: return null
        select(character, page)?.let { return it }
        for (other in KeyboardPage.entries) {
            if (other != page && select(character, other) != null) break
        }
        return null
    }

    fun cell(page: KeyboardPage): SelectricCharacterMap? = last?.takeIf { it.first == page }?.second
}

enum class SelectricSound(val gain: Float) {
    INDEX(0.23f), TURN(0.32f), RIBBON(0.09f), IMPACT(0.87f), SPRING(0.26f), FEED(0.20f), REVERSE(0.72f), PLATEN(0.48f);

    val sample: String get() = "mech-" + name.lowercase()

    companion object {
        fun rotation(yaw: Float, tilt: Float): SelectricSound? {
            val travel = max(abs(yaw), abs(tilt))
            if (travel < 0.05f) return null
            return if (travel < 1.1f) INDEX else TURN
        }
    }
}

/**
 * Sample the same timeline as the renderer. A dropped frame may cross more than one
 * detent. Keep only the most important audible event in that frame.
 */
class SelectricStrikeCues {
    private var previous = Double.NEGATIVE_INFINITY

    fun advance(to: Double): SelectricSound? {
        if (to <= previous) return null
        val since = previous
        previous = to
        if (to >= 0.14) return null
        if (since < SelectricMotion.contact && to >= SelectricMotion.contact) return SelectricSound.IMPACT
        if (since < SelectricMotion.rebound && to >= SelectricMotion.rebound) return SelectricSound.SPRING
        if (since < 0 && to >= 0) return SelectricSound.RIBBON
        return null
    }
}

/** Motion in normalized travel units; times in seconds. */
object SelectricMotion {
    const val contact = 0.044
    const val rebound = 0.096
    /** The escapement releases as the ribbon clears the platen. */
    const val escapement = 0.064

    fun ease(t: Double): Double {
        val u = min(1.0, max(0.0, t))
        return u * u * (3 - 2 * u)
    }

    fun release(t: Double): Double = when {
        t <= 0.12 -> 1.0
        t < 0.68 -> 1 - 1.065 * ease((t - 0.12) / 0.56)
        else -> -0.065 * (1 - ease((t - 0.68) / 0.32))
    }

    fun carriage(t: Double): Double =
        if (t < 0.76) 1.018 * ease(t / 0.76) else 1 + 0.018 * (1 - ease((t - 0.76) / 0.24))

    /** Detents sampled from the Blender score, compressed for live input. */
    fun turn(t: Double): Double =
        if (t < 0.8) 1.016 * ease(t / 0.8) else 1 + 0.016 * (1 - ease((t - 0.8) / 0.2))

    fun ribbon(elapsed: Double): Double = when {
        elapsed < 0.030 -> ease(elapsed / 0.030)
        elapsed < escapement -> 1.0
        else -> 1 - ease((elapsed - escapement) / 0.065)
    }

    /** R23: black from contact on. */
    fun ink(elapsed: Double): Double = ease((elapsed - 0.025) / (contact - 0.025))

    fun strike(elapsed: Double): Double = when {
        elapsed < contact -> ease(elapsed / contact)
        elapsed < rebound -> 1 - 1.125 * ease((elapsed - contact) / (rebound - contact))
        elapsed < 0.140 -> -0.125 + 0.155 * ease((elapsed - rebound) / (0.140 - rebound))
        else -> 0.03 * (1 - ease((elapsed - 0.140) / 0.034))
    }
}
