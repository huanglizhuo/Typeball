import Foundation
import CoreGraphics

/// What occupies the bottom-row socket beside the space bar.
enum SelectricSideKey: Equatable {
    case globe, language, hidden

    /// The system switch key wins over the language key.
    init(showsGlobe: Bool, showsLanguageKey: Bool) {
        self = showsGlobe ? .globe : showsLanguageKey ? .language : .hidden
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
    // Coordinates are measured from the 390 × 324 pt Low cradle camera.
    static func phoneHeight(width: CGFloat, screenHeight: CGFloat) -> CGFloat {
        min(width * 324 / 390, screenHeight * 0.42)
    }

    init(size: CGSize, clearance: CGFloat) {
        let w = max(0, size.width), h = max(0, size.height)
        let safe = min(max(0, clearance), h * 0.32)
        let usable = h - safe
        casting = CGRect(x: 0, y: 0, width: w, height: usable * 420 / 324)
        let barHeight = usable * 38 / 324
        bar = CGRect(x: 0, y: 0, width: w, height: barHeight)
        bed = CGRect(x: 0, y: barHeight, width: w, height: usable - barHeight)
    }

    struct Keybed {
        let bay: CGRect
        let keys: [CGRect]
        let rows: [CGRect]

        static let globe = 29
        static let space = 30

        init(size: CGSize, showsSideKey: Bool = true) {
            let w = max(0, size.width), h = max(0, size.height)
            let sx = w / 390, sy = h / 286
            bay = CGRect(x: 11 * sx, y: 0, width: 368 * sx, height: 56 * sy)
            let first = 76.65 * sy
            let pitch = 51 * sy
            let rowGap = 7.1 * sy
            let column = 362.7 * sx / 9.88
            let gap = column * 0.12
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
            // Preserve slot indices for live touches, the render strips and
            // page changes. The wide cap occupies both sockets and their gap.
            if !showsSideKey {
                faces[Self.space] = faces[Self.globe].union(faces[Self.space])
                faces[Self.globe] = .zero
            }
            keys = faces
            rows = bands
        }

        func hit(_ point: CGPoint) -> Int? {
            guard let row = rows.firstIndex(where: { $0.contains(point) }) else { return nil }
            let slots = Self.slotRanges[row].filter { !keys[$0].isEmpty }
            return slots.min { abs(keys[$0].midX - point.x) - keys[$0].width / 2 <
                               abs(keys[$1].midX - point.x) - keys[$1].width / 2 }
        }

        static let slotRanges = [0..<10, 10..<19, 19..<28, 28..<32]

        /// Local position in the rail housing. Both end bearings and both
        /// sliding brackets must clear the sphere even on a narrow split view.
        func carriage(at fraction: CGFloat) -> CGRect {
            let d = 56 * carrierScale
            let margin = 58 * carrierScale
            let x = margin + (bay.width - 2 * margin) * min(1, max(0, fraction))
            return CGRect(x: x - d, y: bay.height - d, width: 2 * d, height: d)
        }

        // Keep the saddle seated on the lower rail without stretching the sphere.
        private var carrierScale: CGFloat { min(bay.height / 56, bay.width / 368) }
        static let cameraSpan: CGFloat = 2.24
        var elementFrame: CGRect {
            let unit = carrierScale
            let side = 22.93 * 1.095 * 0.92 * Self.cameraSpan * unit
            return CGRect(x: 56 * unit - side / 2, y: 29.94 * unit - side / 2,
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
    private static let latitudes: [Float] = [29.5815625, -7.0625, -43.7065625]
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
        if elapsed < contact { return ease((elapsed - 0.025) / (contact - 0.025)) }
        return 1 - ease((elapsed - 0.140) / 0.072)
    }

    static func strike(_ elapsed: TimeInterval) -> Double {
        if elapsed < contact { return ease(elapsed / contact) }
        if elapsed < rebound { return 1 - 1.125 * ease((elapsed - contact) / (rebound - contact)) }
        if elapsed < 0.140 { return -0.125 + 0.155 * ease((elapsed - rebound) / (0.140 - rebound)) }
        return 0.03 * (1 - ease((elapsed - 0.140) / 0.034))
    }
}
