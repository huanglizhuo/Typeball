import Foundation
import CoreGraphics

/// Geometry is in points. The keyboard host owns the height, including any
/// reserved home-indicator area. Only the lengths of the rails and key faces vary.
struct SelectricLayout: Equatable {
    let bar: CGRect
    let bed: CGRect
    let lip: CGFloat
    let radius: CGFloat

    init(size: CGSize, clearance: CGFloat) {
        let w = max(0, size.width), h = max(0, size.height)
        let safe = min(max(0, clearance), h * 0.32)
        let usable = h - safe
        let barHeight = min(62, usable * 0.178)
        lip = min(14, usable * 0.04)
        radius = min(w * 0.062, usable * 0.092, 30)
        let base = max(safe, usable * 0.068)
        bar = CGRect(x: 0, y: 0, width: w, height: barHeight)
        bed = CGRect(x: 0, y: barHeight, width: w, height: max(0, h - barHeight - base))
    }

    struct Keybed {
        let bay: CGRect
        let keys: [CGRect]
        let rows: [CGRect]

        init(size: CGSize) {
            let w = max(0, size.width), h = max(0, size.height)
            let unit = min(h / 231, w / 320, 1.5)
            let top = 8 * unit
            let bayHeight = min(76, h * 0.213, w * 0.163)
            let inset = min(11 * unit, w * 0.03)
            bay = CGRect(x: inset, y: top, width: w - 2 * inset, height: bayHeight)
            let first = bay.maxY + unit * 13
            let pitch = (h - first) / 4
            let rowGap = min(5 * unit, pitch * 0.14)
            let bedWidth = min(w - 2 * min(14 * unit, w * 0.035), 1000)
            let column = bedWidth / 9.88
            let gap = min(column * 0.12, 7)
            let left = (w - 10 * column) / 2
            let weights: [[CGFloat]] = [
                Array(repeating: 1, count: 10),
                Array(repeating: 1, count: 9),
                [1.5] + Array(repeating: 1, count: 7) + [1.5],
                [1.4, 1.1, 5, 2.5]
            ]
            var faces = [CGRect](), bands = [CGRect]()
            for (r, widths) in weights.enumerated() {
                var x = left + (r == 1 ? column / 2 : 0)
                let y = first + CGFloat(r) * pitch
                let edge = max(0, left - column / 2)
                bands.append(CGRect(x: edge, y: y - rowGap / 2, width: w - edge * 2, height: pitch))
                for width in widths {
                    faces.append(CGRect(x: x + gap / 2, y: y, width: width * column - gap, height: pitch - rowGap))
                    x += width * column
                }
            }
            keys = faces
            rows = bands
        }

        func hit(_ point: CGPoint) -> Int? {
            guard let row = rows.firstIndex(where: { $0.contains(point) }) else { return nil }
            let slots = Self.slotRanges[row]
            return slots.min { abs(keys[$0].midX - point.x) - keys[$0].width / 2 <
                               abs(keys[$1].midX - point.x) - keys[$1].width / 2 }
        }

        static let slotRanges = [0..<10, 10..<19, 19..<28, 28..<32]

        /// Local position in the rail housing. Both end bearings and both
        /// sliding brackets must clear the sphere even on a narrow split view.
        func carriage(at fraction: CGFloat) -> CGRect {
            let d = bay.height
            // The fork spans 76 pt of the 106 pt transparent plate.
            // Keep its tips clear of the 21 pt end stops on either side.
            let margin = min(bay.width / 2, 61 * d / 53)
            let x = margin + (bay.width - 2 * margin) * min(1, max(0, fraction))
            return CGRect(x: x - d, y: 0, width: 2 * d, height: d)
        }

        // Keyboard.blend places the ball at y=73.9 inside the 41...94 opening.
        // The square viewport includes the raised letters beyond the shell.
        static let cameraSpan: CGFloat = 2.24
        var elementFrame: CGRect {
            let unit = bay.height / 53
            let side = 22.93 * Self.cameraSpan * unit
            return CGRect(x: bay.height - side / 2, y: 32.9 * unit - side / 2,
                          width: side, height: side)
        }
    }
}

/// Centers of the raised dies on the Blender shell. The third
/// keyboard row contains two controls, which do not occupy cells on the ball.
struct SelectricCharacterMap {
    let row: Int
    let column: Int
    let glyph: String

    private static let pages = Dictionary(uniqueKeysWithValues: KeyboardPage.allCases.map { ($0, rows(on: $0)) })

    static func rows(on page: KeyboardPage) -> [[String]] {
        KeyboardLayout.rows(page: page).prefix(3).map { row in
            row.filter { $0.id.count == 1 }.map(\.label)
        }
    }

    // Physical bands in Keyboard.blend. Logical QWERTY rows stay unchanged.
    // Alternate wheels use the same detents for matching touch positions.
    private static let bands = ["1234RETYZUQW56", "7890FGHIJPOX&+", "?!#@VALKMNBCDS"]
        .map { $0.map(String.init) }

    static func wheelRows(on page: KeyboardPage) -> [[String]] {
        guard page != .letters else { return bands }
        let keys = rows(on: page).flatMap { $0 }
        let mapping = Dictionary(uniqueKeysWithValues: zip(rows(on: .letters).flatMap { $0 }, keys))
        return bands.map { row in row.enumerated().map { index, letter in
            mapping[letter] ?? keys[index]
        } }
    }

    static func initialGlyph(on page: KeyboardPage) -> String {
        switch page {
        case .letters: return "T"
        case .numbers: return "5"
        case .symbols: return "#"
        }
    }

    init?(_ key: String, page: KeyboardPage) {
        guard key.count == 1, let rows = Self.pages[page] else { return nil }
        let symbol = key.uppercased()
        for (r, letters) in rows.enumerated() {
            if let c = letters.firstIndex(of: symbol) {
                guard let letter = Self.pages[.letters]?[r][c],
                      let band = Self.bands.firstIndex(where: { $0.contains(letter) }),
                      let index = Self.bands[band].firstIndex(of: letter) else { return nil }
                row = band
                column = index
                glyph = symbol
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
    private static let latitudes: [Float] = [22.4, -4.575, -31.05]
    var tilt: Float { atan(0.975 * tan(Self.latitudes[row] * .pi / 180)) }
}

/// Only the latest printable key carries ink. Switching wheels hides that
/// selection until its wheel returns or a different character is struck.
struct SelectricInk {
    private var last: (page: KeyboardPage, cell: SelectricCharacterMap)?

    mutating func select(_ key: String, on page: KeyboardPage) -> SelectricCharacterMap? {
        guard let cell = SelectricCharacterMap(key, page: page) else { return nil }
        last = (page, cell)
        return cell
    }

    /// Use the editor's result, including selection deletion and cursor moves.
    /// Never retain the document or guess a character when context is withheld.
    mutating func restore(before context: String?, on page: KeyboardPage) -> SelectricCharacterMap? {
        last = nil
        guard let character = context?.last else { return nil }
        if let cell = select(String(character), on: page) { return cell }
        for other in KeyboardPage.allCases where other != page {
            if select(String(character), on: other) != nil { break }
        }
        return nil
    }

    func cell(on page: KeyboardPage) -> SelectricCharacterMap? {
        last?.page == page ? last?.cell : nil
    }
}

/// Motion in normalized travel units. The last part of release passes just
/// above the rest stop before settling. Values are independent of frame rate.
enum SelectricMotion {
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

    static func strike(_ elapsed: TimeInterval) -> Double {
        if elapsed < 0.022 { return ease(elapsed / 0.022) }
        if elapsed < 0.061 { return 1 - 1.13 * ease((elapsed - 0.022) / 0.039) }
        return -0.13 * (1 - ease((elapsed - 0.061) / 0.035))
    }
}
