package com.clothpath.typeball.core

import kotlin.math.floor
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
data class SelectricLayout(
    val casting: LayoutRect, val bar: LayoutRect, val bed: LayoutRect,
    val landscapeCompact: Boolean = false,
) {
    /**
     * R49 上屏用的版式。横屏时顶缝下面一排左候选右机芯：[bar] 到那一排的下沿，[bed]（键区与机芯）
     * 从顶缝起。其他版式原样（与 iOS 共享向量一致的仍是 invoke 的结果）。
     */
    fun displayed(): SelectricLayout {
        if (!landscapeCompact) return this
        val usable = bed.maxY
        val gap = Keybed.landscapeGap
        return copy(
            bar = bar.copy(height = gap + Keybed.landscapeRow(usable)),
            bed = bed.copy(y = gap, height = usable - gap),
        )
    }

    class Keybed(
        size: LayoutSize, showsSideKey: Boolean = true, secondRowTen: Boolean = false,
        val compactLandscape: Boolean = false, trimPortraitBay: Boolean = false,
        val nineKey: Boolean = false,
    ) {
        val bay: LayoutRect
        /** R49 横屏与机芯同排的候选条凹槽；其他版式为空。 */
        val candidateSlot: LayoutRect
        val keys: List<LayoutRect>
        val rows: List<LayoutRect>
        /** 每个视觉行的槽号，行内按视觉从左到右。 */
        val slotRanges: List<List<Int>>
        /** The housing is drawn in bands because the bay, first row or second row moved (R18, 槽 34). */
        val usesVerticalBands: Boolean
        val secondRowTen: Boolean = secondRowTen
        /** R50 竖屏手机：机芯开口裁矮，球不缩小，上下缘被外壳挡住。 */
        val trimmed: Boolean
        /** R69 九宫格的左列（读法 / 标点），键区坐标，前三行那么高；其他版式为空。 */
        val strip: LayoutRect
        /** R69.3: 左列一屏几个帽、帽间缝、帽高；步距 = [stripItem] + [stripGap]。其他版式为 0。 */
        val stripCount: Int
        val stripGap: Float
        val stripItem: Float
        /** 侧键（地球 / 中英）所在的槽；九宫格里是 [nineKeyGlobe]。 */
        val sideKeySlot: Int = if (nineKey) nineKeyGlobe else globe
        private val carrierScale: Float
        private val fullHeight: Float
        private val columnPitch: Float
        private val rowGap: Float
        /** R61 `TYPEBALL` 小牌（键床坐标），在开口与首行正中；横屏或缝不足 12.2·sy 时没有。只是装饰。 */
        val nameplate: LayoutRect?

        init {
            val w = max(0f, size.width)
            val h = max(0f, size.height)
            val sx = w / 390
            val sy = h / 286
            var rowGap = 9f * sy
            val portraitPhone = w > 0 && w < 600 && h > w * 0.5f && h < w * 1.05f && !compactLandscape
            var bayHeight = 56 * sy
            // R61：裁矮后首行 63、行距 54.5；裁前首行低 8、行距 52.5，末行位置相同。
            var first = 71 * sy
            val bottomSpace = (71 + 4 * 52.5f) * sy
            var scaleX = sx
            if (compactLandscape) {
                // Phone landscape: capped horizontal scale so keys and rail stay proportionate.
                scaleX = min(sx, 1.992f)
                bayHeight = landscapeRow(h + landscapeGap)
                first = bayHeight + landscapeGap
            } else if (portraitPhone && sy < 1) {
                // Keep the bottom row's face bottom and total bed height fixed. Spend the
                // bay-to-row gap first, then bay height down to the 85% ball-scale limit.
                val targetFirst = min(71 * sy, bottomSpace - 4 * 51)
                val minBayHeight = 0.85f * min(sy, sx) * 56
                val minGap = 3.5f * sy
                if (targetFirst >= bayHeight + minGap) {
                    first = targetFirst
                } else {
                    bayHeight = max(minBayHeight, targetFirst - minGap)
                    first = bayHeight + minGap
                }
            }
            // The carrier keeps the untrimmed scale; the height saved goes to the four key rows.
            trimmed = trimPortraitBay && portraitPhone
            val carrierBayHeight = bayHeight
            if (trimmed) {
                bayHeight *= trimmedBay
                first -= carrierBayHeight - bayHeight
            }
            val column = 362.7f * scaleX / 9.88f
            val gap = column * 0.12f
            val left = (w - 10 * column) / 2
            // R64 横屏：候选条与机芯各占一半（Q 左缘到 P 右缘，中间 6）；球大小仍由高决定，字车走得更远。
            val bayWidth = if (compactLandscape) max(0f, (10 * column - gap - 6f) / 2) else 368 * scaleX
            val bayX = if (compactLandscape) left + 10 * column - gap / 2 - bayWidth else (w - bayWidth) / 2
            bay = LayoutRect(bayX, 0f, bayWidth, bayHeight)
            // Keep the saddle seated on the lower rail without stretching the sphere.
            carrierScale = min(carrierBayHeight / 56, bayWidth / 368)
            candidateSlot = if (!compactLandscape) LayoutRect.zero else
                LayoutRect(left + gap / 2, 0f, bayWidth, bayHeight)
            var pitch = (bottomSpace - first) / 4
            if (compactLandscape) {
                pitch = (h - first) / 4
                rowGap = min(3.5f, pitch * 0.1f)
            }
            usesVerticalBands = secondRowTen || abs(bayHeight - 56 * sy) > 0.0001f || abs(first - 71 * sy) > 0.0001f
            // 底行视觉顺序：换页、逗号、地球、空格、句号、回车；槽 34 排在第二排第十个位置。
            // R69 九宫格：每行的槽号就是视觉顺序，左列不占槽。
            val slotRanges = if (nineKey) {
                listOf((0 until 4).toList(), (4 until 8).toList(), (8 until 12).toList(), (12 until 17).toList())
            } else {
                listOf(
                    (0 until 10).toList(),
                    if (secondRowTen) (10 until 19).toList() + tenthKey else (10 until 19).toList(),
                    (19 until 28).toList(),
                    listOf(28, comma, globe, space, period, 31),
                )
            }
            this.slotRanges = slotRanges
            val weights = if (nineKey) {
                // 两侧窄（左列、退格 / 重输 / 0），字母键宽；没有侧键时空格吃掉它的宽度。
                List(3) { listOf(2.2f, 2.2f, 2.2f, 1.7f) } + listOf(
                    listOf(1.7f, 1.7f, if (showsSideKey) 3.2f else 4.9f, if (showsSideKey) 1.7f else 0f, 1.7f),
                )
            } else {
                listOf(
                    List(10) { 1f },
                    if (secondRowTen) List(10) { 1f } else List(9) { 1f },
                    listOf(1.5f) + List(7) { 1f } + 1.5f,
                    // Without a side key its width goes to the space bar.
                    listOf(
                        1.4f, 1.0f, if (showsSideKey) 1.0f else 0f,
                        if (showsSideKey) 3.9f else 4.9f, 1.0f, 1.7f,
                    ),
                )
            }
            val faces = MutableList(slotCount) { LayoutRect.zero }
            val bands = ArrayList<LayoutRect>()
            weights.forEachIndexed { r, widths ->
                var x = left + if (nineKey) {
                    if (r < 3) 1.7f * column else 0f // 前三行让出左列
                } else if (r == 1 && !secondRowTen) {
                    column / 2
                } else {
                    0f
                }
                val y = first + r * pitch
                val edge = max(0f, left - column / 2)
                bands.add(LayoutRect(edge, y - rowGap / 2, w - edge * 2, pitch))
                widths.forEachIndexed { i, width ->
                    // An absent key keeps its slot, for live touches and page changes.
                    if (width > 0) faces[slotRanges[r][i]] = LayoutRect(x + gap / 2, y, width * column - gap, pitch - rowGap)
                    x += width * column
                }
            }
            val plate = min(w / 390, sy)
            val plateWidth = 152f / 3 * plate
            val plateHeight = 29f / 3 * plate
            nameplate = if (compactLandscape || first - bayHeight < 12.2f * sy - 0.001f) null else
                LayoutRect((w - plateWidth) / 2, (bayHeight + first - plateHeight) / 2, plateWidth, plateHeight)
            keys = faces
            rows = bands
            // R69：左列占第一列的前三行，内缩与键面相同。
            strip = if (nineKey) LayoutRect(left + gap / 2, first, 1.7f * column - gap, 3 * pitch - rowGap) else LayoutRect.zero
            // Landscape: one cap per key row. Portrait: as many as stay 33 high, the keys' gap between them.
            stripCount = if (!nineKey) 0 else if (compactLandscape) 3 else floor(strip.height / 33f).toInt().coerceIn(1, 4)
            stripGap = if (!nineKey) 0f else if (compactLandscape) rowGap else gap
            stripItem = if (!nineKey) 0f else (strip.height - (stripCount - 1) * stripGap) / stripCount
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
            val slots = slotRanges[row]
            // R69.11：九宫格左列占前三行；它与首列键之间的缝归最近的一侧。
            if (nineKey && row < rows.lastIndex && point.x < (strip.maxX + keys[slots.first()].minX) / 2) return null
            return slots.filter { !keys[it].isEmpty }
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
         * Local position in the rail housing. The travel ends where the glass pane meets
         * the bay; the carriage art beyond it is transparent.
         */
        fun carriage(at: Float): LayoutRect {
            val d = 56 * carrierScale
            val margin = paneHalfWidth * carrierScale
            val x = margin + (bay.width - 2 * margin) * min(1f, max(0f, at))
            // Trimmed, the ball centre (29.94 units down the carriage) sits mid-opening.
            val y = if (trimmed) bay.height / 2 - 29.94f * carrierScale else bay.height - d
            return LayoutRect(x - d, y, 2 * d, d)
        }

        /** The glass pane that rides the carriage, in the same coordinates. */
        fun pane(at: Float): LayoutRect {
            val half = paneHalfWidth * carrierScale
            return LayoutRect(carriage(at).midX - half, 0f, 2 * half, bay.height)
        }

        val elementFrame: LayoutRect
            get() {
                val unit = carrierScale
                val side = elementRadius * cameraSpan * unit
                return LayoutRect(56 * unit - side / 2, 29.94f * unit - side / 2, side, side)
            }

        companion object {
            /** R49 横屏：顶缝、候选条与机芯那一排到首行键帽的缝（dp）。 */
            const val landscapeGap = 4f

            /** R49 横屏那一排的高：可用高 190 dp 时 40，更矮时按比例缩。 */
            fun landscapeRow(usable: Float): Float = 40 * min(1f, usable / 190)

            /** R50 竖屏手机开口高占原高的比例。 */
            const val trimmedBay = 48f / 56

            /** Keep the shared artwork geometry for exports. Phone views can use the compact housing. */
            fun forDisplay(
                size: LayoutSize, showsSideKey: Boolean = true, secondRowTen: Boolean = false,
                compactLandscape: Boolean = size.width > size.height * 2.2f && size.height < 195f,
                nineKey: Boolean = false,
            ) = Keybed(size, showsSideKey, secondRowTen, compactLandscape, trimPortraitBay = true, nineKey = nineKey)

            const val globe = 29
            /** R69：九宫格里换键盘键所在的槽。 */
            const val nineKeyGlobe = 15
            const val space = 30
            const val comma = 32
            const val period = 33
            const val tenthKey = 34
            const val slotCount = 35
            const val elementRadius = 22.93f * 1.095f * 0.92f
            const val cameraSpan = 2.24f
            /** In carrier units (a 56th of the carriage height). */
            const val paneHalfWidth = 41
        }
    }

    companion object {
        operator fun invoke(size: LayoutSize, clearance: Float): SelectricLayout {
            val w = max(0f, size.width)
            val h = max(0f, size.height)
            val safe = min(max(0f, clearance), h * 0.32f)
            val usable = h - safe
            val landscapeCompact = w > usable * 2f && usable < 215f
            val barHeight = usable * 38 / 324
            return SelectricLayout(
                casting = LayoutRect(0f, 0f, w, usable * 420 / 324),
                bar = LayoutRect(0f, 0f, w, barHeight),
                bed = LayoutRect(0f, barHeight, w, usable - barHeight),
                landscapeCompact = landscapeCompact,
            )
        }

        const val previewWidth = 44f
        const val previewHeight = 50f

        /**
         * R57: the preview plate above a pressed key, in container points, placed once at
         * finger-down and never over the candidate bar, which ends at [barBottom]. [pane] is
         * the glass at the carriage's destination; a plate that would cover it moves beside
         * it once, to the nearer side or else the other.
         */
        fun keyPreviewFrame(face: LayoutRect, containerWidth: Float, barBottom: Float, pane: LayoutRect? = null): LayoutRect {
            val right = containerWidth - 3 - previewWidth
            var x = min(max(face.midX - previewWidth / 2, 3f), right)
            val y = max(barBottom, face.minY - previewHeight - 3)
            if (pane != null && x < pane.maxX && x + previewWidth > pane.minX && y < pane.maxY && y + previewHeight > pane.minY) {
                val before = pane.minX - previewWidth
                val sides = listOf(before, pane.maxX)
                val nearer = if (x + previewWidth / 2 < pane.midX) sides else sides.reversed()
                x = nearer.firstOrNull { it in 3f..right } ?: x
            }
            return LayoutRect(x, y, previewWidth, previewHeight)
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

        /** 全角标点折成球上的字模后再查。 */
        fun foldPunctuation(char: Char): Char = when (char) {
            '，' -> ','; '。' -> '.'; '：' -> ':'; '；' -> ';'; '！' -> '!'; '？' -> '?'
            '（' -> '('; '）' -> ')'; '［' -> '['; '］' -> ']'
            '《' -> '<'; '》' -> '>'; '【' -> '['; '】' -> ']'
            '…' -> '.'; '—' -> '-'
            else -> char
        }

        operator fun invoke(key: String, wheel: TypeWheel): SelectricCharacterMap? {
            if (key.graphemeCount() != 1) return null
            val symbol = foldPunctuation(key[0]).toString()
            wheel.bands.forEachIndexed { r, band ->
                val c = band.indexOf(symbol)
                if (c >= 0) return SelectricCharacterMap(r, c, symbol)
            }
            return null
        }
    }
}

/** Only the latest printable key on each wheel carries ink. */
class SelectricInk {
    private var last: Pair<TypeWheel, SelectricCharacterMap>? = null
    private var grey = false

    /** 按键 id 是小写字母；letters 球上敲对应的大写字模。 */
    fun find(key: String, wheel: TypeWheel): SelectricCharacterMap? {
        val lookup = if (wheel == TypeWheel.LETTERS && key.length == 1 && key[0] in 'a'..'z') key.uppercase() else key
        return SelectricCharacterMap(lookup, wheel)
    }

    fun select(key: String, wheel: TypeWheel): SelectricCharacterMap? {
        val cell = find(key, wheel) ?: return null
        last = wheel to cell
        grey = false
        return cell
    }

    /** 按正文原样精确匹配当前球，不折大小写。 */
    fun restore(before: String?, wheel: TypeWheel): SelectricCharacterMap? {
        last = null
        val character = before?.lastGrapheme() ?: return null
        val cell = SelectricCharacterMap(character, wheel) ?: return null
        last = wheel to cell
        grey = false
        return cell
    }

    /**
     * R49 光标前最后一个可见字符在当前球上的字模；R62.6 后面还有空白就不点亮。没有就换大小写再找，汉字按 [initial] 给的
     * 拼音首字母找。都没有则清墨（球停归位），不为它换球。
     */
    fun point(before: String?, wheel: TypeWheel, initial: (Int) -> Char?): SelectricCharacterMap? {
        last = null
        val visible = before?.trimEnd()
        if (visible.isNullOrEmpty()) return null
        val point = visible.codePointBefore(visible.length)
        fun find(text: String) = SelectricCharacterMap(text, wheel)
            ?: SelectricCharacterMap(if (text == text.uppercase()) text.lowercase() else text.uppercase(), wheel)
        val cell = find(String(Character.toChars(point))) ?: initial(point)?.let { find(it.toString()) } ?: return null
        last = wheel to cell
        grey = visible.length < before.length
        return cell
    }

    fun cell(wheel: TypeWheel): SelectricCharacterMap? = last?.takeIf { it.first == wheel }?.second

    /** 选中的字要不要上墨。 */
    fun lit(wheel: TypeWheel): Boolean = cell(wheel) != null && !grey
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
        if (to >= SelectricMotion.clear) return null
        if (since < SelectricMotion.contact && to >= SelectricMotion.contact) return SelectricSound.IMPACT
        if (since < SelectricMotion.rebound && to >= SelectricMotion.rebound) return SelectricSound.SPRING
        if (since < 0 && to >= 0) return SelectricSound.RIBBON
        return null
    }
}

/** Motion in normalized travel units; times in seconds. */
object SelectricMotion {
    const val contact = 0.020
    const val rebound = 0.072
    /** The ribbon is off the platen and the rebound is over. */
    const val clear = 0.116
    const val end = 0.150
    /** The escapement releases as the ribbon clears the platen. */
    const val escapement = 0.040

    /** R58: the two balls pass end to end, this many ball radii apart. */
    const val exchangeDuration = 0.24
    const val exchangeSpacing = 2.16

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
        elapsed < 0.016 -> ease(elapsed / 0.016)
        elapsed < escapement -> 1.0
        else -> 1 - ease((elapsed - escapement) / 0.065)
    }

    /** R23: fully inked from contact on. */
    fun ink(elapsed: Double): Double = ease((elapsed - 0.008) / (contact - 0.008))

    fun strike(elapsed: Double): Double = when {
        elapsed < contact -> ease(elapsed / contact)
        elapsed < rebound -> 1 - 1.125 * ease((elapsed - contact) / (rebound - contact))
        elapsed < clear -> -0.125 + 0.155 * ease((elapsed - rebound) / (clear - rebound))
        else -> 0.03 * (1 - ease((elapsed - clear) / (end - clear)))
    }

    /** R55: seconds for a turn through [angle] radians, the shortest way. */
    fun turnDuration(angle: Double): Double = 0.040 + 0.030 * min(1.0, angle / PI)

    /** d[turn]/dt. */
    fun turnRate(t: Double): Double {
        if (t <= 0 || t >= 1) return 0.0
        if (t < 0.8) return 1.016 * 6 * (t / 0.8) * (1 - t / 0.8) / 0.8
        val y = (t - 0.8) / 0.2
        return -0.016 * 6 * y * (1 - y) / 0.2
    }

    /**
     * R55: one axis of a turn that may have interrupted another. [carry] is the angular
     * velocity at the interruption times the new duration, limited to 1 radian.
     */
    fun carriedTurn(from: Double, to: Double, carry: Double, t: Double): Double =
        from + (to - from) * turn(t) + carry.coerceIn(-1.0, 1.0) * t * (1 - t) * (1 - t)

    fun carriedTurnRate(from: Double, to: Double, carry: Double, t: Double): Double =
        (to - from) * turnRate(t) + carry.coerceIn(-1.0, 1.0) * (1 - t) * (1 - 3 * t)

    /** R58: how far the pair of balls has moved, in units of their spacing. */
    fun exchange(u: Double): Double =
        if (u < 0.82) 1.03 * ease(u / 0.82) else 1 + 0.03 * (1 - ease((u - 0.82) / 0.18))
}
