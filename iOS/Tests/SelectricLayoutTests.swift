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

    func testPortraitPitchSharesBayAndGapWithoutGrowingTotalHeight() {
        let phones: [(CGFloat, CGFloat, CGFloat)] = [
            (320, 568, 0), (360, 780, 34), (375, 667, 0), (375, 812, 34),
            (390, 844, 34), (412, 915, 34), (430, 932, 34)
        ]
        var sawBadgeWholeAfterBands = false, sawBadgeHiddenAfterBands = false
        for (w, screenH, safe) in phones {
            let body = SelectricLayout.phoneHeight(width: w, screenHeight: screenH)
            let total = body + safe
            let layout = SelectricLayout(size: CGSize(width: w, height: total), clearance: safe)
            let bed = SelectricLayout.Keybed(size: layout.bed.size)
            let sy = layout.bed.height / 286, sx = w / 390
            XCTAssertEqual(layout.bar.height, body * 38 / 324, accuracy: 0.001)
            XCTAssertEqual(layout.bed.maxY, body, accuracy: 0.001)
            let pitch = bed.rows[0].height
            XCTAssertGreaterThanOrEqual(bed.keys[0].minY - bed.bay.height, 3.5 * sy - 0.001)
            let unit = min(bed.bay.height / 56, bed.bay.width / 368)
            XCTAssertGreaterThanOrEqual(unit, 0.85 * min(sy, sx) - 0.0001)
            let maxPitch = ((76.65 + 4 * 51) * sy - (0.85 * min(sy, sx) * 56 + 3.5 * sy)) / 4
            if pitch < 51 - 0.0001 {
                XCTAssertEqual(pitch, maxPitch, accuracy: 0.001, "width \(w)")
                XCTAssertFalse(bed.showsBadge)
            } else {
                XCTAssertEqual(pitch, max(51, 51 * sy), accuracy: 0.001)
            }
            if w == 360 { XCTAssertEqual(pitch, 51, accuracy: 0.001) }
            if bed.usesVerticalBands {
                if bed.showsBadge { sawBadgeWholeAfterBands = true } else { sawBadgeHiddenAfterBands = true }
            }
            for fraction in [CGFloat(-1), 0, 0.5, 1, 2] {
                let c = bed.carriage(at: fraction), e = bed.elementFrame
                let ballInBed = CGRect(x: bed.bay.minX + c.minX + e.minX,
                                       y: bed.bay.minY + c.minY + e.minY, width: e.width, height: e.height)
                let ballInContainer = ballInBed.offsetBy(dx: 0, dy: layout.bar.maxY)
                XCTAssertGreaterThanOrEqual(ballInContainer.minY, layout.bar.maxY - 0.001)
                XCTAssertLessThanOrEqual(ballInBed.maxY, bed.bay.maxY + 0.001)
                XCTAssertLessThan(ballInBed.maxY, bed.keys[0].minY)
                XCTAssertGreaterThanOrEqual(ballInBed.minX, bed.bay.minX - 0.001)
                XCTAssertLessThanOrEqual(ballInBed.maxX, bed.bay.maxX + 0.001)
            }
        }
        XCTAssertTrue(sawBadgeWholeAfterBands && sawBadgeHiddenAfterBands)
    }

    func testLandscapeAndIPadKeybedGeometryUnchanged() {
        let hosts: [(CGFloat, CGFloat, CGFloat)] = [
            (844, 190, 12), (932, 204, 21), (667, 175, 0), (568, 160, 0),
            (768, 340, 20), (1024, 360, 20), (1366, 394, 20), (820, 360, 20)
        ]
        for (w, h, safe) in hosts {
            let layout = SelectricLayout(size: CGSize(width: w, height: h), clearance: safe)
            let size = layout.bed.size, sy = size.height / 286
            for side in [true, false] {
                let bed = SelectricLayout.Keybed(size: size, showsSideKey: side)
                XCTAssertFalse(bed.usesVerticalBands)
                XCTAssertEqual(bed.bay.minX, 11 * w / 390, accuracy: 0.0001)
                XCTAssertEqual(bed.bay.width, 368 * w / 390, accuracy: 0.0001)
                XCTAssertEqual(bed.bay.height, 56 * sy, accuracy: 0.0001)
                for r in 0..<4 {
                    XCTAssertEqual(bed.rows[r].height, 51 * sy, accuracy: 0.0001)
                    for slot in SelectricLayout.Keybed.slotRanges[r] where !bed.keys[slot].isEmpty {
                        XCTAssertEqual(bed.keys[slot].minY, (76.65 + CGFloat(r) * 51) * sy, accuracy: 0.0001)
                        XCTAssertEqual(bed.keys[slot].height, 43.9 * sy, accuracy: 0.0001)
                    }
                }
            }
        }
    }

    func testBottomRowReturnNarrowerSpaceWiderAndSlotsKept() {
        for size in [CGSize(width: 390, height: 286), CGSize(width: 320, height: 208), CGSize(width: 844, height: 171)] {
            let w = size.width
            let column = 362.7 * (w / 390) / 9.88, gap = column * 0.12
            let regular = SelectricLayout.Keybed(size: size, sideKey: .globe)
            let language = SelectricLayout.Keybed(size: size, sideKey: .language)
            let hidden = SelectricLayout.Keybed(size: size, sideKey: .hidden)
            let both = SelectricLayout.Keybed(size: size, sideKey: .both)
            XCTAssertEqual(regular.keys[28].width, 1.4 * column - gap, accuracy: 0.001)
            XCTAssertEqual(regular.keys[29].width, 1.1 * column - gap, accuracy: 0.001)
            XCTAssertEqual(regular.keys[30].width, 5.5 * column - gap, accuracy: 0.001)
            XCTAssertEqual(regular.keys[31].width, 2.0 * column - gap, accuracy: 0.001)
            XCTAssertEqual(language.keys[29].minX, regular.keys[29].minX, accuracy: 0.001)
            XCTAssertEqual(language.keys[30].width, regular.keys[30].width, accuracy: 0.001)
            XCTAssertTrue(hidden.keys[29].isEmpty)
            XCTAssertEqual(hidden.keys[30].minX, regular.keys[29].minX, accuracy: 0.001)
            XCTAssertEqual(hidden.keys[30].maxX, regular.keys[30].maxX, accuracy: 0.001)
            XCTAssertEqual(hidden.keys[31].width, 2.0 * column - gap, accuracy: 0.001)
            XCTAssertEqual(both.keys.count, 33)
            XCTAssertEqual(both.keys[28].width, 1.2 * column - gap, accuracy: 0.001)
            XCTAssertEqual(both.keys[29].width, 1.15 * column - gap, accuracy: 0.001)
            XCTAssertEqual(both.keys[32].width, 1.15 * column - gap, accuracy: 0.001)
            XCTAssertEqual(both.keys[30].width, 4.5 * column - gap, accuracy: 0.001)
            XCTAssertEqual(both.keys[31].width, 2.0 * column - gap, accuracy: 0.001)
            for slot in 0..<28 { XCTAssertEqual(both.keys[slot], regular.keys[slot]) }
            for slot in [28, 29, 30, 31] {
                XCTAssertEqual(both.hit(CGPoint(x: both.keys[slot].midX, y: both.keys[slot].midY)), slot)
            }
            XCTAssertEqual(both.hit(CGPoint(x: both.keys[32].midX, y: both.keys[32].midY)), 32)
            // R13.2: globe and language remain at least as tappable as the regular globe.
            for slot in [29, 32] {
                XCTAssertGreaterThanOrEqual(both.keys[slot].width, regular.keys[29].width - 0.001)
                XCTAssertGreaterThanOrEqual(both.keys[slot].height, regular.keys[29].height - 0.001)
            }
            for other in [28, 29, 31, 32] { XCTAssertGreaterThan(both.keys[30].width, both.keys[other].width) }
        }
    }

    func testReturnLegendsFitWithoutTruncationAtWidth320() throws {
        let screenW: CGFloat = 320
        for screenH in [568, 640] as [CGFloat] {
            let total = SelectricLayout.phoneHeight(width: screenW, screenHeight: screenH)
            let layout = SelectricLayout(size: CGSize(width: screenW, height: total), clearance: 0)
            let view = MechanicalKeyboardView(frame: CGRect(origin: .zero, size: layout.bed.size))
            view.rows = KeyboardLayout.rows(page: .letters)
            view.layoutIfNeeded()
            let caps = view.subviews.flatMap { $0.subviews }.compactMap { $0 as? SelectricKeycapView }
            let expectedRect = SelectricLayout.Keybed(size: layout.bed.size).keys[31]
            let returnCap = try XCTUnwrap(caps.first {
                abs($0.frame.minX - expectedRect.minX) < 0.5 && abs($0.frame.minY - expectedRect.minY) < 0.5
            })
            let label = try XCTUnwrap(returnCap.subviews.compactMap { $0 as? UILabel }.first)
            for legend in ["发送", "搜索", "前往", "完成", "下一项", "加入", "路线", "继续", "呼叫"] {
                view.setReturnLegend(legend)
                view.layoutIfNeeded()
                returnCap.layoutIfNeeded()
                XCTAssertEqual(label.text, legend)
                let font = try XCTUnwrap(label.font)
                let textWidth = (legend as NSString).size(withAttributes: [.font: font]).width
                XCTAssertLessThanOrEqual(textWidth, label.bounds.width + 0.5,
                                         "\(legend) width \(textWidth) > label \(label.bounds.width) at bed \(layout.bed.size)")
            }
        }
    }

    func testEdgeBandsAndHoldTolerance() {
        for size in [CGSize(width: 390, height: 286), CGSize(width: 320, height: 225), CGSize(width: 844, height: 171)] {
            let bed = SelectricLayout.Keybed(size: size)
            let key = bed.keys[3]
            // 首行向上延伸到球头区下沿，底行向下延伸到键盘下沿。
            XCTAssertEqual(bed.hit(CGPoint(x: key.midX, y: bed.bay.maxY + 1)), 3)
            XCTAssertNil(bed.hit(CGPoint(x: key.midX, y: bed.bay.maxY - 1)))
            let bottomKey = bed.keys[30]
            XCTAssertEqual(bed.hit(CGPoint(x: bottomKey.midX, y: size.height - 0.5)), 30)

            // 左右越过中点 7 pt 保持，9 pt 换到邻键。
            let next = bed.keys[4]
            let midX = (key.maxX + next.minX) / 2
            XCTAssertTrue(bed.holds(3, at: CGPoint(x: midX + 7, y: key.midY)))
            XCTAssertFalse(bed.holds(3, at: CGPoint(x: midX + 9, y: key.midY)))
            XCTAssertEqual(bed.hit(CGPoint(x: midX + 9, y: key.midY)), 4)

            // 上下越过行命中带边界 7 pt 保持，9 pt 换到上下行。
            let row1Key = bed.keys[12]
            let boundaryY = (bed.keys[3].maxY + bed.keys[12].minY) / 2
            XCTAssertTrue(bed.holds(3, at: CGPoint(x: key.midX, y: boundaryY + 7)))
            XCTAssertFalse(bed.holds(3, at: CGPoint(x: key.midX, y: boundaryY + 9)))
            XCTAssertTrue((10..<19).contains(bed.hit(CGPoint(x: key.midX, y: boundaryY + 9)) ?? -1))
            XCTAssertTrue(bed.holds(12, at: CGPoint(x: row1Key.midX, y: bed.rows[1].minY - 7)))
            XCTAssertFalse(bed.holds(12, at: CGPoint(x: row1Key.midX, y: bed.rows[1].minY - 9)))

            // 首行命中带上沿与底行命中带下沿之外的 8 pt 容差。
            XCTAssertTrue(bed.holds(3, at: CGPoint(x: key.midX, y: bed.bay.maxY - 7)))
            XCTAssertFalse(bed.holds(3, at: CGPoint(x: key.midX, y: bed.bay.maxY - 9)))
            XCTAssertTrue(bed.holds(30, at: CGPoint(x: bottomKey.midX, y: size.height + 7)))
            XCTAssertFalse(bed.holds(30, at: CGPoint(x: bottomKey.midX, y: size.height + 9)))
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

    func testBothGlobeAndLanguageShareBottomRowWithoutMovingSlots() {
        XCTAssertEqual(SelectricSideKey(showsGlobe: true, showsLanguageKey: true), .both)
        for size in [CGSize(width: 390, height: 286), CGSize(width: 375, height: 240), CGSize(width: 844, height: 171), CGSize(width: 1024, height: 340)] {
            let regular = SelectricLayout.Keybed(size: size)
            let both = SelectricLayout.Keybed(size: size, sideKey: .both)
            let globe = SelectricLayout.Keybed.globe, space = SelectricLayout.Keybed.space
            let lang = SelectricLayout.Keybed.languageSlot
            XCTAssertEqual(both.keys.count, 33)
            // 0..31 槽号及上三行几何完全不变。
            for i in 0..<28 { XCTAssertEqual(both.keys[i], regular.keys[i]) }
            XCTAssertFalse(both.keys[globe].isEmpty, "地球键槽 29 仍有效")
            XCTAssertFalse(both.keys[lang].isEmpty, "语言键槽 32 存在")
            // 底行各键中心命中各自槽位。
            for slot in [28, 29, 30, 31, 32] {
                XCTAssertEqual(both.hit(CGPoint(x: both.keys[slot].midX, y: both.keys[slot].midY)), slot)
                XCTAssertTrue(both.holds(slot, at: CGPoint(x: both.keys[slot].midX, y: both.keys[slot].midY)))
            }
            // 两个键可点范围都不小于原来的地球键。
            XCTAssertGreaterThanOrEqual(both.keys[globe].width, regular.keys[globe].width - 0.001)
            XCTAssertGreaterThanOrEqual(both.keys[lang].width, regular.keys[globe].width - 0.001)
            XCTAssertGreaterThanOrEqual(both.keys[globe].height, regular.keys[globe].height - 0.001)
            XCTAssertGreaterThanOrEqual(both.keys[lang].height, regular.keys[globe].height - 0.001)
            // 空格仍是底行最宽的键。
            for other in [28, 29, 31, 32] { XCTAssertGreaterThan(both.keys[space].width, both.keys[other].width) }
        }
        // R13.3 不需要两键同现时仍保持原来的 32 槽外观。
        for key in [SelectricSideKey.globe, .language, .hidden] {
            let bed = SelectricLayout.Keybed(size: CGSize(width: 390, height: 286), sideKey: key)
            XCTAssertEqual(bed.keys.count, 32)
            XCTAssertEqual(bed.keys, SelectricLayout.Keybed(size: CGSize(width: 390, height: 286),
                                                             showsSideKey: key != .hidden).keys)
        }
    }

    func testSideKeySocketStates() {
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
        // R19: space keeps its left edge and widens by 0.5 column toward the narrower return.
        let column = 362.7 / 9.88
        XCTAssertEqual(bed.keys[30].midX, (390 - 10 * column) / 2 + 5.25 * column, accuracy: 0.001)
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
        XCTAssertEqual(SelectricMotion.ink(0.22), 1)
        XCTAssertGreaterThan(SelectricMotion.turn(0.8), 1)
        XCTAssertEqual(SelectricMotion.turn(1), 1)
    }




    func testCompressedGapBandsHaveNoEnamelSeam() throws {
        // SE hides the badge; 375x812 keeps it at a reduced gap. Measure the enamel
        // gap (bay bottom to row-0 top cap) on 8 px columns at scale 3.
        for (w, sh, safe, expectBadge) in [(375.0, 667.0, 0.0, false), (375.0, 812.0, 34.0, true)] {
            let body = SelectricLayout.phoneHeight(width: w, screenHeight: sh)
            let metrics = SelectricLayout(size: CGSize(width: w, height: body + safe), clearance: safe)
            let kb = SelectricLayout.Keybed(size: metrics.bed.size, sideKey: .language)
            XCTAssertEqual(kb.showsBadge, expectBadge)
            let chassis = SelectricChassisView()
            chassis.setHousing(.language)
            chassis.frame = CGRect(origin: .zero, size: metrics.casting.size)
            chassis.setGeometry(metrics, keybed: kb)
            chassis.layoutIfNeeded()
            let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 3
            let image = UIGraphicsImageRenderer(size: chassis.bounds.size, format: fmt).image { ctx in
                chassis.layer.render(in: ctx.cgContext)
            }
            let cg = try XCTUnwrap(image.cgImage)
            let pixels = try XCTUnwrap(cg.dataProvider?.data) as Data
            let width = cg.width, bpp = cg.bitsPerPixel / 8, stride = cg.bytesPerRow
            XCTAssertTrue(bpp == 4 || bpp == 3)
            let bayBottom = (metrics.bar.height + kb.bay.height) * 3
            let topCut = (metrics.bar.height + kb.keys[0].minY - 1.6 * (metrics.bar.height / 38)) * 3
            let rows = (Int(ceil(bayBottom))..<Int(ceil(topCut))).filter { Double($0) + 0.5 < topCut }
            XCTAssertGreaterThanOrEqual(rows.count, 3)
            let wx = Int(((kb.keys[0].maxX + kb.keys[1].minX) / 2 * 3).rounded())
            for (label, a) in [("left", 10), ("right", width - 18), ("web", wx - 4)] as [(String, Int)] {
                var means: [CGFloat] = []
                for y in rows {
                    var sum: CGFloat = 0
                    for x in a..<(a + 8) {
                        let o = y * stride + x * bpp
                        sum += CGFloat(pixels[o]) + CGFloat(pixels[o + 1]) + CGFloat(pixels[o + 2])
                    }
                    means.append(sum / CGFloat(8 * 3))
                }
                let maxJump = zip(means, means.dropFirst()).map { abs($1 - $0) }.max() ?? 0
                XCTAssertLessThanOrEqual(maxJump, 2.0, "\(label) margin jump \(maxJump) at width \(w)")
            }
        }
    }

    func testKeyPreviewStaysInsideTheContainerAndBelowTheBar() {
        for (width, height) in [(320.0, 216.0), (360, 299), (375, 312), (390, 324), (430, 357), (844, 190)] {
            let layout = SelectricLayout(size: CGSize(width: width, height: height), clearance: 0)
            let bed = SelectricLayout.Keybed(size: layout.bed.size)
            for slot in 0..<28 where slot != 19 {
                let face = bed.keys[slot].offsetBy(dx: 0, dy: layout.bar.maxY)
                let frame = SelectricLayout.keyPreviewFrame(key: face, containerWidth: width, barBottom: layout.bar.maxY)
                let name = "\(width)×\(height) slot \(slot)"
                XCTAssertGreaterThanOrEqual(frame.minX, 3 - 0.001, name)
                XCTAssertLessThanOrEqual(frame.maxX, width - 3 + 0.001, name)
                XCTAssertGreaterThanOrEqual(frame.minY, layout.bar.maxY - 0.001, name)
                XCTAssertLessThanOrEqual(frame.maxY, height, name)
                XCTAssertEqual(frame.width, max(1.3 * face.width, 40), accuracy: 0.001, name)
                XCTAssertGreaterThanOrEqual(frame.height, min(32, 1.15 * face.height) - 0.001, name)
                // 上方放得下时不盖住自己的键。
                if face.minY - layout.bar.maxY >= 32 { XCTAssertLessThanOrEqual(frame.maxY, face.minY + 0.001, name) }
            }
        }
    }

    func testKeyPreviewGivesUpGapThenHeightThenCoversItsKey() {
        func frame(room: CGFloat) -> CGRect {
            SelectricLayout.keyPreviewFrame(key: CGRect(x: 100, y: 40 + room, width: 34, height: 46),
                                            containerWidth: 390, barBottom: 40)
        }
        // 高 min(52, 1.15 × 46) = 52。
        XCTAssertEqual(frame(room: 60).minX, 94.9, accuracy: 0.001)
        XCTAssertEqual(frame(room: 60).minY, 44, "间距 4")
        XCTAssertEqual(frame(room: 60).height, 52)
        XCTAssertEqual(frame(room: 54).minY, 40)
        XCTAssertEqual(frame(room: 54).height, 52, "只收间距")
        XCTAssertEqual(frame(room: 40).height, 40, "间距收完再缩高")
        XCTAssertEqual(frame(room: 20).height, 32, "最低 32，盖住本键")
        XCTAssertEqual(frame(room: 20).minY, 40)
    }
}

/// R23：最后打出的字留在字球上是黑的。读的是交给渲染器的值。
final class SelectricInkRenderingTests: XCTestCase {
    private let element = SelectricElement(skin: .resolve("selectric"))
    private var clock: CFTimeInterval = 100
    private let t = 6, h = 20

    private func assertInk(_ slot: Int, _ amount: Float, _ message: String = "", line: UInt = #line) {
        XCTAssertEqual(element.renderedInk.slot, slot, message, line: line)
        XCTAssertEqual(element.renderedInk.amount, amount, message, line: line)
    }

    /// 按键区的顺序：选字、帽子触底时击打、逐帧推进到静止。返回途中各帧的墨量。
    @discardableResult
    private func type(_ key: String) -> [Float] {
        element.select(key, at: clock, duration: 0.108)
        var amounts = [element.renderedInk.amount]
        element.strike(at: clock + 0.05)
        for i in 1...60 {
            element.advance(to: clock + Double(i) / 120)
            amounts.append(element.renderedInk.amount)
        }
        clock += 1
        return amounts
    }

    func testStaysBlackAfterTheStrikeAndRenderingStops() {
        type("t")
        assertInk(t, 1)
        XCTAssertFalse(element.isAnimating, "静止时不再连续渲染")
        element.select("space", at: clock, duration: 0.108)
        assertInk(t, 1, "不打字的键不动它")
    }

    func testDifferentCharacterGreysAtOnceAndSameCharacterNeverFlickers() {
        type("t")
        let same = type("t")
        XCTAssertEqual(Set(same), [1])
        let other = type("h")
        XCTAssertEqual(other.first, 0, "球开始转时旧字变灰")
        XCTAssertEqual(element.renderedInk.slot, h)
        XCTAssertEqual(other.last, 1)
        XCTAssertEqual(other, other.sorted())
    }

    func testWithoutAStrikeTheCharacterIsBlackAtOnce() {
        element.select("t", at: clock, duration: 0)
        assertInk(t, 1)
    }

    func testReturnClearsAndBackspaceBlackensWhenAimed() {
        type("t")
        element.select("return", at: clock, duration: 0.108)
        element.advance(to: clock + 1)
        assertInk(-1, 0)
        type("h")
        element.backspace(context: "t", at: clock)
        XCTAssertEqual(element.renderedInk.slot, t)
        if !UIAccessibility.isReduceMotionEnabled { XCTAssertEqual(element.renderedInk.amount, 0, "球还没对准") }
        element.advance(to: clock + 1)
        assertInk(t, 1)
        element.backspace(context: "", at: clock + 2)
        element.advance(to: clock + 3)
        assertInk(-1, 0)
    }

    func testPageChangeHidesAndRestoresTheCharacter() {
        type("t")
        element.setPage(.numbers, animated: false)
        assertInk(-1, 0)
        element.setPage(.letters, animated: false)
        assertInk(t, 1)
        // 选中后在击打前被取消：从没打出来，换页回来也不黑。
        element.select("h", at: clock, duration: 0.108)
        element.setPage(.numbers, animated: false)
        element.setPage(.letters, animated: false)
        assertInk(h, 0)
    }
}

/// R25：深色键盘。外观由窗口传下来，相当于系统设置；「外观」设置经 `applyAppearance` 盖过它。
final class DarkKeyboardTests: XCTestCase {
    private let suite = "clothtype.tests.dark.\(UUID().uuidString)"
    private lazy var settings = KeyboardSettings(suiteName: suite)
    private let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 286))
    private let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 286))

    override func setUp() {
        window.addSubview(container)
        window.isHidden = false
    }
    override func tearDown() {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    }

    private func views<T: UIView>(_ type: T.Type, in root: UIView) -> [T] {
        root.subviews.flatMap { (($0 as? T).map { [$0] } ?? []) + views(type, in: $0) }
    }
    private var chassis: SelectricChassisView { views(SelectricChassisView.self, in: container)[0] }
    private var caps: [SelectricKeycapView] { views(SelectricKeycapView.self, in: container) }

    private func system(_ style: UIUserInterfaceStyle) {
        window.overrideUserInterfaceStyle = style
        window.layoutIfNeeded()
        container.layoutIfNeeded()
    }

    /// 象牙键帽中心的亮度，看实际换上的是哪一套图。
    private func keyBrightness() throws -> CGFloat {
        let cg = try XCTUnwrap(caps[0].frames.first?.cgImage)
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cg, in: CGRect(x: -cg.width / 2, y: -cg.height / 2, width: cg.width, height: cg.height))
        return CGFloat(Int(pixel[0]) + Int(pixel[1]) + Int(pixel[2])) / 765
    }

    private func assertDark(_ dark: Bool, _ message: String = "", line: UInt = #line) throws {
        XCTAssertEqual(chassis.housingURL?.path.contains("/dark/"), dark, message, line: line)
        if dark { XCTAssertLessThan(try keyBrightness(), 0.45, message, line: line) }
        else { XCTAssertGreaterThan(try keyBrightness(), 0.6, message, line: line) }
    }

    func testThemeTimesSystemModeDecidesTheArt() throws {
        for (theme, mode, dark) in [(KeyboardTheme.system, UIUserInterfaceStyle.light, false), (.system, .dark, true),
                                    (.light, .light, false), (.light, .dark, false),
                                    (.dark, .light, true), (.dark, .dark, true)] {
            settings.theme = theme
            container.applyAppearance(settings)
            system(mode)
            try assertDark(dark, "\(theme) × \(mode.rawValue)")
        }
    }

    func testSystemChangeWhileOpenSwapsAndDropsTheOtherSet() throws {
        system(.light)
        try assertDark(false)
        weak var light: UIImage?
        autoreleasepool {
            light = caps[0].frames.first
            system(.dark)
        }
        XCTAssertNil(light, "浅色键帽图已释放")
        try assertDark(true)
        system(.light)
        try assertDark(false)
    }

    func testPanelChangeShowsAtOnceAndKeepsTheTypedState() throws {
        system(.light)
        settings.language = .chinese
        PinyinEngineTests.engine?.reset()
        let buffer = TextBuffer()
        let controller = TypistKeyboardController(host: .inAppDemo, settings: settings,
                                                  pinyin: { PinyinEngineTests.engine })
        controller.attach(container: container, proxy: buffer)
        container.layoutIfNeeded()
        controller.handleKey("n")
        controller.handleKey("i")
        controller.handleKey("shift")
        let element = views(SelectricElement.self, in: container)[0]
        element.select("t", at: 0, duration: 0)
        container.layoutIfNeeded()
        func state() -> [String] {
            ["\(container.candidateBar.preedit) \(controller.engine.page) \(controller.engine.shift)",
             "\(element.superview?.frame ?? .zero) \(element.renderedInk.slot) \(element.renderedInk.amount)"]
        }
        let before = state()
        XCTAssertFalse(container.candidateBar.preedit.isEmpty)
        for (theme, dark) in [(KeyboardTheme.dark, true), (.light, false)] {
            container.onSettingsTap?()
            container.onTheme?(theme)
            window.layoutIfNeeded()
            container.layoutIfNeeded()
            try assertDark(dark, "面板改为 \(theme)")
            container.onSettingsTap?()
            container.layoutIfNeeded()
            XCTAssertEqual(state(), before)
        }
    }

    func testEveryLightArtHasADarkFileOfTheSameSize() throws {
        let skin = TypewriterSkin.selectric
        let light = try XCTUnwrap(skin.artwork("housing", extension: "png")).deletingLastPathComponent()
        let names = try FileManager.default.contentsOfDirectory(atPath: light.path)
            .filter { $0.hasSuffix(".png") && ($0.hasPrefix("key-") || $0.hasPrefix("housing")) }
        XCTAssertEqual(names.count, 12)
        for name in names {
            let a = try XCTUnwrap(UIImage(contentsOfFile: light.appendingPathComponent(name).path)?.cgImage)
            let b = try XCTUnwrap(UIImage(contentsOfFile: light.appendingPathComponent("dark/" + name).path)?.cgImage,
                                  "缺少深色版 " + name)
            XCTAssertEqual([a.width, a.height], [b.width, b.height], name)
        }
    }

    func testColourTable() {
        func hex(_ color: UIColor, _ style: UIUserInterfaceStyle) -> String {
            var (r, g, b, a) = (CGFloat.zero, CGFloat.zero, CGFloat.zero, CGFloat.zero)
            color.resolvedColor(with: .init(userInterfaceStyle: style)).getRed(&r, green: &g, blue: &b, alpha: &a)
            return String(format: "%02X%02X%02X/%.2f", Int((r * 255).rounded()), Int((g * 255).rounded()),
                          Int((b * 255).rounded()), a)
        }
        let table: [(UIColor, String, String)] = [
            (KeyboardColor.enamel, "C0B8AC/1.00", "212427/1.00"), (KeyboardColor.edge, "D9CDBF/1.00", "2A2E31/1.00"),
            (KeyboardColor.paper, "E1DCD2/1.00", "14171A/1.00"), (KeyboardColor.ink, "192932/1.00", "F3EBDC/1.00"),
            (KeyboardColor.preeditInk, "192932/0.75", "F3EBDC/0.75"),
            (KeyboardColor.disabledInk, "192932/0.65", "F3EBDC/0.65"),
            (KeyboardColor.highlight, "192932/0.11", "F3EBDC/0.14"), (KeyboardColor.lip, "FFFAE8/0.62", "6B7175/0.35"),
            (KeyboardColor.shade, "3B2917/1.00", "000000/1.00"),
            (KeyboardColor.letterLegend, "19292E/1.00", "F3EBDC/1.00"),
            (KeyboardColor.functionLegend, "F7F3EB/1.00", "F3EBDC/1.00"),
            (KeyboardColor.latchOn, "FF833D/1.00", "FF833D/1.00"), (KeyboardColor.latchOff, "172832/1.00", "0E161C/1.00"),
            (KeyboardColor.previewPlate, "EFE9DC/1.00", "5A6166/1.00"),
            (KeyboardColor.previewInk, "1B2A33/1.00", "F3EBDC/1.00"),
            (KeyboardColor.previewBorder, "2A3038/0.35", "000000/0.45"),
        ]
        for (color, light, dark) in table {
            XCTAssertEqual(hex(color, .light), light)
            XCTAssertEqual(hex(color, .dark), dark)
        }
    }
}
