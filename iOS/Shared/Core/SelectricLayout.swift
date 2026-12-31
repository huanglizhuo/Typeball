import Foundation
import CoreGraphics

/// What occupies the bottom-row socket beside the space bar.
enum SelectricSideKey: Equatable {
    case globe, language, hidden

    /// 只有一个地球键（R26）：能切换语言就是中/英键（长按换输入法），不能才是系统地球键。
    init(showsGlobe: Bool, showsLanguageKey: Bool) {
        self = showsLanguageKey ? .language : showsGlobe ? .globe : .hidden
    }
}

/// Geometry is in points. The keyboard host owns the height, including any
/// reserved home-indicator area. Only the lengths of the rails and key faces vary.
struct SelectricLayout: Equatable {
    // The 420 pt camera pass includes 96 pt of extra enamel past the last row.
    // Clip that surplus to the host. Clearance moves no keys within the plate.
    let casting: CGRect
    let bar: CGRect
    let bed: CGRect
    let landscapeCompact: Bool

    init(casting: CGRect, bar: CGRect, bed: CGRect, landscapeCompact: Bool = false) {
        self.casting = casting
        self.bar = bar
        self.bed = bed
        self.landscapeCompact = landscapeCompact
    }

    /// R49 上屏用的版式。横屏时顶缝下面一排左候选右机芯：bar 到那一排的下沿，bed 从顶缝起。
    /// 其他版式原样（与共享向量一致的仍是 init(size:clearance:) 的结果）。
    func displayed() -> SelectricLayout {
        guard landscapeCompact else { return self }
        let usable = bed.maxY
        let gap = Keybed.landscapeGap
        return SelectricLayout(
            casting: casting,
            bar: CGRect(x: bar.minX, y: bar.minY, width: bar.width, height: gap + Keybed.landscapeRow(usable)),
            bed: CGRect(x: bed.minX, y: gap, width: bed.width, height: usable - gap),
            landscapeCompact: true
        )
    }
    // Coordinates are measured from the 390 × 324 pt Low cradle camera.
    static func phoneHeight(width: CGFloat, screenHeight: CGFloat) -> CGFloat {
        min(width * 324 / 390, screenHeight * 0.42)
    }

    /// R20 按键预览板的位置。`key` 与结果同一坐标系，x 从容器左缘量起；
    /// `barBottom` 是候选栏下沿，板的顶不越过它。
    /// 放不下时依次：4 pt 间距收到 0；高度缩小（不低于 32）；再不行就盖住本键上部。
    /// R29：手指越过 ⌫ 左沿容差线（键左沿再往左 8 pt）多少，选中几个词。没越过是 0。
    static func wordDeleteCount(past distance: CGFloat) -> Int {
        distance > 0 ? 1 + Int(distance / 24) : 0
    }

    static func keyPreviewFrame(key: CGRect, containerWidth: CGFloat, barBottom: CGFloat) -> CGRect {
        let width = max(1.3 * key.width, 40)
        var height = min(52, 1.15 * key.height)
        let x = min(max(key.midX - width / 2, 3), containerWidth - 3 - width)
        let room = key.minY - barBottom
        if height + 4 <= room { return CGRect(x: x, y: key.minY - 4 - height, width: width, height: height) }
        height = min(height, max(32, room))
        return CGRect(x: x, y: barBottom, width: width, height: height)
    }

    /// 预览尽量留在原键上方；镜筒挡在下方时先压到镜筒下沿，空间不够再挪到较合适的侧面。
    static func avoidLoupe(plate: CGRect, key: CGRect, loupe: CGRect, containerWidth: CGFloat) -> CGRect {
        if plate.minY >= loupe.maxY || plate.maxX <= loupe.minX || plate.minX >= loupe.maxX { return plate }
        let room = key.minY - 1 - loupe.maxY
        if room >= 22 {
            return CGRect(x: plate.minX, y: loupe.maxY, width: plate.width, height: min(room, plate.height))
        }
        let before = loupe.minX - plate.width
        let after = loupe.maxX
        let useLeft = before >= 3 && (plate.midX < loupe.midX || after + plate.width > containerWidth - 3)
        return CGRect(x: useLeft ? before : after, y: plate.minY, width: plate.width, height: plate.height)
    }

    init(size: CGSize, clearance: CGFloat) {
        let w = max(0, size.width), h = max(0, size.height)
        let safe = min(max(0, clearance), h * 0.32)
        let usable = h - safe
        landscapeCompact = w > usable * 2 && usable < 215
        casting = CGRect(x: 0, y: 0, width: w, height: usable * 420 / 324)
        let barHeight = usable * 38 / 324
        bar = CGRect(x: 0, y: 0, width: w, height: barHeight)
        bed = CGRect(x: 0, y: barHeight, width: w, height: usable - barHeight)
    }

    struct Keybed: Equatable {
        let bay: CGRect
        /// R49 横屏与机芯同排的候选条凹槽；其他版式为空。
        let candidateSlot: CGRect
        let keys: [CGRect]
        let rows: [CGRect]

        static let globe = 29
        static let space = 30
        static let comma = 32
        static let period = 33
        static let extraRow1Key = 34
        static let slotCount = 35
        /// R49 横屏：顶缝、候选条与机芯那一排到首行键帽的缝（pt）。
        static let landscapeGap: CGFloat = 4
        /// R49 横屏那一排的高：可用高 190 pt 时 40，更矮时按比例缩。
        static func landscapeRow(_ usable: CGFloat) -> CGFloat { 40 * min(1, usable / 190) }
        /// R50 竖屏手机开口高占原高的比例。
        static let trimmedBay: CGFloat = 40.0 / 56.0
        /// In carrier units (a 56th of the carriage height).
        static let paneHalfWidth: CGFloat = 41

        let slotRanges: [[Int]]
        let secondRowCount: Int
        let compactLandscape: Bool
        /// R50 竖屏手机：机芯开口裁矮，球不缩小，上下缘被外壳挡住。
        let trimmed: Bool
        private let carrierScale: CGFloat
        private let fullHeight: CGFloat
        private let columnPitch: CGFloat
        private let rowGap: CGFloat
        let usesVerticalBands: Bool
        let showsBadge: Bool
        let badge: CGRect

        /// Keep the shared artwork geometry for exports. Phone views can use the compact housing.
        static func forDisplay(size: CGSize, sideKey: SelectricSideKey = .globe, secondRowCount: Int = 9,
                               compactLandscape: Bool? = nil) -> Keybed {
            let compact = compactLandscape ?? (size.width > size.height * 2.2 && size.height < 195)
            return Keybed(size: size, sideKey: sideKey, secondRowCount: secondRowCount,
                          compactLandscape: compact, trimPortraitBay: true)
        }

        /// 四排各自的槽号，按视觉从左到右排（槽 34 在第二排最右；底行视觉顺序为换页、逗号、地球、空格、句号、回车）。
        static func slotRanges(secondRowCount: Int = 9) -> [[Int]] {
            [
                Array(0..<10),
                secondRowCount == 10 ? Array(10..<19) + [extraRow1Key] : Array(10..<19),
                Array(19..<28),
                [28, comma, globe, space, period, 31],
            ]
        }

        static func secondRowCount(for rows: [KeyRow]) -> Int { rows.last?.count == 7 ? 10 : 9 }

        init(size: CGSize, sideKey: SelectricSideKey = .globe, secondRowCount: Int = 9,
             compactLandscape: Bool = false, trimPortraitBay: Bool = false) {
            let tenSecondRow = secondRowCount == 10
            self.secondRowCount = tenSecondRow ? 10 : 9
            self.compactLandscape = compactLandscape
            slotRanges = Self.slotRanges(secondRowCount: self.secondRowCount)
            let w = max(0, size.width), h = max(0, size.height)
            let sx = w / 390, sy = h / 286
            var rowGap = 7.1 * sy
            let portraitPhone = w > 0 && w < 600 && h > w * 0.5 && h < w * 1.05 && !compactLandscape
            var bayHeight = 56 * sy
            var first = 76.65 * sy
            var badgeInGap = true
            var scaleX = sx
            if compactLandscape {
                // Phone landscape: no nameplate gap, capped horizontal scale so keys and rail stay proportionate.
                badgeInGap = false
                scaleX = min(sx, 1.85)
                bayHeight = Self.landscapeRow(h + Self.landscapeGap)
                first = bayHeight + Self.landscapeGap
            } else if portraitPhone && 51 * sy < 51 {
                // Keep the bottom row's face bottom and total bed height fixed. Spend the
                // bay-to-row gap first, then bay height down to the 85% ball-scale limit.
                let bottomSpace = (76.65 + 4 * 51) * sy
                let targetFirst = bottomSpace - 4 * 51
                let minBayHeight = 0.85 * min(sy, sx) * 56
                let minGap = 3.5 * sy
                let minBadgeGap = 12.2 * sy
                badgeInGap = false
                if targetFirst >= bayHeight + minBadgeGap {
                    first = targetFirst
                    badgeInGap = true
                } else if targetFirst >= bayHeight + minGap {
                    first = targetFirst
                } else {
                    bayHeight = max(minBayHeight, targetFirst - minGap)
                    first = bayHeight + minGap
                }
            }
            // The carrier keeps the untrimmed scale; the height saved goes to the four key rows.
            trimmed = trimPortraitBay && portraitPhone
            let carrierBayHeight = bayHeight
            if trimmed {
                bayHeight *= Self.trimmedBay
                first -= carrierBayHeight - bayHeight
            }
            let column = 362.7 * scaleX / 9.88
            let gap = column * 0.12
            let left = (w - 10 * column) / 2
            // R49 横屏：机芯不横向拉伸（368:56 等比），右缘对齐 P 键，左边让给候选条。
            let bayWidth = compactLandscape ? 368 * bayHeight / 56 : 368 * scaleX
            let bayX = compactLandscape ? left + 10 * column - gap / 2 - bayWidth : (w - bayWidth) / 2
            bay = CGRect(x: bayX, y: 0, width: bayWidth, height: bayHeight)
            // Keep the saddle seated on the lower rail without stretching the sphere.
            carrierScale = min(carrierBayHeight / 56, bayWidth / 368)
            candidateSlot = !compactLandscape ? .zero :
                CGRect(x: left + gap / 2, y: 0, width: max(0, bayX - 6 - left - gap / 2), height: bayHeight)
            let bottomSpace = (76.65 + 4 * 51) * sy
            var pitch = first != 76.65 * sy ? (bottomSpace - first) / 4 : 51 * sy
            if compactLandscape {
                pitch = (h - first) / 4
                rowGap = min(3.5, pitch * 0.1)
            }
            usesVerticalBands = tenSecondRow || abs(bayHeight - 56 * sy) > 0.0001 || abs(first - 76.65 * sy) > 0.0001
            showsBadge = badgeInGap
            let badgeY = usesVerticalBands ? (bayHeight + first - 1.6 * sy) / 2 : 66.25 * sy
            badge = showsBadge ? CGRect(x: 164.35 * scaleX, y: badgeY - 5.25 * sy, width: 61 * scaleX, height: 10.5 * sy) : .zero
            // 底行槽 29 地球在视觉第 3 位，逗号在视觉第 2 位；宽度给插座位置，插座图不变。
            let weights: [[CGFloat]] = [
                Array(repeating: 1, count: 10),
                Array(repeating: 1, count: tenSecondRow ? 10 : 9),
                [1.5] + Array(repeating: 1, count: 7) + [1.5],
                sideKey == .hidden ? [1.4, 1.0, 0, 4.6, 1.0, 2.0] : [1.4, 1.1, 1.0, 3.5, 1.0, 2.0]
            ]
            var faces = [CGRect](repeating: .zero, count: Self.slotCount)
            var bands = [CGRect]()
            for (r, widths) in weights.enumerated() {
                var x = left + (r == 1 && !tenSecondRow ? column / 2 : 0)
                let y = first + CGFloat(r) * pitch
                let edge = max(0, left - column / 2)
                bands.append(CGRect(x: edge, y: y - rowGap / 2, width: w - edge * 2, height: pitch))
                for (index, width) in widths.enumerated() {
                    let face = width == 0 ? .zero : CGRect(x: x + gap / 2, y: y, width: width * column - gap, height: pitch - rowGap)
                    if slotRanges[r].indices.contains(index) { faces[slotRanges[r][index]] = face }
                    x += width * column
                }
            }
            keys = faces
            rows = bands
            fullHeight = h
            columnPitch = column
            self.rowGap = rowGap
        }

        private func hitBand(_ row: Int) -> CGRect {
            let band = rows[row]
            if row == 0 {
                return CGRect(x: band.minX, y: bay.maxY, width: band.width, height: band.maxY - bay.maxY)
            }
            if row == rows.count - 1 {
                return CGRect(x: band.minX, y: band.minY, width: band.width, height: fullHeight - band.minY)
            }
            return band
        }

        func hit(_ point: CGPoint) -> Int? {
            if badge.contains(point) { return nil }
            guard let row = rows.indices.first(where: { hitBand($0).contains(point) }) else { return nil }
            let slots = slotRanges[row].filter { !keys[$0].isEmpty }
            return slots.min { abs(keys[$0].midX - point.x) - keys[$0].width / 2 <
                               abs(keys[$1].midX - point.x) - keys[$1].width / 2 }
        }

        /// 手指按住后越过原键命中格边界 8 pt 以内仍算原键。
        func holds(_ slot: Int, at point: CGPoint) -> Bool {
            guard keys.indices.contains(slot), !keys[slot].isEmpty,
                  let row = slotRanges.firstIndex(where: { $0.contains(slot) }) else { return false }
            var cell = keys[slot].insetBy(dx: -columnPitch * 0.12 / 2, dy: -rowGap / 2)
            if row == 0 {
                cell = CGRect(x: cell.minX, y: bay.maxY, width: cell.width, height: cell.maxY - bay.maxY)
            } else if row == slotRanges.count - 1 {
                cell = CGRect(x: cell.minX, y: cell.minY, width: cell.width, height: fullHeight - cell.minY)
            }
            return cell.insetBy(dx: -8, dy: -8).contains(point)
        }

        /// Local position in the rail housing. The travel ends where the glass pane meets
        /// the bay; the carriage art beyond it is transparent.
        func carriage(at fraction: CGFloat) -> CGRect {
            let d = 56 * carrierScale
            let margin = Self.paneHalfWidth * carrierScale
            let x = margin + (bay.width - 2 * margin) * min(1, max(0, fraction))
            // Trimmed, the ball centre (29.94 units down the carriage) sits mid-opening.
            let y = trimmed ? bay.height / 2 - 29.94 * carrierScale : bay.height - d
            return CGRect(x: x - d, y: y, width: 2 * d, height: d)
        }

        /// The glass pane that rides the carriage, in the same coordinates.
        func pane(at fraction: CGFloat) -> CGRect {
            let half = Self.paneHalfWidth * carrierScale
            return CGRect(x: carriage(at: fraction).midX - half, y: 0, width: 2 * half, height: bay.height)
        }

        static let cameraSpan: CGFloat = 2.24
        static let elementRadius: CGFloat = 22.93 * 1.095 * 0.92
        var elementFrame: CGRect {
            let unit = carrierScale
            let side = Self.elementRadius * Self.cameraSpan * unit
            return CGRect(x: 56 * unit - side / 2, y: 29.94 * unit - side / 2,
                          width: side, height: side)
        }
    }
}

/// 字模在球面上的排位。字模表来自 TypeWheel.bands，不再由键位推导。
struct SelectricCharacterMap {
    let row: Int
    let column: Int
    let glyph: String

    /// 字球查找前把全角标点折成字模；结果仍是单字符才查。
    static func fold(_ text: String) -> String {
        var out = String()
        out.reserveCapacity(text.count)
        for ch in text {
            switch ch {
            case "，": out.append(",")
            case "。": out.append(".")
            case "：": out.append(":")
            case "；": out.append(";")
            case "！": out.append("!")
            case "？": out.append("?")
            case "（": out.append("(")
            case "）": out.append(")")
            case "［", "【": out.append("[")
            case "］", "】": out.append("]")
            case "《": out.append("<")
            case "》": out.append(">")
            case "…": out.append(".")
            case "—": out.append("-")
            default: out.append(ch)
            }
        }
        return out
    }

    init?(_ glyph: String, on wheel: TypeWheel) {
        let folded = Self.fold(glyph)
        guard folded.count == 1, let character = folded.first else { return nil }
        let key = String(character)
        for (r, band) in wheel.bands.enumerated() {
            if let c = band.firstIndex(of: key) {
                row = r
                column = c
                self.glyph = key
                return
            }
        }
        return nil
    }

    // Same ordering as the vertex slots written by Typeball/mobile.py.
    static let columns = 14
    var slot: Int { row * Self.columns + column }
    var yaw: Float { (0.5 - (Float(column) + 0.5) / Float(Self.columns)) * 2 * .pi }

    // Centre latitudes of the three engraved bands on the slightly flattened shell.
    private static let latitudes: [Float] = [29.5815625, -7.0625, -43.7065625]
    var tilt: Float { atan(0.975 * tan(Self.latitudes[row] * .pi / 180)) }
}

/// Only the latest printable key carries ink. Switching wheels hides that
/// selection until its wheel returns or a different character is struck.
struct SelectricInk {
    private var last: (wheel: TypeWheel, cell: SelectricCharacterMap)?

    /// 按键 id 的字母是小写：letters 球敲大写，lowercase 球敲小写；其余字模精确区分大小写。
    mutating func select(_ key: String, on wheel: TypeWheel) -> SelectricCharacterMap? {
        var cell = SelectricCharacterMap(key, on: wheel)
        if cell == nil, wheel == .letters, key.count == 1, let ch = key.first, ("a"..."z").contains(ch) {
            cell = SelectricCharacterMap(key.uppercased(), on: wheel)
        }
        guard let cell else { return nil }
        last = (wheel, cell)
        return cell
    }

    /// 退格后按正文原样精确匹配（只折全角标点，不折大小写）。
    mutating func restore(before context: String?, on wheel: TypeWheel) -> SelectricCharacterMap? {
        last = nil
        guard let character = context?.last,
              let cell = SelectricCharacterMap(String(character), on: wheel) else { return nil }
        last = (wheel, cell)
        return cell
    }

    /// R49 光标前最后一个字符在当前球上的字模；没有就换大小写再找，汉字按 `initial` 给的
    /// 拼音首字母找。都没有则清墨（球停归位），不为它换球。
    mutating func point(before: String?, on wheel: TypeWheel, initial: (Unicode.Scalar) -> Character?) -> SelectricCharacterMap? {
        last = nil
        guard let before, let scalar = before.unicodeScalars.last else { return nil }
        func find(_ text: String) -> SelectricCharacterMap? {
            if let cell = SelectricCharacterMap(text, on: wheel) { return cell }
            let upper = text.uppercased()
            let alt = text == upper ? text.lowercased() : upper
            return SelectricCharacterMap(alt, on: wheel)
        }
        guard let cell = find(String(scalar)) ?? initial(scalar).flatMap({ find(String($0)) }) else { return nil }
        last = (wheel, cell)
        return cell
    }

    func cell(on wheel: TypeWheel) -> SelectricCharacterMap? {
        last?.wheel == wheel ? last?.cell : nil
    }
}

enum SelectricSound: String, CaseIterable {
    case index, turn, ribbon, impact, spring, feed, reverse, platen
    var sample: String { "mech-" + rawValue }

    var gain: Float {
        switch self {
        case .index: return 0.23
        case .turn: return 0.32
        case .ribbon: return 0.09
        case .impact: return 0.87
        case .spring: return 0.26
        case .feed: return 0.20
        case .reverse: return 0.72
        case .platen: return 0.48
        }
    }

    static func rotation(yaw: Float, tilt: Float) -> Self? {
        let travel = max(abs(yaw), abs(tilt))
        guard travel >= 0.05 else { return nil }
        return travel < 1.1 ? .index : .turn
    }
}

/// Sample the same timeline as the renderer. A dropped frame may cross more
/// than one detent. Keep only the most important audible event in that frame.
struct SelectricStrikeCues {
    private var previous: TimeInterval = -.infinity

    mutating func advance(to elapsed: TimeInterval) -> SelectricSound? {
        guard elapsed > previous else { return nil }
        defer { previous = elapsed }
        guard elapsed < 0.14 else { return nil }
        if previous < SelectricMotion.contact, elapsed >= SelectricMotion.contact { return .impact }
        if previous < SelectricMotion.rebound, elapsed >= SelectricMotion.rebound { return .spring }
        if previous < 0, elapsed >= 0 { return .ribbon }
        return nil
    }
}

/// Motion in normalized travel units. The last part of release passes just
/// above the rest stop before settling. Values are independent of frame rate.
enum SelectricMotion {
    static let contact = 0.044
    static let rebound = 0.096
    // The escapement releases as the ribbon clears the platen.
    static let escapement = 0.064

    static func ease(_ t: Double) -> Double {
        let u = min(1, max(0, t))
        return u * u * (3 - 2 * u)
    }

    static func release(_ t: Double) -> Double {
        if t <= 0.12 { return 1 }
        if t < 0.68 { return 1 - 1.065 * ease((t - 0.12) / 0.56) }
        return -0.065 * (1 - ease((t - 0.68) / 0.32))
    }

    static func carriage(_ t: Double) -> Double {
        if t < 0.76 { return 1.018 * ease(t / 0.76) }
        return 1 + 0.018 * (1 - ease((t - 0.76) / 0.24))
    }

    // Detents sampled from the Blender score, compressed for live input.
    static func turn(_ t: Double) -> Double {
        if t < 0.8 { return 1.016 * ease(t / 0.8) }
        return 1 + 0.016 * (1 - ease((t - 0.8) / 0.2))
    }

    static func ribbon(_ elapsed: TimeInterval) -> Double {
        if elapsed < 0.030 { return ease(elapsed / 0.030) }
        if elapsed < escapement { return 1 }
        return 1 - ease((elapsed - escapement) / 0.065)
    }

    static func ink(_ elapsed: TimeInterval) -> Double {
        // R23：触底起一直是黑的。
        ease((elapsed - 0.025) / (contact - 0.025))
    }

    static func strike(_ elapsed: TimeInterval) -> Double {
        if elapsed < contact { return ease(elapsed / contact) }
        if elapsed < rebound { return 1 - 1.125 * ease((elapsed - contact) / (rebound - contact)) }
        if elapsed < 0.140 { return -0.125 + 0.155 * ease((elapsed - rebound) / (0.140 - rebound)) }
        return 0.03 * (1 - ease((elapsed - 0.140) / 0.034))
    }
}
