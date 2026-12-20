import XCTest

final class SelectricLayoutTests: XCTestCase {
    func testLayoutAndTouchGeometryAcrossHostSizes() {
        for (width, height, safe) in [(320, 216, 0), (375, 291, 0), (390, 336, 34),
                                      (393, 320, 34), (430, 355, 34), (440, 370, 34),
                                      (844, 190, 12), (320, 360, 20), (768, 360, 20),
                                      (1024, 360, 20), (1366, 394, 20)] {
            let size = CGSize(width: width, height: height)
            let layout = SelectricLayout(size: size, clearance: CGFloat(safe))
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
            let unit = bed.bay.height / 53
            // The plate includes transparent shadow padding. Check the metal
            // against the end stops and the full plate against the window.
            XCTAssertGreaterThanOrEqual(left.minX, 0)
            XCTAssertLessThanOrEqual(right.maxX, bed.bay.width)
            XCTAssertGreaterThan(left.midX - 38 * unit, 21 * unit)
            XCTAssertLessThan(right.midX + 38 * unit, bed.bay.width - 21 * unit)
            let ball = bed.elementFrame
            XCTAssertEqual(ball.midX, left.width / 2, accuracy: 0.001)
            XCTAssertEqual(ball.midY, 32.9 * unit, accuracy: 0.001)
            XCTAssertEqual(ball.width, ball.height)
            XCTAssertEqual(ball.width / SelectricLayout.Keybed.cameraSpan, 22.93 * unit, accuracy: 0.001)
            XCTAssertGreaterThan(ball.minY, 0)
            XCTAssertGreaterThan(ball.maxY, bed.bay.height)
            XCTAssertLessThan(left.midX, right.midX)
            XCTAssertEqual(bed.carriage(at: 0.5).midX, bed.bay.width / 2, accuracy: 0.001)
        }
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
                let latitude = [22.4, -4.575, -31.05][cell.row] * Double.pi / 180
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
        XCTAssertEqual(SelectricMotion.strike(0.022), 1)
        XCTAssertLessThan(SelectricMotion.strike(0.061), 0)
        XCTAssertEqual(SelectricMotion.strike(0.10), 0)
    }
}
