import XCTest
import Metal

final class SelectricLayoutTests: XCTestCase {
    func testTypeballSoundFollowsRenderedContactAndRecoil() {
        for fps in [30, 60, 120] {
            var cues = SelectricStrikeCues()
            let events = (-2...fps).compactMap { cues.advance(to: Double($0) / Double(fps)) }
            XCTAssertEqual(events, [.ribbon, .impact, .spring])
        }
        var cues = SelectricStrikeCues()
        XCTAssertNil(cues.advance(to: -0.01))
        XCTAssertEqual(cues.advance(to: 0.019), .ribbon)
        XCTAssertEqual(cues.advance(to: SelectricMotion.contact), .impact)
        XCTAssertEqual(SelectricMotion.strike(SelectricMotion.contact), 1)
        XCTAssertGreaterThan(SelectricMotion.escapement, SelectricMotion.contact)
        XCTAssertLessThan(SelectricMotion.escapement, SelectricMotion.rebound)
        XCTAssertNil(cues.advance(to: 0.020))
        XCTAssertNil(cues.advance(to: 0.012))
        XCTAssertEqual(cues.advance(to: SelectricMotion.rebound), .spring)
        XCTAssertEqual(SelectricMotion.strike(SelectricMotion.rebound), -0.125)
    }

    func testStalledFrameAndSelectorTravel() {
        var cues = SelectricStrikeCues()
        XCTAssertEqual(cues.advance(to: 0.090), .impact)
        XCTAssertNil(cues.advance(to: 0.101))
        var stale = SelectricStrikeCues()
        XCTAssertNil(stale.advance(to: 0.191))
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
            let bounds = CGRect(origin: .zero, size: layout.bed.size)
            let column = 362.7 * (layout.bed.width / 390) / 9.88
            for secondRowCount in [9, 10] {
                let bed = SelectricLayout.Keybed(size: layout.bed.size, secondRowCount: secondRowCount)
                XCTAssertTrue(bounds.contains(bed.bay))
                XCTAssertNil(bed.hit(CGPoint(x: bed.bay.midX, y: bed.bay.midY)))
                XCTAssertEqual(bed.keys.count, 35)
                XCTAssertEqual(bed.secondRowCount, secondRowCount)
                XCTAssertEqual(bed.keys[34].isEmpty, secondRowCount == 9)
                XCTAssertEqual(bed.slotRanges[1], secondRowCount == 10
                               ? Array(10..<19) + [34] : Array(10..<19))
                for (index, key) in bed.keys.enumerated() where !key.isEmpty {
                    XCTAssertTrue(bounds.contains(key))
                    XCTAssertGreaterThan(key.minY, bed.bay.maxY)
                    XCTAssertFalse(bed.keys.prefix(index).contains(where: { $0.intersects(key) }))
                    for offset in [CGFloat(0.05), 0.5, 0.95] {
                        XCTAssertEqual(bed.hit(CGPoint(x: key.minX + offset * key.width, y: key.midY)), index)
                    }
                }
                if secondRowCount == 10 {
                    XCTAssertEqual(bed.keys[10].minX, bed.keys[0].minX, accuracy: 0.001)
                    XCTAssertEqual(bed.keys[34].minX - bed.keys[18].minX,
                                   bed.keys[1].minX - bed.keys[0].minX, accuracy: 0.001)
                    XCTAssertEqual(bed.keys[34].minY, bed.keys[10].minY, accuracy: 0.001)
                    XCTAssertEqual(bed.keys[34].height, bed.keys[10].height, accuracy: 0.001)
                    XCTAssertEqual(bed.keys[34].width, bed.keys[10].width, accuracy: 0.001)
                    XCTAssertTrue(bed.holds(34, at: CGPoint(x: bed.keys[34].midX, y: bed.keys[34].midY)))
                } else {
                    XCTAssertEqual(bed.keys[10].minX - bed.keys[0].minX, column / 2, accuracy: 0.001)
                    XCTAssertFalse(bed.holds(34, at: CGPoint(x: bed.keys[34].midX, y: bed.keys[34].midY)))
                }
            }
            let bed = SelectricLayout.Keybed(size: layout.bed.size)
            let left = bed.carriage(at: 0), right = bed.carriage(at: 1)
            XCTAssertEqual(left, bed.carriage(at: -1))
            XCTAssertEqual(right, bed.carriage(at: 2))
            let unit = min(bed.bay.height / 56, bed.bay.width / 368)
            // R48: the glass pane defines the travel and meets both ends of the bay opening.
            XCTAssertEqual(bed.pane(at: 0).minX, 0, accuracy: 0.001)
            XCTAssertEqual(bed.pane(at: 1).maxX, bed.bay.width, accuracy: 0.001)
            XCTAssertEqual(left.midX, bed.pane(at: 0).midX, accuracy: 0.001)
            XCTAssertEqual(right.midX, bed.pane(at: 1).midX, accuracy: 0.001)
            XCTAssertGreaterThan(bed.pane(at: 0).width, bed.elementFrame.width)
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

    // R69.3 左列是一摞独立键帽：竖屏 4 个，横屏 3 个且各对齐一行。
    func testNineKeyStripCaps() {
        for (size, safe, count) in [(CGSize(width: 390, height: 336), 34, 4), (CGSize(width: 694, height: 184), 0, 3)] {
            let layout = SelectricLayout(size: size, clearance: CGFloat(safe)).displayed()
            let bed = SelectricLayout.Keybed(size: layout.bed.size, compactLandscape: layout.landscapeCompact, nineKey: true)
            XCTAssertEqual(bed.stripCount, count)
            XCTAssertEqual(CGFloat(count) * bed.stripItem + CGFloat(count - 1) * bed.stripGap,
                           bed.strip.height, accuracy: 0.001)
            XCTAssertGreaterThanOrEqual(bed.stripItem + bed.stripGap, 33)
            if layout.landscapeCompact {
                for row in 0..<count {
                    let key = bed.keys[bed.slotRanges[row][0]]
                    XCTAssertEqual(bed.strip.minY + CGFloat(row) * (bed.stripItem + bed.stripGap), key.minY, accuracy: 0.001)
                    XCTAssertEqual(bed.stripItem, key.height, accuracy: 0.001)
                }
            }
        }
    }

    func testPortraitPitchSharesBayAndGapWithoutGrowingTotalHeight() {
        let phones: [(CGFloat, CGFloat, CGFloat)] = [
            (320, 568, 0), (360, 780, 34), (375, 667, 0), (375, 812, 34),
            (390, 844, 34), (412, 915, 34), (430, 932, 34)
        ]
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
            let maxPitch = ((71 + 4 * 52.5) * sy - (0.85 * min(sy, sx) * 56 + 3.5 * sy)) / 4
            // R61：矮屏首行让位给行距 51。
            let wanted = sy < 1 ? max(51, 52.5 * sy) : 52.5 * sy
            if pitch < wanted - 0.0001 {
                XCTAssertEqual(pitch, maxPitch, accuracy: 0.001, "width \(w)")
            } else {
                XCTAssertEqual(pitch, wanted, accuracy: 0.001)
            }
            if w == 390 { XCTAssertEqual(pitch, 52.5, accuracy: 0.001) }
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
                for secondRowCount in [9, 10] {
                    let bed = SelectricLayout.Keybed(size: size, sideKey: side ? .globe : .hidden,
                                                     secondRowCount: secondRowCount)
                    XCTAssertEqual(bed.usesVerticalBands, secondRowCount == 10)
                    XCTAssertEqual(bed.bay.minX, 11 * w / 390, accuracy: 0.0001)
                    XCTAssertEqual(bed.bay.width, 368 * w / 390, accuracy: 0.0001)
                    XCTAssertEqual(bed.bay.height, 56 * sy, accuracy: 0.0001)
                    XCTAssertEqual(bed.slotRanges, SelectricLayout.Keybed.slotRanges(secondRowCount: secondRowCount))
                    XCTAssertEqual(bed.slotRanges[3], [28, 32, 29, 30, 33, 31])
                    for r in 0..<4 {
                        XCTAssertEqual(bed.rows[r].height, 52.5 * sy, accuracy: 0.0001)
                        for slot in bed.slotRanges[r] where !bed.keys[slot].isEmpty {
                            XCTAssertEqual(bed.keys[slot].minY, (71 + CGFloat(r) * 52.5) * sy, accuracy: 0.0001)
                            XCTAssertEqual(bed.keys[slot].height, 43.5 * sy, accuracy: 0.0001)
                        }
                    }
                }
            }
        }
    }

    /// 底行视觉顺序：换页、逗号、地球、空格、句号、回车；无侧键时去掉地球、空格加宽。
    func testBottomRowOrderAndWidthsPerSideKey() {
        let globe = SelectricLayout.Keybed.globe, space = SelectricLayout.Keybed.space
        let comma = SelectricLayout.Keybed.comma, period = SelectricLayout.Keybed.period
        // 窄屏、常见竖屏、横屏、平板。
        for size in [CGSize(width: 320, height: 208), CGSize(width: 390, height: 286),
                     CGSize(width: 844, height: 171), CGSize(width: 1024, height: 340)] {
            let column = 362.7 * (size.width / 390) / 9.88, gap = column * 0.12
            for key in [SelectricSideKey.globe, .language, .hidden] {
                for secondRowCount in [9, 10] {
                    let bed = SelectricLayout.Keybed(size: size, sideKey: key, secondRowCount: secondRowCount)
                    let order = [28, comma, globe, space, period, 31]
                    let widths: [CGFloat] = key == .hidden
                        ? [1.4, 1.0, 0, 4.9, 1.0, 1.7] : [1.4, 1.0, 1.0, 3.9, 1.0, 1.7]
                    XCTAssertEqual(bed.keys.count, 35)
                    XCTAssertEqual(bed.keys[globe].isEmpty, key == .hidden)
                    XCTAssertEqual(bed.slotRanges[3], order)
                    XCTAssertFalse(bed.slotRanges[3].contains(34))
                    var x = (size.width - 10 * column) / 2
                    for (slot, width) in zip(order, widths) {
                        let face = bed.keys[slot]
                        if width == 0 {
                            XCTAssertTrue(face.isEmpty)
                        } else {
                            XCTAssertEqual(face.minX, x + gap / 2, accuracy: 0.001)
                            XCTAssertEqual(face.width, width * column - gap, accuracy: 0.001)
                            // 不比字母键窄；空格最宽。
                            XCTAssertGreaterThanOrEqual(face.width, bed.keys[0].width - 0.001)
                            if slot != space { XCTAssertGreaterThan(bed.keys[space].width, face.width) }
                            XCTAssertEqual(bed.hit(CGPoint(x: face.midX, y: face.midY)), slot)
                            XCTAssertTrue(bed.holds(slot, at: CGPoint(x: face.midX, y: size.height - 1)))
                        }
                        x += width * column
                    }
                    // 上三行与槽号不受侧键影响。
                    let regular = SelectricLayout.Keybed(size: size, secondRowCount: secondRowCount)
                    for slot in 0..<28 { XCTAssertEqual(bed.keys[slot], regular.keys[slot]) }
                    XCTAssertEqual(bed.keys[34], regular.keys[34])
                }
            }
        }
        XCTAssertNotEqual(SelectricLayout.Keybed(size: CGSize(width: 390, height: 286), secondRowCount: 9),
                          SelectricLayout.Keybed(size: CGSize(width: 390, height: 286), secondRowCount: 10))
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
            let expectedRect = SelectricLayout.Keybed.forDisplay(size: layout.bed.size).keys[31]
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

    func testNoSideKeyWidensTheSpaceBarOnEveryPage() {
        for size in [CGSize(width: 390, height: 286), CGSize(width: 320, height: 225),
                     CGSize(width: 844, height: 171), CGSize(width: 1024, height: 340)] {
            let globe = SelectricLayout.Keybed.globe, space = SelectricLayout.Keybed.space
            for language in InputLanguage.allCases {
                for page in KeyboardPage.allCases {
                    let keys = KeyboardLayout.rows(page: page, language: language).flatMap { $0 }
                    let secondRowCount = page == .letters ? 9 : 10
                    let regular = SelectricLayout.Keybed(size: size, secondRowCount: secondRowCount)
                    let wide = SelectricLayout.Keybed(size: size, sideKey: .hidden, secondRowCount: secondRowCount)
                    XCTAssertEqual(keys.count, secondRowCount == 10 ? 35 : 34)
                    XCTAssertEqual(keys[globe].id, FunctionKeyID.nextKeyboard)
                    XCTAssertEqual(keys[space].id, FunctionKeyID.space)
                    let expectedComma = page == .symbols ? "<"
                        : (page == .letters && language == .chinese ? "，" : ",")
                    let expectedPeriod = page == .symbols ? ">"
                        : (page == .letters && language == .chinese ? "。" : ".")
                    XCTAssertEqual(keys[SelectricLayout.Keybed.comma].id, expectedComma)
                    XCTAssertEqual(keys[SelectricLayout.Keybed.period].id, expectedPeriod)
                    if page != .letters {
                        XCTAssertEqual(keys[34].id, page == .numbers ? "/" : "\\")
                        XCTAssertEqual(wide.keys[34].minY, wide.keys[10].minY, accuracy: 0.001)
                        XCTAssertEqual(wide.hit(CGPoint(x: wide.keys[34].midX, y: wide.keys[34].midY)), 34)
                    } else {
                        XCTAssertTrue(wide.keys[34].isEmpty)
                    }
                    XCTAssertTrue(wide.keys[globe].isEmpty)
                    XCTAssertGreaterThan(wide.keys[space].width, regular.keys[space].width)
                    let bar = wide.keys[space]
                    for x in stride(from: bar.minX, through: bar.maxX, by: 1) {
                        XCTAssertEqual(wide.hit(CGPoint(x: x, y: bar.midY)), space)
                    }
                }
            }
        }
    }

    /// R26.1：地球最多一个；能切换语言时是中/英键。
    func testOneSideKeyAtMost() {
        XCTAssertEqual(SelectricSideKey(showsGlobe: true, showsLanguageKey: true), .language)
    }

    func testSideKeySocketStates() {
        XCTAssertEqual(SelectricSideKey(showsGlobe: true, showsLanguageKey: false), .globe)
        XCTAssertEqual(SelectricSideKey(showsGlobe: false, showsLanguageKey: true), .language)
        XCTAssertEqual(SelectricSideKey(showsGlobe: false, showsLanguageKey: false), .hidden)
        let globe = SelectricLayout.Keybed.globe, space = SelectricLayout.Keybed.space
        for size in [CGSize(width: 390, height: 286), CGSize(width: 844, height: 171)] {
            for key in [SelectricSideKey.globe, .language, .hidden] {
                let bed = SelectricLayout.Keybed(size: size, sideKey: key == .hidden ? .hidden : .globe)
                XCTAssertEqual(bed.keys[globe].isEmpty, key == .hidden)
                XCTAssertEqual(bed.hit(CGPoint(x: bed.keys[space].midX, y: bed.keys[space].midY)), space)
                // The socket left of the space bar stays touchable in every state.
                let socket = SelectricLayout.Keybed(size: size).keys[globe]
                // 无侧键时逗号在视觉第 2 位，原地球槽中心落在加宽的空格上。
                XCTAssertEqual(bed.hit(CGPoint(x: socket.midX, y: socket.midY)),
                               key == .hidden ? SelectricLayout.Keybed.space : globe)
            }
        }
    }

    func testCradleCameraAlignment() {
        let layout = SelectricLayout(size: CGSize(width: 390, height: 358), clearance: 34)
        let bed = SelectricLayout.Keybed(size: layout.bed.size)
        XCTAssertEqual(layout.bar.height, 38)
        XCTAssertEqual(bed.bay.size, CGSize(width: 368, height: 56))
        XCTAssertEqual(bed.bay.minX + bed.carriage(at: 0).midX, 52, accuracy: 0.001)
        XCTAssertEqual(bed.bay.minX + bed.carriage(at: 1.0 / 18).midX, 67.8889, accuracy: 0.001)
        XCTAssertEqual(bed.keys[0].midY + layout.bar.height, 130.75, accuracy: 0.001)
        XCTAssertEqual(bed.keys[30].midY + layout.bar.height, 288.25, accuracy: 0.001)
        // R60: the bottom row is 1.4, 1, 1, 3.9, 1, 1.7 columns.
        let column = 362.7 / 9.88
        XCTAssertEqual(bed.keys[30].midX, (390 - 10 * column) / 2 + 5.35 * column, accuracy: 0.001)
    }

    func testTypeWheelBandsAndHomes() {
        // R69.7 九宫格球排在最后：查找仍先用原来的四只球。
        XCTAssertEqual(TypeWheel.allCases, [.letters, .lowercase, .numbers, .symbols, .nineKey])
        XCTAssertEqual(TypeWheel.allCases.map(\.rawValue), ["letters", "lowercase", "numbers", "symbols", "nine-key"])
        let homes: [TypeWheel: String] = [.letters: "T", .lowercase: "t", .numbers: "5", .symbols: "%", .nineKey: "k"]
        let tables: [TypeWheel: [String]] = [
            .letters: ["1234RETYZUQW56", "7890FGHIJPOX,.", "?!#@VALKMNBCDS"],
            .lowercase: ["1234retyzuqw56", "7890fghijpox,.", "?!#@valkmnbcds"],
            .numbers: ["1234567890@#$_", "&-+()/*\"':;!?,", ".、“”1234567890"],
            .symbols: ["~`|•√π÷×§∆£¢€¥", "^°={}\\%©®™✓[]<", ">*「」‘’~`|•√π÷×"],
            .nineKey: [",.?!1abc2def3'", "ghi40jkl5mno6、", "pqrs7tuv8wxyz9"],
        ]
        for wheel in TypeWheel.allCases {
            XCTAssertEqual(wheel.bands.map(\.count), [14, 14, 14])
            XCTAssertEqual(wheel.bands.map { $0.joined() }, tables[wheel])
            XCTAssertEqual(wheel.home, homes[wheel])
            XCTAssertEqual(wheel.bands.flatMap { $0 }.contains(wheel.home), true)
        }
    }

    func testCharacterMapExactCasePositionsAndFirstMatch() throws {
        let t = try XCTUnwrap(SelectricCharacterMap("T", on: .letters))
        XCTAssertEqual([t.row, t.column, t.slot], [0, 6, 6])
        XCTAssertEqual(t.glyph, "T")
        let lowerT = try XCTUnwrap(SelectricCharacterMap("t", on: .lowercase))
        XCTAssertEqual([lowerT.row, lowerT.column, lowerT.slot], [0, 6, 6])
        XCTAssertNil(SelectricCharacterMap("t", on: .letters))
        XCTAssertNil(SelectricCharacterMap("T", on: .lowercase))
        XCTAssertNil(SelectricCharacterMap("z", on: .letters), "letters 球只有大写 Z")
        XCTAssertEqual(SelectricCharacterMap("Z", on: .letters)?.slot, 8)
        XCTAssertEqual(SelectricCharacterMap("z", on: .lowercase)?.slot, 8)

        // 重复填满字模的字符取 bands 里第一次出现的位置。
        XCTAssertEqual(SelectricCharacterMap("~", on: .symbols)?.slot, 0)
        XCTAssertEqual(SelectricCharacterMap("π", on: .symbols)?.row, 0)
        XCTAssertEqual(SelectricCharacterMap("π", on: .symbols)?.column, 5)
        XCTAssertEqual(SelectricCharacterMap("5", on: .numbers)?.slot, 4)
        XCTAssertEqual(SelectricCharacterMap("%", on: .symbols)?.slot, 20)

        for wheel in TypeWheel.allCases {
            for r in 0..<3 {
                for c in 0..<14 {
                    let glyph = wheel.bands[r][c]
                    var firstR = 0, firstC = 0
                    var found = false
                    for (rr, band) in wheel.bands.enumerated() {
                        if let cc = band.firstIndex(of: glyph) {
                            firstR = rr; firstC = cc; found = true; break
                        }
                    }
                    XCTAssertTrue(found)
                    let cell = try XCTUnwrap(SelectricCharacterMap(glyph, on: wheel))
                    XCTAssertEqual([cell.row, cell.column], [firstR, firstC], "\(wheel) \(glyph)")
                    XCTAssertEqual(cell.glyph, glyph)
                }
            }
        }
        let word = Array("TYPE").compactMap { SelectricCharacterMap(String($0), on: .letters) }
        XCTAssertEqual(word.map(\.slot), [6, 7, 23, 5])
    }

    func testCharacterMapDrumGeometryAndFullwidthFolding() throws {
        for (glyph, wheel) in [("T", TypeWheel.letters), ("t", .lowercase), ("(", .numbers), ("π", .symbols)] {
            let cell = try XCTUnwrap(SelectricCharacterMap(glyph, on: wheel))
            XCTAssertEqual(cell.slot, cell.row * 14 + cell.column)
            let angle = (Float(cell.column) - 6.5) * (2 * Float.pi / 14)
            let latitude = [29.5815625, -7.0625, -43.7065625][cell.row] * Double.pi / 180
            XCTAssertEqual(angle + cell.yaw, 0, accuracy: 0.0001)
            XCTAssertEqual(tan(Double(cell.tilt)), 0.975 * tan(latitude), accuracy: 0.0001)
        }

        let folds: [(String, String, TypeWheel)] = [
            ("，", ",", .numbers), ("，", ",", .letters), ("。", ".", .numbers),
            ("：", ":", .numbers), ("；", ";", .numbers), ("！", "!", .numbers), ("？", "?", .numbers),
            ("（", "(", .numbers), ("）", ")", .numbers), ("…", ".", .numbers), ("—", "-", .numbers),
            ("《", "<", .symbols), ("》", ">", .symbols), ("［", "[", .symbols), ("］", "]", .symbols),
            ("【", "[", .symbols), ("】", "]", .symbols),
        ]
        for (fullwidth, folded, wheel) in folds {
            let a = try XCTUnwrap(SelectricCharacterMap(fullwidth, on: wheel))
            let b = try XCTUnwrap(SelectricCharacterMap(folded, on: wheel))
            XCTAssertEqual([a.row, a.column], [b.row, b.column], fullwidth)
            XCTAssertEqual(a.glyph, folded)
        }
        XCTAssertEqual(SelectricCharacterMap("，", on: .letters)?.slot, 26)
        XCTAssertEqual(SelectricCharacterMap("（", on: .numbers)?.slot, 17)
        XCTAssertEqual(SelectricCharacterMap("《", on: .symbols)?.slot, 27)

        for invalid in ["", "ab", "，。", "ß", "'", "🙂"] {
            XCTAssertNil(SelectricCharacterMap(invalid, on: .letters), invalid)
        }
    }

    func testInkSelectsExactWheelGlyphsAndUppercasesLettersBall() {
        var ink = SelectricInk()
        XCTAssertNil(ink.cell(on: .letters))
        XCTAssertEqual(ink.select("t", on: .letters)?.glyph, "T")
        XCTAssertEqual(ink.select("t", on: .letters)?.slot, 6)
        XCTAssertEqual(ink.cell(on: .letters)?.glyph, "T")
        XCTAssertNil(ink.cell(on: .lowercase))
        XCTAssertEqual(ink.select("h", on: .letters)?.slot, 20)
        XCTAssertEqual(ink.select("H", on: .letters)?.glyph, "H")
        XCTAssertNil(ink.select("'", on: .letters), "letters 球没有撇号")
        XCTAssertEqual(ink.cell(on: .letters)?.glyph, "H")

        XCTAssertEqual(ink.select("t", on: .lowercase)?.glyph, "t")
        XCTAssertNil(ink.cell(on: .letters))
        XCTAssertNil(ink.select("T", on: .lowercase))
        XCTAssertEqual(ink.cell(on: .lowercase)?.glyph, "t", "查找失败保留上一次选择")

        XCTAssertEqual(ink.select("5", on: .numbers)?.slot, 4)
        XCTAssertNil(ink.cell(on: .lowercase))
        XCTAssertEqual(ink.select("#", on: .numbers)?.slot, 11)
        XCTAssertNil(ink.select("#", on: .symbols))
        XCTAssertEqual(ink.select("π", on: .symbols)?.glyph, "π")
        XCTAssertNil(ink.select("π", on: .numbers))
        XCTAssertEqual(ink.select("（", on: .numbers)?.glyph, "(")
        XCTAssertNil(ink.select("space", on: .letters))
        XCTAssertEqual(ink.cell(on: .numbers)?.glyph, "(")
    }

    func testExportedBandsMatchRuntimeLookup() throws {
        for wheel in TypeWheel.allCases {
            for r in 0..<3 {
                for c in 0..<14 {
                    let key = wheel.bands[r][c]
                    let cell = try XCTUnwrap(SelectricCharacterMap(key, on: wheel))
                    XCTAssertEqual(wheel.bands[cell.row][cell.column], key)
                }
            }
        }
    }

    func testBackspaceTracksContextExactCaseAndGivenWheel() {
        var ink = SelectricInk()
        _ = ink.select("e", on: .letters)
        for (text, glyph) in [("TYP", "P"), ("TY", "Y"), ("T", "T")] {
            XCTAssertEqual(ink.restore(before: text, on: .letters)?.glyph, glyph)
            XCTAssertEqual(ink.cell(on: .letters)?.glyph, glyph)
        }
        XCTAssertNil(ink.restore(before: "t", on: .letters), "退格查找不折大小写")
        XCTAssertNil(ink.cell(on: .letters), "查找失败清空墨痕")
        XCTAssertEqual(ink.restore(before: "t", on: .lowercase)?.glyph, "t")
        XCTAssertNil(ink.restore(before: "T", on: .lowercase))
        XCTAssertEqual(ink.restore(before: "，", on: .numbers)?.glyph, ",")
        XCTAssertEqual(ink.cell(on: .numbers)?.glyph, ",")
        XCTAssertNil(ink.cell(on: .letters))
        XCTAssertEqual(ink.restore(before: "，", on: .letters)?.glyph, ",")

        for context: String? in ["", nil, "word ", "🙂"] {
            _ = ink.select("t", on: .letters)
            XCTAssertNil(ink.restore(before: context, on: .letters))
            XCTAssertNil(ink.cell(on: .letters))
        }
        // 只读最后一个字符；letters 球上也有数字 5。
        XCTAssertEqual(ink.restore(before: "T5", on: .letters)?.glyph, "5")
        XCTAssertNil(ink.restore(before: "T5", on: .symbols), "symbols 球上没有数字 5")
        XCTAssertEqual(ink.restore(before: "T5", on: .numbers)?.glyph, "5")
    }

    func testMechanicalStopsAndRebound() {
        XCTAssertEqual(SelectricMotion.release(0), 1)
        XCTAssertEqual(SelectricMotion.release(0.68), -0.065, accuracy: 0.0001)
        XCTAssertEqual(SelectricMotion.release(1), 0)
        XCTAssertEqual(SelectricMotion.carriage(0), 0)
        XCTAssertGreaterThan(SelectricMotion.carriage(0.76), 1)
        XCTAssertEqual(SelectricMotion.carriage(1), 1)
        XCTAssertEqual(SelectricMotion.strike(0.020), 1)
        XCTAssertLessThan(SelectricMotion.strike(0.072), 0)
        XCTAssertEqual(SelectricMotion.strike(0.18), 0)
        XCTAssertEqual(SelectricMotion.ribbon(0.020), 1)
        XCTAssertEqual(SelectricMotion.ribbon(0.106), 0)
        XCTAssertEqual(SelectricMotion.ink(0), 0)
        XCTAssertEqual(SelectricMotion.ink(0.020), 1)
        XCTAssertEqual(SelectricMotion.ink(0.22), 1)
        XCTAssertGreaterThan(SelectricMotion.turn(0.8), 1)
        XCTAssertEqual(SelectricMotion.turn(1), 1)
    }




    func testCompressedGapBandsHaveNoEnamelSeam() throws {
        // SE has no room for the nameplate; 375x812 keeps it at a reduced gap. Measure the enamel
        // gap (bay bottom to row-0 top cap) on 8 px columns at scale 3.
        for (w, sh, safe, expectPlate) in [(375.0, 667.0, 0.0, false), (375.0, 812.0, 34.0, true)] {
            let body = SelectricLayout.phoneHeight(width: w, screenHeight: sh)
            let metrics = SelectricLayout(size: CGSize(width: w, height: body + safe), clearance: safe)
            let kb = SelectricLayout.Keybed(size: metrics.bed.size, sideKey: .language)
            XCTAssertEqual(kb.nameplate != nil, expectPlate)
            let chassis = SelectricChassisView()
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
                XCTAssertEqual(frame.size, SelectricLayout.keyPlateSize, name)
                // 上方放得下时不盖住自己的键。
                if face.minY - layout.bar.maxY >= 53 { XCTAssertEqual(frame.maxY, face.minY - 3, accuracy: 0.001, name) }
            }
        }
    }

    /// R57：避开玻璃窗一次移到较近一侧，放不下移另一侧，大小不变。
    func testKeyPlateShiftsBesideThePane() {
        func plate(keyX: CGFloat, pane: CGRect) -> CGRect {
            SelectricLayout.keyPreviewFrame(key: CGRect(x: keyX, y: 80, width: 34, height: 30),
                                            containerWidth: 390, barBottom: 0, pane: pane)
        }
        let middle = CGRect(x: 150, y: 0, width: 70, height: 60)
        XCTAssertEqual(plate(keyX: 250, pane: middle).minX, 245, "不相交不动")
        XCTAssertEqual(plate(keyX: 150, pane: middle).maxX, 150, "偏左移到左侧")
        XCTAssertEqual(plate(keyX: 190, pane: middle).minX, 220, "偏右移到右侧")
        let left = CGRect(x: 0, y: 0, width: 70, height: 60)
        XCTAssertEqual(plate(keyX: 3, pane: left).minX, 70, "左侧放不下移右侧")
        XCTAssertEqual(plate(keyX: 250, pane: middle).size, SelectricLayout.keyPlateSize)
        XCTAssertEqual(plate(keyX: 0, pane: .null).minX, 3, "左右至少留 3")
    }

    /// R55：时长随角距离；打断时位置与速度连续。
    func testTurnDurationAndCarriedVelocity() {
        XCTAssertEqual(SelectricMotion.turnDuration(0), 0.040, accuracy: 1e-9)
        XCTAssertEqual(SelectricMotion.turnDuration(.pi / 2), 0.055, accuracy: 1e-9)
        XCTAssertEqual(SelectricMotion.turnDuration(9), 0.070, accuracy: 1e-9)
        let h = 1e-6
        for u in [0.0, 0.3, 0.79, 0.9] {
            let numeric = (SelectricMotion.carriedTurn(u + h, delta: 1.4, carry: -0.6)
                           - SelectricMotion.carriedTurn(u, delta: 1.4, carry: -0.6)) / h
            XCTAssertEqual(numeric, SelectricMotion.carriedSlope(u, delta: 1.4, carry: -0.6), accuracy: 1e-3)
        }
        XCTAssertEqual(SelectricMotion.carriedTurn(0, delta: 1.4, carry: -0.6), 0)
        XCTAssertEqual(SelectricMotion.carriedSlope(0, delta: 1.4, carry: -0.6), -0.6, accuracy: 1e-9)
        XCTAssertEqual(SelectricMotion.carriedTurn(1, delta: 1.4, carry: -0.6), 1.4, accuracy: 1e-9)
    }

    /// R58：任何时刻都有一只球的中心在窗口中心 1.1 个半径内。
    func testExchangeNeverLeavesTheWindowEmpty() {
        XCTAssertEqual(SelectricMotion.exchange(0), 0)
        XCTAssertEqual(SelectricMotion.exchange(0.82), 1.03, accuracy: 1e-9)
        XCTAssertEqual(SelectricMotion.exchange(1), 1, accuracy: 1e-9)
        for i in 0...1000 {
            let e = SelectricMotion.exchange(Double(i) / 1000), d = SelectricMotion.exchangeSpacing
            XCTAssertLessThanOrEqual(min(abs(d * e), abs(d * (1 - e))), 1.1, "u \(Double(i) / 1000)")
        }
    }

    func testReadingStripUnmaskedAtRestAndCapsMeetMinimumHeight() {
        let seLayout = SelectricLayout(size: CGSize(width: 375, height: 280.14), clearance: 0).displayed()
        let seBed = SelectricLayout.Keybed.forDisplay(
            size: seLayout.bed.size, compactLandscape: seLayout.landscapeCompact, nineKey: true
        )
        XCTAssertEqual(seBed.stripCount, 4)
        XCTAssertGreaterThanOrEqual(seBed.stripItem, 33)
        let strip = ReadingStripView { SelectricKeycapView.makeStripCap(bank: nil) }
        strip.place(strip: seBed.strip, hitWidth: seBed.strip.width, item: seBed.stripItem,
                    gap: seBed.stripGap, count: seBed.stripCount, unit: 375 / 390, landscape: false)
        strip.layoutIfNeeded()
        XCTAssertNil(strip.layer.mask, "静止停在第 0 项时不应遮罩第 4 枚键帽（！）")
        let keyCaps = strip.subviews
            .filter { $0.accessibilityIdentifier?.hasPrefix("readings.") == true }
            .compactMap { $0.subviews.first as? SelectricKeycapView }
        XCTAssertGreaterThan(keyCaps.count, seBed.stripCount)
        for index in keyCaps.indices {
            XCTAssertEqual(keyCaps[index].isHidden, index >= seBed.stripCount,
                           "静止停在第 0 项时，第 \(index) 枚键帽可见性应避免探入底部投影区")
        }

        // 滚动离开整帽对齐位置时恢复边缘渐隐，并显示全部键帽用于平滑滚入。
        strip.setContentOffset(CGPoint(x: 0, y: 10), animated: false)
        strip.layoutIfNeeded()
        XCTAssertNotNil(strip.layer.mask)
        XCTAssertTrue(keyCaps.allSatisfy { !$0.isHidden })

        // 停在下一整帽对齐位置时再次移除遮罩，并隐藏可见窗口外（上下两侧）的键帽。
        strip.setContentOffset(CGPoint(x: 0, y: seBed.stripItem + seBed.stripGap), animated: false)
        strip.layoutIfNeeded()
        XCTAssertNil(strip.layer.mask)
        for index in keyCaps.indices {
            let expectedHidden = index < 1 || index >= 1 + seBed.stripCount
            XCTAssertEqual(keyCaps[index].isHidden, expectedHidden,
                           "停在第 1 项时，第 \(index) 枚键帽可见性应仅覆盖 [1, 1+count)")
        }
    }

    func testSwitchingFromFullToNineKeyRestylesSpecialKeycaps() throws {
        let keybed = SelectricKeybedView()
        let bedSize = CGSize(width: 390, height: 286)
        keybed.frame = CGRect(origin: .zero, size: bedSize)
        let fullKeys = KeyboardLayout.rows(page: .letters).flatMap { $0 }
        keybed.configure(fullKeys, secondRowCount: 9, nineKey: false)
        keybed.layoutIfNeeded()

        let nineKeys = KeyboardLayout.rows(page: .letters, language: .chinese, nineKey: true).flatMap { $0 }
        keybed.configure(nineKeys, secondRowCount: 9, nineKey: true)
        keybed.layoutIfNeeded()

        let caps = keybed.subviews.compactMap { $0 as? SelectricKeycapView }
        XCTAssertEqual(caps.count, 17)

        let dark = keybed.traitCollection.userInterfaceStyle == .dark
        let scale = min(3, max(1, keybed.traitCollection.displayScale > 0
                               ? keybed.traitCollection.displayScale : UIScreen.main.scale))
        let referenceBank = SelectricKeycapView.ArtworkBank(dark: dark, scale: scale)

        func capBytes(_ cap: SelectricKeycapView) throws -> Data {
            if cap.frame.isEmpty {
                cap.frame = CGRect(x: 0, y: 0, width: 46, height: 52)
                cap.layoutIfNeeded()
            }
            let imageView = try XCTUnwrap(cap.subviews.first as? UIImageView)
            let cg = try XCTUnwrap(imageView.image?.cgImage)
            return try XCTUnwrap(cg.dataProvider?.data) as Data
        }

        let ivoryBytes = try capBytes(SelectricKeycapView.makeCap(slot: 0, nineKey: true, bank: referenceBank))
        let navySlots: Set<Int> = [3, 7, 12, 13, 15]
        let enterSlot = 16

        for slot in caps.indices {
            let actual = try capBytes(caps[slot])
            let expected = try capBytes(SelectricKeycapView.makeCap(slot: slot, nineKey: true, bank: referenceBank))
            XCTAssertEqual(actual, expected, "slot \(slot) 键帽贴图应与 makeCap 一致")
            if navySlots.contains(slot) || slot == enterSlot {
                XCTAssertNotEqual(actual, ivoryBytes, "slot \(slot) 特殊键帽不应退化为普通象牙色")
            }
        }
    }
}

/// R23：最后打出的字留在字球上是黑的。读的是交给渲染器的值。
final class SelectricInkRenderingTests: XCTestCase {
    private let element = SelectricElement()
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

    /// R62.6 光标前是空白：球转到前一个字但不点亮，换球再换回也一样。
    func testCursorAfterWhitespaceAimsGrey() {
        element.showCursorCharacter(context: "t", at: clock)
        element.advance(to: clock + 1)
        assertInk(t, 1)
        element.showCursorCharacter(context: "th \n", at: clock + 2)
        element.advance(to: clock + 3)
        assertInk(-1, 0)
        element.setWheel(.numbers, animated: false, at: clock + 4)
        element.setWheel(.letters, animated: false, at: clock + 5)
        assertInk(-1, 0)
    }

    func testReturnClearsAndBackspaceBlackensWhenAimed() {
        type("t")
        element.select("return", at: clock, duration: 0.108)
        element.advance(to: clock + 1)
        assertInk(-1, 0)
        type("h")
        element.backspace(context: "T", at: clock)
        XCTAssertEqual(element.renderedInk.slot, t)
        if !UIAccessibility.isReduceMotionEnabled { XCTAssertEqual(element.renderedInk.amount, 0, "球还没对准") }
        element.advance(to: clock + 1)
        assertInk(t, 1)
        element.backspace(context: "", at: clock + 2)
        element.advance(to: clock + 3)
        assertInk(-1, 0)

        // 小写正文不会在 letters 球上恢复小写 t 的墨痕；换到 lowercase 球才能精确匹配。
        element.backspace(context: "t", at: clock + 4)
        element.advance(to: clock + 5)
        assertInk(-1, 0)
        element.setWheel(.lowercase, animated: false)
        element.backspace(context: "t", at: clock + 6)
        element.advance(to: clock + 7)
        assertInk(t, 1)
    }

    func testFixedLensMagnifiesCentreAndStaysPutDuringStrikeAndWheelChange() {
        let window = UIWindow(frame: UIScreen.main.bounds)
        let element = SelectricElement(preloadInBackground: false)
        let h: CGFloat = 180
        let w = h
        element.frame = CGRect(origin: .zero, size: CGSize(width: w, height: h))
        window.addSubview(element)
        window.isHidden = false
        defer { window.isHidden = true }
        element.setWheel(.lowercase, animated: false)
        element.select("d", at: CACurrentMediaTime(), duration: 0)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))

        XCTAssertEqual(element.renderedLensEnabled, 1)
        let t = CACurrentMediaTime()
        element.strike(at: t)
        element.advance(to: t + Double(SelectricMotion.contact))
        XCTAssertEqual(element.renderedLensEnabled, 1, "透镜固定在玻璃中心，击打时不动")

        element.showsLoupe = false
        XCTAssertEqual(element.renderedLensEnabled, 0, "关闭放大镜开关时透镜关闭")
        element.showsLoupe = true
        XCTAssertEqual(element.renderedLensEnabled, 1)

        // 密码框不选中任何字。
        element.secure = true
        XCTAssertEqual(element.renderedInk.slot, -1)
    }

    func testBallRendersAndInkLensAndSecondBallChangeThePicture() throws {
        let renderer = try XCTUnwrap(TypeballRenderer.shared)
        let side = 256
        func pixels() throws -> [UInt8] {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: TypeballRenderer.colorFormat, width: side, height: side, mipmapped: false)
            descriptor.usage = .renderTarget
            let target = try XCTUnwrap(renderer.device.makeTexture(descriptor: descriptor))
            let buffer = try XCTUnwrap(renderer.queue.makeCommandBuffer())
            element.encode(into: target, commandBuffer: buffer)
            buffer.commit()
            buffer.waitUntilCompleted()
            XCTAssertNil(buffer.error)
            var bytes = [UInt8](repeating: 0, count: side * side * 4)
            target.getBytes(&bytes, bytesPerRow: side * 4,
                            from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
            return bytes
        }
        func covered(_ bytes: [UInt8]) -> Int { stride(from: 3, to: bytes.count, by: 4).filter { bytes[$0] > 0 }.count }

        // 换球动画只在窗口里跑。
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.addSubview(element)
        window.isHidden = false
        defer { window.isHidden = true }
        element.setWheel(.lowercase, animated: false, at: clock)
        element.preview("d", at: clock, duration: 0)
        let plain = try pixels()
        XCTAssertGreaterThan(covered(plain), side * side / 2, "球应铺满大半个视图")
        element.finishPreview(commit: true, at: clock)
        let inked = try pixels()
        XCTAssertNotEqual(inked, plain, "墨色要进画面")
        element.showsLoupe = false
        XCTAssertNotEqual(try pixels(), inked, "放大镜要进画面")
        let single = covered(try pixels())
        element.setWheel(.numbers, animated: true, at: clock + 1)
        element.advance(to: clock + 1 + SelectricMotion.exchangeDuration / 2)
        XCTAssertEqual(element.ballOffsets.count, 2)
        XCTAssertGreaterThan(covered(try pixels()), single, "离场球要画出来")
    }

    func testSecureFieldParksBallAndNeverShowsOrRestoresItsLastDie() {
        element.setWheel(.lowercase, animated: false)
        XCTAssertTrue(element.select("a", at: clock, duration: 0))
        assertInk(SelectricCharacterMap("a", on: .lowercase)!.slot, 1)
        element.secure = true
        assertInk(-1, 0)
        XCTAssertFalse(element.select("b", at: clock + 2, duration: 0))
        element.backspace(context: "c", at: clock + 4)
        element.advance(to: clock + 5)
        assertInk(-1, 0)
        element.secure = false
        assertInk(-1, 0)
        XCTAssertTrue(element.select("d", at: clock + 6, duration: 0))
        assertInk(SelectricCharacterMap("d", on: .lowercase)!.slot, 1)
    }

    func testPreviewDoesNotLightDieBeforeCommitAndCancelRestoresPrevious() {
        element.setWheel(.lowercase, animated: false)
        element.select("t", at: clock, duration: 0)
        let tSlot = SelectricCharacterMap("t", on: .lowercase)!.slot
        assertInk(tSlot, 1)

        element.preview("h", at: clock + 1, duration: 0.108)
        let hSlot = SelectricCharacterMap("h", on: .lowercase)!.slot
        XCTAssertEqual(element.renderedInk.slot, hSlot)
        XCTAssertEqual(element.renderedInk.amount, 0, "未确认手动击打不提前亮字")

        element.finishPreview(commit: false, at: clock + 2)
        element.advance(to: clock + 3)
        assertInk(tSlot, 1, "取消预览恢复前一个亮字")

        element.preview("h", at: clock + 4, duration: 0)
        XCTAssertEqual(element.renderedInk.amount, 0)
        element.finishPreview(commit: true, at: clock + 4.1)
        assertInk(hSlot, 1, "确认预览后亮字")

        element.clearPrintedDie(at: clock + 5)
        element.advance(to: clock + 6)
        assertInk(-1, 0, "clearPrintedDie 清空选中字")
    }

    func testWheelChangeHidesAndRestoresTheCharacter() {
        type("t")
        element.setWheel(.numbers, animated: false)
        assertInk(-1, 0)
        element.setWheel(.letters, animated: false)
        assertInk(t, 1)

        // 在数字球上打出 5 后，最近一次墨痕属于数字球；回字母球时字母球不再带墨。
        element.setWheel(.numbers, animated: false)
        type("5")
        assertInk(4, 1)
        element.setWheel(.letters, animated: false)
        assertInk(-1, 0)
        element.setWheel(.numbers, animated: false)
        assertInk(4, 1)
    }

    func testAnimatedWheelExchangeNeedsWindowAndOffscreenIsImmediate() {
        let offscreen = SelectricElement()
        offscreen.setWheel(.numbers, animated: true)
        XCTAssertFalse(offscreen.isAnimating)
        XCTAssertEqual(offscreen.ballOffsets, [0])

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 286))
        let element = SelectricElement()
        element.frame = window.bounds
        window.addSubview(element)
        window.isHidden = false
        defer { window.isHidden = true }
        XCTAssertNotNil(element.window)

        let before = CACurrentMediaTime()
        element.setWheel(.numbers, animated: true)
        XCTAssertTrue(element.isAnimating)
        element.advance(to: before + 0.06)
        XCTAssertEqual(element.ballOffsets.count, 2)
        XCTAssertLessThan(element.ballOffsets[1], 0, "旧球往下出")
        XCTAssertGreaterThan(element.ballOffsets[0], 0, "新球从上进")
        element.advance(to: before + 0.5)
        XCTAssertFalse(element.isAnimating)
        XCTAssertEqual(element.ballOffsets, [0])
        assertInkOn(element, -1, 0, "换球落定后停在数字球首页字、未上墨")
        XCTAssertTrue(element.select("5", at: before + 0.6, duration: 0))
        assertInkOn(element, 4, 1)
    }

    private func assertInkOn(_ element: SelectricElement, _ slot: Int, _ amount: Float,
                             _ message: String = "", line: UInt = #line) {
        XCTAssertEqual(element.renderedInk.slot, slot, message, line: line)
        XCTAssertEqual(element.renderedInk.amount, amount, message, line: line)
    }
}

/// R25：深色键盘。外观由窗口传下来，相当于系统设置；「外观」设置经 `applyAppearance` 盖过它。
final class DarkKeyboardTests: XCTestCase {
    private let suite = "typeball.tests.dark.\(UUID().uuidString)"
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
                                                  pinyin: { $3(PinyinEngineTests.engine) })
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
            container.actions.onTheme?(theme)
            window.layoutIfNeeded()
            container.layoutIfNeeded()
            try assertDark(dark, "面板改为 \(theme)")
            container.onSettingsTap?()
            container.layoutIfNeeded()
            XCTAssertEqual(state(), before)
        }
    }

    func testEveryLightArtHasADarkFileOfTheSameSize() throws {
        let light = try XCTUnwrap(TypewriterSkin.artwork("housing", extension: "png")).deletingLastPathComponent()
        let names = try FileManager.default.contentsOfDirectory(atPath: light.path)
            .filter { $0.hasSuffix(".png") && ($0.hasPrefix("key-") || $0.hasPrefix("housing")) }
        XCTAssertEqual(names.count, 5) // R52 + 拆分：三条键帽、顶部 housing.png、素机身 housing-body.png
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
            (KeyboardColor.preeditInk, "192932/0.87", "F3EBDC/0.87"),
            (KeyboardColor.disabledInk, "192932/0.65", "F3EBDC/0.65"),
            (KeyboardColor.highlight, "192932/0.11", "F3EBDC/0.14"), (KeyboardColor.lip, "FFFAE8/0.62", "6B7175/0.35"),
            (KeyboardColor.shade, "3B2917/1.00", "000000/1.00"),
            (KeyboardColor.letterLegend, "19292E/1.00", "F3EBDC/1.00"),
            (KeyboardColor.functionLegend, "F7F3EB/1.00", "F3EBDC/1.00"),
            (KeyboardColor.spaceLegend, "3A464B/1.00", "D8D2C6/1.00"),
            (KeyboardColor.hintLegend, "465359/1.00", "D8D2C6/1.00"),
            (KeyboardColor.latchOn, "FF833D/1.00", "FF833D/1.00"), (KeyboardColor.latchOff, "172832/1.00", "0E161C/1.00"),
            (KeyboardColor.previewInk, "1B2A33/1.00", "F3EBDC/1.00"),
        ]
        for (color, light, dark) in table {
            XCTAssertEqual(hex(color, .light), light)
            XCTAssertEqual(hex(color, .dark), dark)
        }
    }
}

/// R26：地球图标键、空格上的语言名、空格两侧的逗号句号。
final class BottomRowTests: XCTestCase {
    private let suite = "typeball.tests.bottom.\(UUID().uuidString)"
    private lazy var settings = KeyboardSettings(suiteName: suite)
    private let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 286))
    private let buffer = TextBuffer()
    private var controller: TypistKeyboardController!
    private var keyboard: MechanicalKeyboardView { container.keyboardView }

    override func setUp() {
        PinyinEngineTests.engine?.reset()
        settings.language = .chinese
        controller = TypistKeyboardController(host: .inAppDemo, settings: settings,
                                              pinyin: { $3(PinyinEngineTests.engine) })
        container.showsLanguageKey = true
        controller.attach(container: container, proxy: buffer)
        container.layoutIfNeeded()
    }
    override func tearDown() {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    }

    private func views<T: UIView>(_ type: T.Type, in root: UIView) -> [T] {
        root.subviews.flatMap { (($0 as? T).map { [$0] } ?? []) + views(type, in: $0) }
    }
    private var caps: [SelectricKeycapView] { views(SelectricKeycapView.self, in: container) }
    private func label(_ slot: Int) -> UILabel { views(UILabel.self, in: caps[slot])[0] }
    private var spaceName: String? { label(SelectricLayout.Keybed.space).text }
    private var marks: [String?] { [label(SelectricLayout.Keybed.comma).text, label(SelectricLayout.Keybed.period).text] }
    private func elements(_ id: String) -> [UIAccessibilityElement] {
        (keyboard.accessibilityElements ?? []).compactMap { $0 as? UIAccessibilityElement }
            .filter { $0.accessibilityIdentifier == "mechanical.key.\(id)" }
    }
    private func field(_ type: UIKeyboardType) {
        buffer.keyboardType = type
        controller.synchronizeField()
        container.layoutIfNeeded()
    }

    func testLanguageNameFollowsKeySettingsAndField() {
        XCTAssertEqual(spaceName, "中文")
        XCTAssertEqual(marks, ["，", "。"])
        XCTAssertEqual(elements("space").first?.accessibilityLabel, "空格")
        controller.handleKey(FunctionKeyID.language)
        XCTAssertEqual(spaceName, "英文")
        XCTAssertEqual(marks, [",", "."])
        controller.handleKey(FunctionKeyID.numbers)
        XCTAssertEqual(spaceName, "英文", "每一页都写")
        controller.handleKey(FunctionKeyID.letters)
        settings.language = .chinese
        controller.reloadSettings()
        XCTAssertEqual(spaceName, "中文", "设置改语言")
        field(.emailAddress)
        XCTAssertEqual(spaceName, "英文", "换输入框")
        field(.default)
        XCTAssertEqual(spaceName, "中文")
    }

    func testLanguageKeyShowsTargetLanguageInscriptionWithoutGlobeIcon() {
        let cap = caps[SelectricLayout.Keybed.globe]
        XCTAssertEqual(label(SelectricLayout.Keybed.globe).text, "En")
        XCTAssertNil(views(UIImageView.self, in: cap).compactMap(\.image).first { $0.isSymbolImage })
        XCTAssertEqual(elements("language").first?.accessibilityValue, "中文")
        controller.handleKey(FunctionKeyID.language)
        container.layoutIfNeeded()
        XCTAssertEqual(label(SelectricLayout.Keybed.globe).text, "中")
        XCTAssertNil(views(UIImageView.self, in: cap).compactMap(\.image).first { $0.isSymbolImage })
        XCTAssertEqual(elements("language").first?.accessibilityValue, "英文")
        XCTAssertTrue(elements("nextKeyboard").isEmpty)
        XCTAssertTrue(keyboard.inputModeButton.isHidden)
    }

    func testCommaAndStopInChineseEnglishAndAfterPinyin() throws {
        try XCTSkipIf(PinyinEngineTests.engine == nil)
        let zhBottom = controller.engine.rows(language: .chinese, composing: false)[3]
        XCTAssertEqual([zhBottom[4].id, zhBottom[5].id], ["，", "。"])
        controller.handleKey(zhBottom[4].id)
        controller.handleKey(zhBottom[5].id)
        XCTAssertEqual(buffer.text, "，。")
        controller.handleKey("n")
        controller.handleKey("i")
        controller.handleKey("，")
        XCTAssertTrue(buffer.text.hasSuffix("，") && buffer.text.count == 4, "首选上屏后接逗号：\(buffer.text)")
        for type in [UIKeyboardType.default, .emailAddress, .URL] {
            buffer.text = ""
            settings.language = .english
            controller.reloadSettings()
            field(type)
            let enBottom = controller.engine.rows(language: .english, composing: false)[3]
            controller.handleKey(enBottom[4].id)
            controller.handleKey(enBottom[5].id)
            XCTAssertEqual(buffer.text, ",.", "\(type.rawValue)")
        }
    }

    func testChineseNumbersHalfwidthMarksAndFullwidthLetterMarks() {
        settings.language = .chinese
        controller.reloadSettings()
        controller.handleKey(FunctionKeyID.numbers)
        container.layoutIfNeeded()
        XCTAssertEqual(marks, [",", "."])
        controller.handleKey(",")
        controller.handleKey(".")
        XCTAssertEqual(buffer.text, ",.", "数字页的半角逗号句号不参与全角转换")
    }

    /// R26.1：网址、邮箱框照旧可以只切当前框的语言，读屏的长按动作只在键盘扩展里有。
    func testLanguageKeyTapAndLongPressPerFieldType() {
        var switches = 0
        for host in [TypistKeyboardController.Host.inAppDemo, .keyboardExtension] {
            let controller = TypistKeyboardController(host: host, settings: settings, pinyin: { $3(PinyinEngineTests.engine) })
            // 试打页不给切换键盘的动作。
            if host == .keyboardExtension { controller.switchKeyboard = { switches += 1 } }
            controller.attach(container: container, proxy: buffer)
            for type in [UIKeyboardType.default, .emailAddress, .URL] {
                settings.language = .chinese
                buffer.keyboardType = type
                controller.synchronizeField(force: true)
                container.layoutIfNeeded()
                let forced = type != .default
                XCTAssertEqual(spaceName, forced ? "英文" : "中文")
                controller.handleKey(FunctionKeyID.language)
                XCTAssertEqual(spaceName, forced ? "中文" : "英文")
                XCTAssertEqual(settings.language, forced ? .chinese : .english)
                let action = elements("language").first?.accessibilityCustomActions?.first
                XCTAssertEqual(action?.name, host == .keyboardExtension ? "切换键盘" : nil)
                if let action { XCTAssertEqual(action.actionHandler?(action), true) }
            }
        }
        XCTAssertEqual(switches, 3)
    }

    /// 语言键关掉、系统要求地球键时，同一位置是系统地球键。
    func testSystemGlobeTakesTheSameSeat() {
        container.showsLanguageKey = false
        container.layoutIfNeeded()
        XCTAssertTrue(elements("language").isEmpty)
        XCTAssertFalse(keyboard.inputModeButton.isHidden)
        let frame = SelectricLayout.Keybed(size: keyboard.bounds.size, sideKey: .globe).keys[SelectricLayout.Keybed.globe]
        XCTAssertEqual(keyboard.inputModeButton.frame.midX, frame.midX, accuracy: 1)
    }

    /// 槽 34 是数字/符号页第二排第 10 个视觉键；与底行逗号各自落在自己的槽位上。
    func testAppendedRowKeyAndBottomCommaTouchTheirOwnSlots() {
        settings.language = .english
        controller.reloadSettings()
        controller.handleKey(FunctionKeyID.numbers)
        container.layoutIfNeeded()
        XCTAssertEqual(SelectricLayout.Keybed.secondRowCount(for: keyboard.rows), 10)
        XCTAssertEqual(caps.count, 35)
        XCTAssertFalse(caps[34].isHidden)

        let slash = elements("/"), comma = elements(",")
        XCTAssertEqual(slash.count, 1)
        XCTAssertEqual(comma.count, 1)
        let targets = [(34, slash[0]), (SelectricLayout.Keybed.comma, comma[0])]
        for (index, (slot, element)) in targets.enumerated() {
            let frame = element.accessibilityFrameInContainerSpace
            let touch = BottomRowTouch()
            touch.point = CGPoint(x: frame.midX, y: frame.midY)
            keyboard.touchesBegan([touch], with: nil)
            XCTAssertEqual(keyboard.keyPreviews.filter { !$0.isHidden }.count, 1)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))
            let other = index == 0 ? SelectricLayout.Keybed.comma : 34
            // R52：第 i 帧按下深度 i/9，第 0 帧是静止位置。
            XCTAssertGreaterThan(caps[slot].frameIndex, 0)
            XCTAssertEqual(caps[other].frameIndex, 0)
            keyboard.touchesEnded([touch], with: nil)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.4))
        }
        XCTAssertEqual(buffer.text, "/,")
    }

    func testBottomLabelsCap34AndVisualAccessibilityOrder() throws {
        settings.language = .english
        settings.holdForSymbols = true
        controller.reloadSettings()
        container.layoutIfNeeded()

        func keyHints(_ slot: Int) -> [UILabel] {
            views(UILabel.self, in: caps[slot]).filter { $0.accessibilityIdentifier == "key.hint" }
        }

        // 字母页：无槽 34 可见键帽；英文 k 的长按提示是 (。
        XCTAssertEqual(SelectricLayout.Keybed.secondRowCount(for: keyboard.rows), 9)
        XCTAssertTrue(caps[34].isHidden)
        XCTAssertEqual(keyHints(17).first?.text, "(")

        // 中文符号页：底行 < > 与槽 34 的 \，非字母页也有长按提示与读屏动作。
        settings.language = .chinese
        controller.reloadSettings()
        controller.handleKey(FunctionKeyID.symbols)
        container.layoutIfNeeded()
        XCTAssertEqual(SelectricLayout.Keybed.secondRowCount(for: keyboard.rows), 10)
        XCTAssertFalse(caps[34].isHidden)
        XCTAssertEqual(label(28).text, "返回")
        XCTAssertEqual(label(19).text, "?123")
        XCTAssertEqual(label(32).text, "<")
        XCTAssertEqual(label(33).text, ">")
        XCTAssertEqual(label(34).text, "\\")
        XCTAssertEqual(keyHints(32).first?.text, "《")
        XCTAssertEqual(keyHints(33).first?.text, "》")
        let ltActions = elements("<").first?.accessibilityCustomActions?.map(\.name)
        XCTAssertEqual(ltActions, ["输入 《"])

        // 中文数字页底行回字母键写「返回」，槽 34 是 /；读屏按视觉顺序排列。
        controller.handleKey(FunctionKeyID.numbers)
        container.layoutIfNeeded()
        XCTAssertEqual(label(28).text, "返回")
        XCTAssertEqual(label(34).text, "/")
        let bottomIDs = [
            "mechanical.key.letters", "mechanical.key.,", "mechanical.key.language",
            "mechanical.key.space", "mechanical.key..", "mechanical.key.return",
        ]
        let seenBottom = (keyboard.accessibilityElements ?? [])
            .compactMap { $0 as? UIAccessibilityElement }
            .compactMap(\.accessibilityIdentifier)
            .filter { bottomIDs.contains($0) }
        XCTAssertEqual(seenBottom, bottomIDs)
        let allIDs = (keyboard.accessibilityElements ?? [])
            .compactMap { $0 as? UIAccessibilityElement }
            .compactMap(\.accessibilityIdentifier)
        let closeParen = try XCTUnwrap(allIDs.firstIndex(of: "mechanical.key.）"))
        XCTAssertEqual(allIDs[closeParen + 1], "mechanical.key./")

        // 回到英文数字页验证返回键面是 ABC。
        settings.language = .english
        controller.reloadSettings()
        container.layoutIfNeeded()
        XCTAssertEqual(label(28).text, "ABC")
    }

    func testHoldHintContrastOnLetterCaps() throws {
        let window = UIWindow(frame: container.bounds)
        window.addSubview(container)
        window.isHidden = false
        defer { window.isHidden = true }
        for style in [UIUserInterfaceStyle.light, .dark] {
            window.overrideUserInterfaceStyle = style
            window.layoutIfNeeded()
            container.layoutIfNeeded()
            let ink = luminance(KeyboardColor.hintLegend.resolvedColor(with: .init(userInterfaceStyle: style)))
            for slot in [0, 10] {
                for frame in [1, 9] {
                    let face = try faceLuminance(try XCTUnwrap(caps[slot].frames[frame].cgImage))
                    let ratio = (max(ink, face) + 0.05) / (min(ink, face) + 0.05)
                    XCTAssertGreaterThanOrEqual(ratio, 3, "\(style.rawValue) slot \(slot) frame \(frame)")
                }
            }
        }
    }

    func testLanguageNameContrastAtRestAndPressed() throws {
        let window = UIWindow(frame: container.bounds)
        window.addSubview(container)
        window.isHidden = false
        defer { window.isHidden = true }
        for style in [UIUserInterfaceStyle.light, .dark] {
            window.overrideUserInterfaceStyle = style
            window.layoutIfNeeded()
            container.layoutIfNeeded()
            let text = label(SelectricLayout.Keybed.space)
            XCTAssertEqual(text.textColor, KeyboardColor.spaceLegend)
            XCTAssertLessThan(text.font.pointSize, label(0).font.pointSize)
            let ink = luminance(KeyboardColor.spaceLegend.resolvedColor(with: .init(userInterfaceStyle: style)))
            for frame in [1, 9] {
                let face = try faceLuminance(try XCTUnwrap(caps[SelectricLayout.Keybed.space].frames[frame].cgImage))
                let ratio = (max(ink, face) + 0.05) / (min(ink, face) + 0.05)
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(style.rawValue) frame \(frame)")
            }
        }
    }

    private func luminance(_ color: UIColor) -> CGFloat {
        var (r, g, b, a) = (CGFloat.zero, CGFloat.zero, CGFloat.zero, CGFloat.zero)
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        let c = [r, g, b].map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
    }

    /// 键面中部的平均色。
    private func faceLuminance(_ image: CGImage) throws -> CGFloat {
        let middle = CGRect(x: image.width * 3 / 10, y: image.height * 3 / 10,
                            width: image.width * 4 / 10, height: image.height * 3 / 10)
        let face = try XCTUnwrap(image.cropping(to: middle))
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.interpolationQuality = .medium
        context.draw(face, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return luminance(UIColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
                                 blue: CGFloat(pixel[2]) / 255, alpha: 1))
    }
}

private final class BottomRowTouch: UITouch {
    var point = CGPoint.zero
    override func location(in view: UIView?) -> CGPoint { point }
}

/// R48–R51 对齐测试：汉字首字母、光标指字、横屏紧凑布局、竖屏压矮开口、第三格撤销。
final class SlidingWindowAlignmentTests: XCTestCase {
    func testPinyinInitialForHanziAndOthers() {
        func of(_ text: String) -> Character? { PinyinInitial.of(text.unicodeScalars.first!) }
        XCTAssertEqual(of("打"), "D")
        XCTAssertEqual(of("好"), "H")
        XCTAssertTrue(("A"..."Z").contains(of("重") ?? " "))
        XCTAssertTrue(("A"..."Z").contains(of("长") ?? " "))
        for other in ["😀", "a", "，", "1"] {
            XCTAssertNil(of(other), other)
        }
    }

    func testCursorCharacterLookupOnActiveWheel() {
        var ink = SelectricInk()
        func glyph(_ before: String?, _ wheel: TypeWheel = .lowercase) -> String? {
            ink.point(before: before, on: wheel) { $0 == "打".unicodeScalars.first ? "D" : nil }?.glyph
        }
        XCTAssertEqual(glyph("A"), "a")
        XCTAssertEqual(glyph("d", .letters), "D")
        XCTAssertEqual(glyph("打"), "d")
        XCTAssertEqual(glyph("好，", .numbers), ",")
        for rest in [nil, "", " \n", "😀", "✓", "😀 "] as [String?] {
            XCTAssertNil(glyph(rest), rest ?? "nil")
            XCTAssertNil(ink.cell(on: .lowercase))
        }
        // R62.6 空白后指向前一个可见字符，不点亮。
        for rest in ["a ", "a\n"] {
            XCTAssertEqual(glyph(rest), "a")
            XCTAssertFalse(ink.lit(on: .lowercase))
        }
        XCTAssertEqual(glyph("x"), "x")
        XCTAssertTrue(ink.lit(on: .lowercase))
        XCTAssertEqual(ink.cell(on: .lowercase)?.glyph, "x")
    }

    func testTallPhoneLandscapeGivesRowFortyAndAlignsBayWithPKey() {
        let raw = SelectricLayout(size: CGSize(width: 821, height: 190), clearance: 0)
        XCTAssertTrue(raw.landscapeCompact)
        let layout = raw.displayed()
        let bed = SelectricLayout.Keybed.forDisplay(size: layout.bed.size, compactLandscape: true)
        XCTAssertEqual(bed.bay.height, 40, accuracy: 0.01)
        XCTAssertEqual(bed.candidateSlot.width, bed.bay.width, accuracy: 0.001)
        XCTAssertEqual(bed.elementFrame.height,
                       SelectricLayout.Keybed.elementRadius * SelectricLayout.Keybed.cameraSpan * bed.bay.height / 56,
                       accuracy: 0.001)
        XCTAssertEqual(bed.keys[10].minY - bed.keys[0].minY, 35.5, accuracy: 0.01)
        XCTAssertEqual(layout.bar.maxY, 44, accuracy: 0.01)
    }

    func testDockedPortraitPaperClearanceUsesScreenPoints() {
        let phones: [(width: CGFloat, screenHeight: CGFloat, safe: CGFloat)] = [
            (320, 568, 0), (375, 667, 0), (390, 844, 34), (440, 956, 34),
        ]
        for phone in phones {
            let height = SelectricLayout.phoneHeight(width: phone.width, screenHeight: phone.screenHeight) + phone.safe
            let layout = SelectricLayout(size: CGSize(width: phone.width, height: height), clearance: phone.safe)
            let barHeight = layout.bar.height
            let paper = SelectricLayout.candidatePaper(barHeight: barHeight, dockedPhonePortrait: true)
            let clearance = paper.minY * barHeight / 38
            XCTAssertGreaterThanOrEqual(clearance, 4.5 - 0.001)
            XCTAssertLessThanOrEqual(clearance, 6)
            XCTAssertEqual(paper.midY, 19, accuracy: 0.001)
            XCTAssertEqual(SelectricLayout.candidatePaper(barHeight: barHeight, dockedPhonePortrait: false),
                           SelectricLayout.artworkCandidatePaper)
        }
    }

    func testCompactLandscapeKeybedKeepsProportionsAndBallInsideBay() {
        for (w, h, safe) in [(844, 190, 12), (952, 214, 24), (740, 180, 0), (568, 160, 0)] as [(CGFloat, CGFloat, CGFloat)] {
            let raw = SelectricLayout(size: CGSize(width: w, height: h), clearance: safe)
            XCTAssertTrue(raw.landscapeCompact)
            let layout = raw.displayed()
            let bed = SelectricLayout.Keybed.forDisplay(size: layout.bed.size, sideKey: .globe, secondRowCount: 9,
                                                        compactLandscape: layout.landscapeCompact)
            XCTAssertTrue(bed.compactLandscape)
            XCTAssertNil(bed.nameplate)
            XCTAssertTrue(bed.usesVerticalBands)
            let slot = bed.candidateSlot
            XCTAssertEqual(bed.keys[9].maxX, bed.bay.maxX, accuracy: 0.01)
            XCTAssertEqual(slot.width, bed.bay.width, accuracy: 0.001)
            XCTAssertEqual(bed.elementFrame.height,
                           SelectricLayout.Keybed.elementRadius * SelectricLayout.Keybed.cameraSpan * bed.bay.height / 56,
                           accuracy: 0.001)
            XCTAssertEqual(bed.pane(at: 0).minX, 0, accuracy: 0.001)
            XCTAssertEqual(bed.pane(at: 1).maxX, bed.bay.width, accuracy: 0.001)
            XCTAssertEqual(bed.keys[0].minX, slot.minX, accuracy: 0.01)
            XCTAssertEqual(bed.bay.minX - 6, slot.maxX, accuracy: 0.01)
            XCTAssertEqual(bed.bay.height, slot.height, accuracy: 0.01)
            XCTAssertEqual(layout.bar.maxY, layout.bed.minY + bed.bay.maxY, accuracy: 0.01)
            XCTAssertGreaterThanOrEqual(slot.width, 200)
            XCTAssertGreaterThanOrEqual(bed.bay.minX, 0)
            XCTAssertLessThanOrEqual(bed.bay.maxX, layout.bed.width + 0.01)
            XCTAssertLessThan(bed.bay.maxY, bed.keys[0].minY)
            XCTAssertLessThanOrEqual(bed.keys[31].maxY, layout.bed.height + 0.01)
            for f in [CGFloat(0), 0.5, 1] {
                let c = bed.carriage(at: f), e = bed.elementFrame
                XCTAssertGreaterThanOrEqual(c.minY + e.minY, bed.bay.minY - 0.001)
                XCTAssertLessThanOrEqual(c.minY + e.minY + e.height, bed.bay.maxY + 0.001)
            }
        }
    }

    /// R61 390 × 286 基准键床：裁矮后开口 48、首行 63、行距 54.5、键高 45.5、末行底 272；裁前 56、71、52.5、43.5、272。
    func testReferenceRowsAndNameplate() {
        let size = CGSize(width: 390, height: 286)
        for (bed, bay, first, pitch) in [(SelectricLayout.Keybed.forDisplay(size: size), 48.0, 63.0, 54.5),
                                         (SelectricLayout.Keybed(size: size), 56.0, 71.0, 52.5)] as [(SelectricLayout.Keybed, CGFloat, CGFloat, CGFloat)] {
            XCTAssertEqual(bed.bay.height, bay, accuracy: 0.001)
            XCTAssertEqual(bed.keys[0].minY, first, accuracy: 0.001)
            for r in 0..<4 { XCTAssertEqual(bed.rows[r].height, pitch, accuracy: 0.001) }
            for slot in [0, 10, 19, 30] { XCTAssertEqual(bed.keys[slot].height, pitch - 9, accuracy: 0.001) }
            XCTAssertEqual(bed.keys[31].maxY, 272, accuracy: 0.001)
            let plate = bed.nameplate
            XCTAssertEqual(plate?.width ?? 0, 152.0 / 3, accuracy: 0.001)
            XCTAssertEqual(plate?.height ?? 0, 29.0 / 3, accuracy: 0.001)
            XCTAssertEqual(plate?.midX ?? 0, 195, accuracy: 0.001)
            XCTAssertEqual(plate?.midY ?? 0, (bay + first) / 2, accuracy: 0.001)
        }
    }

    /// R61：小牌在开口与首行之间，不压开口和键，不挡点击；矮屏与横屏没有。
    func testNameplateSitsInTheGapAndNeverBlocksATouch() {
        for (w, screenH, safe, expected) in [(320, 568, 0, false), (360, 780, 34, false), (375, 667, 0, false),
                                             (375, 812, 34, true), (390, 844, 34, true), (412, 915, 34, true),
                                             (430, 932, 34, true), (440, 956, 34, true)] as [(CGFloat, CGFloat, CGFloat, Bool)] {
            let size = SelectricLayout(size: CGSize(width: w, height: SelectricLayout.phoneHeight(width: w, screenHeight: screenH) + safe), clearance: safe).bed.size
            checkNameplate(SelectricLayout.Keybed.forDisplay(size: size), expected: expected, "\(w)x\(screenH)")
        }
        for (w, h, safe, expected) in [(768, 340, 20, true), (1024, 360, 20, true), (1366, 394, 20, true),
                                       (844, 190, 12, false), (568, 160, 0, false)] as [(CGFloat, CGFloat, CGFloat, Bool)] {
            let size = SelectricLayout(size: CGSize(width: w, height: h), clearance: safe).displayed().bed.size
            checkNameplate(SelectricLayout.Keybed.forDisplay(size: size, compactLandscape: h < 215 ? true : nil),
                           expected: expected, "\(w)x\(h)")
        }
    }

    private func checkNameplate(_ bed: SelectricLayout.Keybed, expected: Bool, _ name: String) {
        XCTAssertEqual(bed.nameplate != nil, expected, name)
        guard let plate = bed.nameplate else { return }
        XCTAssertGreaterThan(plate.minY, bed.bay.maxY, name)
        XCTAssertLessThan(plate.maxY, bed.keys[0].minY, name)
        XCTAssertFalse(bed.keys.contains { !$0.isEmpty && $0.intersects(plate) }, name)
        XCTAssertTrue((0..<10).contains(bed.hit(CGPoint(x: plate.midX, y: plate.midY)) ?? -1), name)
    }

    func testDisplayedPortraitPhoneTrimsBayIntoTallerRows() {
        for (w, screenH, safe) in [(320, 568, 0), (360, 780, 34), (390, 844, 34), (430, 932, 34)] as [(CGFloat, CGFloat, CGFloat)] {
            let size = SelectricLayout(size: CGSize(width: w, height: SelectricLayout.phoneHeight(width: w, screenHeight: screenH) + safe), clearance: safe).bed.size
            let full = SelectricLayout.Keybed(size: size)
            let bed = SelectricLayout.Keybed.forDisplay(size: size)
            XCTAssertEqual(bed.bay.height, full.bay.height * 48 / 56, accuracy: 0.001)
            XCTAssertEqual(bed.elementFrame, full.elementFrame)
            XCTAssertEqual(bed.keys[31].maxY, full.keys[31].maxY, accuracy: 0.001)
            for slot in [0, 10, 19, 30] { XCTAssertGreaterThan(bed.keys[slot].height, full.keys[slot].height) }
            let centre = bed.carriage(at: 0.5).minY + bed.elementFrame.midY
            XCTAssertEqual(centre, bed.bay.height / 2, accuracy: 0.001)
            XCTAssertLessThanOrEqual(0.56 * bed.elementFrame.width / SelectricLayout.Keybed.cameraSpan, bed.bay.height / 2)
        }
        for (w, h, safe) in [(844, 190, 12), (768, 340, 20), (1366, 394, 20)] as [(CGFloat, CGFloat, CGFloat)] {
            let size = SelectricLayout(size: CGSize(width: w, height: h), clearance: safe).bed.size
            let bed = SelectricLayout.Keybed.forDisplay(size: size)
            let full = SelectricLayout.Keybed(size: size, compactLandscape: bed.compactLandscape)
            XCTAssertEqual(bed.bay, full.bay)
            XCTAssertEqual(bed.keys, full.keys)
            XCTAssertEqual(bed.rows, full.rows)
            XCTAssertEqual(bed.elementFrame, full.elementFrame)
            XCTAssertEqual(bed.carriage(at: 0.3), full.carriage(at: 0.3))
        }
    }

    func testUndoTakesThirdSlotAndLeavesFirstTwoWordsInPlace() {
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 324))
        container.layoutIfNeeded()
        let bar = container.candidateBar
        bar.setItems([
            CandidateItem(word: "the", deleteCount: 2, insertText: "the"),
            CandidateItem(word: "that", deleteCount: 2, insertText: "that"),
            CandidateItem(word: "this", deleteCount: 2, insertText: "this"),
        ], currentWord: nil)
        bar.layoutIfNeeded()
        let before = bar.words.prefix(2).map { ($0.currentTitle, $0.frame, $0.isHidden) }
        container.showCandidateUndo("恢复 th", shown: "th", arrow: true) {}
        bar.layoutIfNeeded()
        let during = bar.words.prefix(2).map { ($0.currentTitle, $0.frame, $0.isHidden) }
        XCTAssertEqual(before.map(\.0), during.map(\.0))
        XCTAssertEqual(before.map(\.1), during.map(\.1))
        XCTAssertEqual(before.map(\.2), during.map(\.2))
        XCTAssertTrue(bar.words[2].isHidden)
        XCTAssertEqual(bar.undoTitle, "恢复 th")
        container.showCandidateUndo(nil) {}
        bar.layoutIfNeeded()
        XCTAssertFalse(bar.words[2].isHidden)
        XCTAssertEqual(bar.words[2].currentTitle, "this")
    }

    func testTouchingCursorOrHittingEndDoesNotDiscardUndo() {
        let suite = "typeball.tests.cursorundo.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var settings = KeyboardSettings(local: defaults, shared: nil)
        settings.language = .english
        settings.animatesCompletions = false
        let controller = TypistKeyboardController(host: .inAppDemo, settings: settings) { _, _, _, done in done(nil) }
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 324))
        let buffer = TextBuffer()
        buffer.text = "my poc"
        controller.attach(container: container, proxy: buffer)
        controller.placeCandidatesForTesting([CandidateItem(word: "pocket", deleteCount: 3, insertText: "pocket")])
        controller.selectCandidate(at: 0)
        XCTAssertEqual(container.candidateBar.undoTitle, "恢复 poc")

        let kb = container.keyboardView
        kb.onCursorMode?(true)
        kb.onCursorMode?(false)
        XCTAssertEqual(container.candidateBar.undoTitle, "恢复 poc")

        kb.onCursorMode?(true)
        kb.onCursorStep?(1)
        XCTAssertEqual(container.candidateBar.undoTitle, "恢复 poc", "顶边界拖动未移动不清空撤销")
        kb.onCursorStep?(-1)
        XCTAssertNil(container.candidateBar.undoTitle, "实际移动光标后清空撤销")
        kb.onCursorMode?(false)
    }

    func testNumberHintsOnlyFiltersToDigits() {
        let view = MechanicalKeyboardView(frame: CGRect(x: 0, y: 0, width: 390, height: 286))
        view.rows = KeyboardLayout.rows(page: .letters, language: .english)
        view.holdForSymbols = true
        view.numberHintsOnly = true
        view.layoutIfNeeded()
        func allLabels(_ v: UIView) -> [UILabel] {
            ((v as? UILabel).map { [$0] } ?? []) + v.subviews.flatMap(allLabels)
        }
        let hints = allLabels(view).filter { $0.accessibilityIdentifier == "key.hint" }.compactMap(\.text).filter { !$0.isEmpty }
        XCTAssertEqual(Set(hints), Set(["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]))
    }
}
