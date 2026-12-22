import XCTest

final class SelectricLayoutTests: XCTestCase {
    func testTypeballSoundFollowsRenderedContactAndRecoil() {
        for fps in [30, 60, 120] {
            var cues = SelectricStrikeCues()
            let events = (-2...fps).compactMap { cues.advance(to: Double($0) / Double(fps)) }
            XCTAssertEqual(events, [.ribbon, .impact, .spring])
        }
        var cues = SelectricStrikeCues()
        XCTAssertNil(cues.advance(to: -0.01))
        XCTAssertEqual(cues.advance(to: 0.043), .ribbon)
        XCTAssertEqual(cues.advance(to: SelectricMotion.contact), .impact)
        XCTAssertEqual(SelectricMotion.strike(SelectricMotion.contact), 1)
        XCTAssertGreaterThan(SelectricMotion.escapement, SelectricMotion.contact)
        XCTAssertLessThan(SelectricMotion.escapement, SelectricMotion.rebound)
        XCTAssertNil(cues.advance(to: 0.044))
        XCTAssertNil(cues.advance(to: 0.027))
        XCTAssertEqual(cues.advance(to: SelectricMotion.rebound), .spring)
        XCTAssertEqual(SelectricMotion.strike(SelectricMotion.rebound), -0.125)
    }

    func testStalledFrameAndSelectorTravel() {
        var cues = SelectricStrikeCues()
        XCTAssertEqual(cues.advance(to: 0.101), .impact)
        XCTAssertNil(cues.advance(to: 0.125))
        var stale = SelectricStrikeCues()
        XCTAssertNil(stale.advance(to: 0.215))
        XCTAssertNil(SelectricSound.rotation(yaw: 0, tilt: 0))
        XCTAssertEqual(SelectricSound.rotation(yaw: 0, tilt: -0.32), .index)
        XCTAssertEqual(SelectricSound.rotation(yaw: -2.4, tilt: 0.1), .turn)
    }

    func testLayoutAndTouchGeometryAcrossHostSizes() {
        for (width, height, safe) in [(320, 216, 0), (375, 291, 0), (390, 336, 34),
                                      (393, 320, 34), (430, 355, 34), (440, 370, 34),
                                      (844, 190, 12), (320, 360, 20), (768, 360, 20),
                                      (1024, 360, 20), (1366, 394, 20)] {
            let size = CGSize(width: width, height: height)
            let layout = SelectricLayout(size: size, clearance: CGFloat(safe))
            XCTAssertTrue(layout.casting.contains(CGRect(origin: .zero, size: size)))
            XCTAssertEqual(layout.casting.height * 324 / 420, layout.bed.maxY, accuracy: 0.001)
            XCTAssertEqual(layout.bed.minY, layout.bar.maxY)
            XCTAssertLessThanOrEqual(layout.bed.maxY, size.height - CGFloat(safe) + 0.001)
            let bed = SelectricLayout.Keybed(size: layout.bed.size)
            let bounds = CGRect(origin: .zero, size: layout.bed.size)
            XCTAssertTrue(bounds.contains(bed.bay))
            XCTAssertNil(bed.hit(CGPoint(x: bed.bay.midX, y: bed.bay.midY)))
            XCTAssertEqual(bed.keys.count, 32)
            for (index, key) in bed.keys.enumerated() {
                XCTAssertTrue(bounds.contains(key))
                XCTAssertGreaterThan(key.minY, bed.bay.maxY)
                XCTAssertFalse(bed.keys.prefix(index).contains(where: { $0.intersects(key) }))
                for offset in [CGFloat(0.05), 0.5, 0.95] {
                    XCTAssertEqual(bed.hit(CGPoint(x: key.minX + offset * key.width, y: key.midY)), index)
                }
            }
            let left = bed.carriage(at: 0), right = bed.carriage(at: 1)
            XCTAssertEqual(left, bed.carriage(at: -1))
            XCTAssertEqual(right, bed.carriage(at: 2))
            let unit = min(bed.bay.height / 56, bed.bay.width / 368)
            // The plate includes transparent shadow padding. Check the metal
            // against the end stops and the full plate against the window.
            XCTAssertGreaterThanOrEqual(left.minX, 0)
            XCTAssertLessThanOrEqual(right.maxX, bed.bay.width)
            XCTAssertGreaterThan(left.midX - 37 * unit, 20 * unit)
            XCTAssertLessThan(right.midX + 37 * unit, bed.bay.width - 20 * unit)
            let ball = bed.elementFrame
            XCTAssertEqual(ball.midX, left.width / 2, accuracy: 0.001)
            XCTAssertEqual(ball.midY, 29.94 * unit, accuracy: 0.001)
            XCTAssertEqual(ball.width, ball.height)
            XCTAssertEqual(ball.width / SelectricLayout.Keybed.cameraSpan, 22.93 * 1.095 * 0.92 * unit, accuracy: 0.001)
            XCTAssertGreaterThan(ball.minY, 0)
            XCTAssertLessThan(ball.maxY, left.height)
            XCTAssertLessThan(left.midX, right.midX)
            XCTAssertEqual(bed.carriage(at: 0.5).midX, bed.bay.width / 2, accuracy: 0.001)
        }
    }

    func testSystemGlobeUsesWholeSpaceBarAcrossSizesAndPages() {
        for size in [CGSize(width: 390, height: 286), CGSize(width: 320, height: 225),
                     CGSize(width: 844, height: 171), CGSize(width: 1024, height: 340)] {
            let regular = SelectricLayout.Keybed(size: size)
            let wide = SelectricLayout.Keybed(size: size, showsSideKey: false)
            let globe = SelectricLayout.Keybed.globe, space = SelectricLayout.Keybed.space
            for page in KeyboardPage.allCases {
                let keys = KeyboardLayout.rows(page: page).flatMap { $0 }
                XCTAssertEqual(keys[globe].id, FunctionKeyID.nextKeyboard)
                XCTAssertEqual(keys[space].id, FunctionKeyID.space)
            }
            XCTAssertTrue(wide.keys[globe].isEmpty)
            XCTAssertEqual(wide.keys[space], regular.keys[globe].union(regular.keys[space]))
            for i in regular.keys.indices where i != globe && i != space {
                XCTAssertEqual(wide.keys[i], regular.keys[i])
            }
            let bar = wide.keys[space]
            XCTAssertEqual(regular.hit(CGPoint(x: regular.keys[globe].midX, y: bar.midY)), globe)
            for x in stride(from: bar.minX, through: bar.maxX, by: 1) {
                XCTAssertEqual(wide.hit(CGPoint(x: x, y: bar.midY)), space)
            }
        }
    }

    func testSideKeySocketStates() {
        XCTAssertEqual(SelectricSideKey(showsGlobe: true, showsLanguageKey: true), .globe)
        XCTAssertEqual(SelectricSideKey(showsGlobe: true, showsLanguageKey: false), .globe)
        XCTAssertEqual(SelectricSideKey(showsGlobe: false, showsLanguageKey: true), .language)
        XCTAssertEqual(SelectricSideKey(showsGlobe: false, showsLanguageKey: false), .hidden)
        let globe = SelectricLayout.Keybed.globe, space = SelectricLayout.Keybed.space
        for size in [CGSize(width: 390, height: 286), CGSize(width: 844, height: 171)] {
            for key in [SelectricSideKey.globe, .language, .hidden] {
                let bed = SelectricLayout.Keybed(size: size, showsSideKey: key != .hidden)
                XCTAssertEqual(bed.keys[globe].isEmpty, key == .hidden)
                XCTAssertEqual(bed.hit(CGPoint(x: bed.keys[space].midX, y: bed.keys[space].midY)), space)
                // The socket left of the space bar stays touchable in every state.
                let socket = SelectricLayout.Keybed(size: size).keys[globe]
                XCTAssertEqual(bed.hit(CGPoint(x: socket.midX, y: socket.midY)), key == .hidden ? space : globe)
            }
        }
    }

    func testCradleCameraAlignment() {
        let layout = SelectricLayout(size: CGSize(width: 390, height: 358), clearance: 34)
        let bed = SelectricLayout.Keybed(size: layout.bed.size)
        XCTAssertEqual(layout.bar.height, 38)
        XCTAssertEqual(bed.bay.size, CGSize(width: 368, height: 56))
        XCTAssertEqual(bed.bay.minX + bed.carriage(at: 0).midX, 69)
        XCTAssertEqual(bed.bay.minX + bed.carriage(at: 1.0 / 18).midX, 83)
        XCTAssertEqual(bed.keys[0].midY + layout.bar.height, 136.6, accuracy: 0.001)
        XCTAssertEqual(bed.keys[30].midY + layout.bar.height, 289.6, accuracy: 0.001)
        XCTAssertEqual(bed.keys[30].midX, 195, accuracy: 0.001)
    }

    func testEachTypeballOpensOnItsOwnFrontDie() throws {
        for (page, glyph) in [(KeyboardPage.letters, "T"), (.numbers, "5"), (.symbols, "#")] {
            let first = SelectricCharacterMap.initialGlyph(on: page)
            XCTAssertEqual(first, glyph)
            let cell = try XCTUnwrap(SelectricCharacterMap(first, page: page))
            XCTAssertEqual(cell.column, 6)
            XCTAssertEqual(cell.row, 0)
            for other in KeyboardPage.allCases where other != page {
                XCTAssertNil(SelectricCharacterMap(first, page: other))
            }
        }
    }

    func testMatchingKeyPositionsShareTheSameDrumGeometry() throws {
        let letters = SelectricCharacterMap.rows(on: .letters)
        for page in [KeyboardPage.numbers, .symbols] {
            let rows = SelectricCharacterMap.rows(on: page)
            XCTAssertEqual(rows.map(\.count), letters.map(\.count))
            for (source, target) in zip(letters.joined(), rows.joined()) {
                let a = try XCTUnwrap(SelectricCharacterMap(source, page: .letters))
                let b = try XCTUnwrap(SelectricCharacterMap(target, page: page))
                XCTAssertEqual(a.slot, b.slot)
                XCTAssertEqual(a.yaw, b.yaw)
                XCTAssertEqual(a.tilt, b.tilt)
            }
        }
    }

    func testEngravedCharactersAndControlKeys() throws {
        for page in KeyboardPage.allCases {
            let keys = KeyboardLayout.rows(page: page).flatMap { $0 }
            var cells = Set<Int>()
            for key in keys {
                guard key.id.count == 1 else {
                    XCTAssertNil(SelectricCharacterMap(key.id, page: page))
                    continue
                }
                let cell = try XCTUnwrap(SelectricCharacterMap(key.id, page: page))
                XCTAssertEqual(cell.glyph, key.label)
                XCTAssertTrue(cells.insert(cell.slot).inserted)
                let angle = (Float(cell.column) - 6.5) * (2 * Float.pi / 14)
                let latitude = [29.5815625, -7.0625, -43.7065625][cell.row] * Double.pi / 180
                XCTAssertEqual(angle + cell.yaw, 0, accuracy: 0.0001, key.label)
                XCTAssertEqual(tan(Double(cell.tilt)), 0.975 * tan(latitude), accuracy: 0.0001, key.label)
            }
            XCTAssertEqual(cells.count, 26)
        }
        XCTAssertEqual(SelectricCharacterMap("T", page: .letters)?.column, 6)
        XCTAssertEqual(SelectricCharacterMap("z", page: .letters)?.column, 8)
        XCTAssertNil(SelectricCharacterMap("ß", page: .letters))
    }

    func testInkPersistsUntilTheNextPrintableKey() {
        var ink = SelectricInk()
        XCTAssertNil(ink.cell(on: .letters))
        XCTAssertEqual(ink.select("t", on: .letters)?.slot, 6)
        XCTAssertEqual(ink.select("T", on: .letters)?.slot, 6)
        XCTAssertNil(ink.select("space", on: .letters))
        XCTAssertNil(ink.cell(on: .numbers))
        XCTAssertEqual(ink.cell(on: .letters)?.glyph, "T")
        XCTAssertEqual(ink.select("h", on: .letters)?.slot, 20)
        XCTAssertEqual(ink.cell(on: .letters)?.glyph, "H")
        XCTAssertEqual(ink.select("5", on: .numbers)?.slot, 6)
        XCTAssertNil(ink.cell(on: .letters))
        XCTAssertEqual(ink.select("#", on: .symbols)?.slot, 6)
        XCTAssertEqual(ink.cell(on: .symbols)?.glyph, "#")
        XCTAssertNil(ink.cell(on: .numbers))
    }

    func testExportedWheelsMatchRuntimeSelection() throws {
        for page in KeyboardPage.allCases {
            let bands = SelectricCharacterMap.wheelRows(on: page)
            XCTAssertEqual(bands.map(\.count), [14, 14, 14])
            for key in SelectricCharacterMap.rows(on: page).joined() {
                let cell = try XCTUnwrap(SelectricCharacterMap(key, page: page))
                XCTAssertEqual(bands[cell.row][cell.column], key)
            }
        }
        let word = "type".compactMap { SelectricCharacterMap(String($0), page: .letters) }
        XCTAssertEqual(word.map(\.slot), [6, 7, 23, 5])
    }

    func testBackspaceTracksContextAndClearsUnavailableInk() {
        var ink = SelectricInk()
        _ = ink.select("e", on: .letters)
        for (text, glyph) in [("Typ", "P"), ("Ty", "Y"), ("T", "T")] {
            XCTAssertEqual(ink.restore(before: text, on: .letters)?.glyph, glyph)
            XCTAssertEqual(ink.cell(on: .letters)?.glyph, glyph)
        }
        for context: String? in ["", nil, "word ", "🙂"] {
            _ = ink.select("t", on: .letters)
            XCTAssertNil(ink.restore(before: context, on: .letters))
            XCTAssertNil(ink.cell(on: .letters))
        }
        XCTAssertNil(ink.restore(before: "T5", on: .letters))
        XCTAssertEqual(ink.cell(on: .numbers)?.glyph, "5")
    }

    func testMechanicalStopsAndRebound() {
        XCTAssertEqual(SelectricMotion.release(0), 1)
        XCTAssertEqual(SelectricMotion.release(0.68), -0.065, accuracy: 0.0001)
        XCTAssertEqual(SelectricMotion.release(1), 0)
        XCTAssertEqual(SelectricMotion.carriage(0), 0)
        XCTAssertGreaterThan(SelectricMotion.carriage(0.76), 1)
        XCTAssertEqual(SelectricMotion.carriage(1), 1)
        XCTAssertEqual(SelectricMotion.strike(0.044), 1)
        XCTAssertLessThan(SelectricMotion.strike(0.096), 0)
        XCTAssertEqual(SelectricMotion.strike(0.18), 0)
        XCTAssertEqual(SelectricMotion.ribbon(0.044), 1)
        XCTAssertEqual(SelectricMotion.ribbon(0.14), 0)
        XCTAssertEqual(SelectricMotion.ink(0), 0)
        XCTAssertEqual(SelectricMotion.ink(0.044), 1)
        XCTAssertEqual(SelectricMotion.ink(0.22), 0)
        XCTAssertGreaterThan(SelectricMotion.turn(0.8), 1)
        XCTAssertEqual(SelectricMotion.turn(1), 1)
    }
}
