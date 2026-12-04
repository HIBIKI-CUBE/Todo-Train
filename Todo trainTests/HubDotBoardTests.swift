//
//  HubDotBoardTests.swift
//  Todo trainTests
//

import CoreGraphics
import Foundation
import Testing
@testable import Todo_train

@MainActor
struct HubHeadBlinkTests {
    @Test func offWindow_isJustBeforeTheRingHit() {
        #expect(abs(HubHeadBlink.offStart - 0.469) < 0.000_5)
        #expect(abs(HubHeadBlink.offEnd - 0.559) < 0.000_5)
        #expect(HubHeadBlink.offEnd == DepartChevronWave.sweep)
        #expect(HubHeadBlink.offDuration == DepartChevronWave.hitHold)
    }

    @Test func lit_offOnlyBeforeTheHit_andOnWithTheRing() {
        #expect(HubHeadBlink.isLit(phase: 0))
        #expect(HubHeadBlink.isLit(phase: 0.40))
        #expect(!HubHeadBlink.isLit(phase: 0.47))
        #expect(!HubHeadBlink.isLit(phase: 0.55))
        // 輪が点く瞬間に点き、休みのあいだも点いている。
        #expect(HubHeadBlink.isLit(phase: 0.559))
        #expect(DepartChevronWave.sample(elapsed: 0.559).columnHit)
        #expect(HubHeadBlink.isLit(phase: 0.60))
        #expect(HubHeadBlink.isLit(phase: 1.10))
    }

    @Test func level_staysLitWhenEmptyOrDeparting() {
        let off = Date(timeIntervalSince: .distantPast, offset: 0.50)
        #expect(HubHeadBlink.level(at: off, hasHead: true, departing: false) == HubHeadBlink.unlitLevel)
        #expect(HubHeadBlink.level(at: off, hasHead: false, departing: false) == 1)
        #expect(HubHeadBlink.level(at: off, hasHead: true, departing: true) == 1)
    }

    @Test func nextEdge_togglesTheHead() {
        var date = Date(timeIntervalSince: .distantPast, offset: 0.10)
        var states: [Bool] = []
        for _ in 0..<4 {
            date = HubHeadBlink.nextEdge(after: date)
            states.append(HubHeadBlink.isLit(at: date))
        }
        #expect(states == [false, true, false, true])
    }

    @Test func defaultScope_isTheLabel() {
        #expect(HubHeadBlink.scope == .label)
    }
}

@MainActor
struct HubDepartTimelineTests {
    @Test func steps_followTheOpeningPanel() {
        #expect(HubDepartTimeline.barStage(at: 0) == 1)
        #expect(HubDepartTimeline.barStage(at: 0.030) == 2)
        #expect(HubDepartTimeline.barStage(at: 0.050) == 3)
        #expect(!HubDepartTimeline.markLit(at: 0.060))
        #expect(HubDepartTimeline.markLit(at: 0.070))
        #expect(HubDepartTimeline.chevronFill(at: 0.05) == 0)
        #expect(HubDepartTimeline.chevronFill(at: HubDepartTimeline.end) == 10)
        #expect(HubDepartTimeline.columnLit(at: HubDepartTimeline.columnOn))
        #expect(!HubDepartTimeline.columnLit(at: HubDepartTimeline.columnOn + 0.2))
    }

    @Test func roll_movesOneRowInFourSteps() {
        #expect(HubDepartTimeline.rollStage(at: 0.49) == 0)
        #expect(HubDepartTimeline.rollStage(at: 0.50) == 1)
        #expect(HubDepartTimeline.rollStage(at: 0.54) == 2)
        #expect(HubDepartTimeline.rollStage(at: 0.80) == 4)
    }

    @Test func ticket_emergesThenFliesRight() {
        let board = CGRect(x: 20, y: 10, width: 361, height: 230)
        let canvas: CGFloat = 400
        let none = HubDepartTimeline.ticketPose(
            at: 0.05,
            boardFrame: board,
            canvasWidth: canvas,
            headRowY: 60,
            windowCenterY: 105,
            cardWidth: 361
        )
        #expect(none == nil)
        let held = HubDepartTimeline.ticketPose(
            at: HubDepartTimeline.fly,
            boardFrame: board,
            canvasWidth: canvas,
            headRowY: 60,
            windowCenterY: 105,
            cardWidth: 361
        )
        let mid = HubDepartTimeline.ticketPose(
            at: HubDepartTimeline.fly + HubDepartTimeline.flyDuration / 2,
            boardFrame: board,
            canvasWidth: canvas,
            headRowY: 60,
            windowCenterY: 105,
            cardWidth: 361
        )
        let gone = HubDepartTimeline.ticketPose(
            at: HubDepartTimeline.fly + HubDepartTimeline.flyDuration,
            boardFrame: board,
            canvasWidth: canvas,
            headRowY: 60,
            windowCenterY: 105,
            cardWidth: 361
        )
        #expect(held != nil && mid != nil && gone != nil)
        if let held, let mid, let gone {
            #expect(abs(held.center.x - board.midX) < 0.01)
            #expect(abs(held.center.y - (board.minY + 105)) < 0.01)
            #expect(held.rotationDegrees == 0)
            #expect(gone.rotationDegrees == 0)
            #expect(abs(gone.center.y - held.center.y) < 0.01)
            #expect(abs(mid.center.y - held.center.y) < 0.01)
            #expect(gone.center.x >= canvas + 361 / 2)
            #expect(mid.center.x > held.center.x)
            #expect(gone.center.x > mid.center.x)
            // 勢いは後半ほど大きい（3 乗の加速）。
            #expect((gone.center.x - mid.center.x) > (mid.center.x - held.center.x))
        }
    }
}

@MainActor
struct DotGlyphBookTests {
    let book = DotGlyphBook()

    @Test func bundledFonts_load() {
        #expect(book.hasDotGothic)
        #expect(book.hasJiskan)
    }

    @Test func sources_fallInOrder() {
        #expect(book.source(for: "議") == .dotGothic)
        #expect(book.source(for: "A") == .dotGothic)
        // DotGothic16 に無い第 3 水準。
        #expect(book.source(for: "﨑") == .jiskanKanji)
        #expect(book.source(for: "🚃") == .system)
    }

    @Test func dotGothic_landsOnTheGrid() {
        #expect(book.glyph(for: "議").rows == [
            0x0090, 0x7BFC, 0x0040, 0x01F8, 0xF840, 0x07FE, 0x78A8, 0x03A4,
            0x7890, 0x03FE, 0x7890, 0x48D4, 0x4B88, 0x789A, 0x4366, 0x0000,
        ])
        #expect(book.glyph(for: "一").rows == [
            0, 0, 0, 0, 0, 0, 0, 0xFFFE, 0, 0, 0, 0, 0, 0, 0, 0,
        ])
        let latin = book.glyph(for: "A")
        #expect(latin.width == 8)
        #expect(latin.rows == [
            0x00, 0x10, 0x10, 0x10, 0x28, 0x28, 0x28, 0x44,
            0x44, 0x44, 0x7C, 0x82, 0x82, 0x82, 0x00, 0x00,
        ])
    }

    @Test func jiskan_landsOnTheGrid() {
        #expect(book.glyph(for: "﨑").rows == [
            0x2020, 0x2020, 0x23FE, 0x2104, 0xA90C, 0xA988, 0xA888, 0xAFFF,
            0xA804, 0xA9E4, 0xA924, 0xF924, 0x0124, 0x01E4, 0x0004, 0x001C,
        ])
    }

    @Test func system_isBinarizedIntoTheCell() {
        let glyph = book.glyph(for: "🚃")
        #expect(glyph.width == DotGlyphBook.size)
        #expect(glyph.litCount > 20)
    }

    @Test func roleGlyphs_areTheBoldDots() {
        #expect(book.roleGlyph(for: "先") == DotRoleGlyphs.bold["先"])
        #expect(book.roleGlyph(for: "議") == book.glyph(for: "議"))
    }
}

@MainActor
struct HubDotBoardComposerTests {
    let cache = HubDotBoardComposer.SpriteCache(book: DotGlyphBook())

    private var geometry: HubDotBoardGeometry {
        HubDotBoardGeometry(size: CGSize(width: 355, height: HubDotBoardGeometry.windowHeight), scale: 3)!
    }

    private func items(_ count: Int) -> [HubDotBoardComposer.Item] {
        (0..<count).map { _ in HubDotBoardComposer.Item(id: UUID(), title: "議事録まとめ", minutes: 15) }
    }

    @Test func geometry_matchesTheMock() {
        let geometry = self.geometry
        #expect(geometry.pitchPixels == 4)
        #expect(geometry.rows == 102)
        #expect(geometry.rowDots == 34)
        #expect(geometry.pad == 7)
    }

    /// 札の範囲の明るさの和。
    private func labelSum(_ frame: HubDotBoardFrame) -> Float {
        let geometry = self.geometry
        var sum: Float = 0
        for row in geometry.topMargin..<(geometry.topMargin + geometry.rowDots) {
            for column in 0..<(geometry.pad + 40) {
                sum += frame.level(row: row, column: column)
            }
        }
        return sum
    }

    private func titleSum(_ frame: HubDotBoardFrame) -> Float {
        let geometry = self.geometry
        let start = HubDotBoardComposer.titleStart(geometry: geometry, cache: cache)
        var sum: Float = 0
        for row in geometry.topMargin..<(geometry.topMargin + geometry.rowDots) {
            for column in start..<geometry.columns {
                sum += frame.level(row: row, column: column)
            }
        }
        return sum
    }

    @Test func headBlink_dimsOnlyTheLabelByDefault() {
        var input = HubDotBoardComposer.Input(items: items(2))
        let lit = HubDotBoardComposer.compose(input, geometry: geometry, cache: cache)
        input.headLevel = HubHeadBlink.unlitLevel
        let off = HubDotBoardComposer.compose(input, geometry: geometry, cache: cache)
        #expect(labelSum(off) < labelSum(lit) * 0.2)
        #expect(titleSum(off) == titleSum(lit))

        input.blinkScope = .row
        let row = HubDotBoardComposer.compose(input, geometry: geometry, cache: cache)
        #expect(titleSum(row) < titleSum(lit) * 0.2)
    }

    @Test func departure_takesTheHeadTitle() {
        var input = HubDotBoardComposer.Input(items: items(1))
        let before = HubDotBoardComposer.compose(input, geometry: geometry, cache: cache)
        input.taken = true
        let taken = HubDotBoardComposer.compose(input, geometry: geometry, cache: cache)
        #expect(titleSum(before) > 0)
        #expect(titleSum(taken) == 0)
    }

    @Test func empty_keepsTheSameGrid() {
        let frame = HubDotBoardComposer.compose(.init(items: []), geometry: geometry, cache: cache)
        #expect(frame.columns == geometry.columns)
        #expect(frame.rows == geometry.rows)
        #expect(frame.levels.contains { $0 > 0 })
    }
}

// MARK: - 入れる位置の隙間

@MainActor
struct HubDotBoardInsertGapTests {
    let cache = HubDotBoardComposer.SpriteCache(book: DotGlyphBook())

    private var geometry: HubDotBoardGeometry {
        HubDotBoardGeometry(size: CGSize(width: 355, height: HubDotBoardGeometry.windowHeight), scale: 3)!
    }

    private func items(_ count: Int) -> [HubDotBoardComposer.Item] {
        (0..<count).map { _ in HubDotBoardComposer.Item(id: UUID(), title: "議事録まとめ", minutes: 15) }
    }

    private func rowSum(_ frame: HubDotBoardFrame, from: Int, to: Int) -> Float {
        var sum: Float = 0
        for row in max(0, from)..<max(from, to) {
            for column in 0..<frame.columns {
                sum += frame.level(row: row, column: column)
            }
        }
        return sum
    }

    @Test func layout_withoutGap_isTheUsualRows() {
        let geometry = self.geometry
        for layout in [
            geometry.rowLayout(gapIndex: nil),
            geometry.rowLayout(gapIndex: 1, openness: 0),
        ] {
            #expect(layout.gapDots == 0)
            #expect(layout.rowDots == geometry.rowDots)
            for index in 0..<3 {
                #expect(layout.top(index) == geometry.topMargin + index * geometry.rowDots)
                #expect(geometry.rowTop(index, layout: layout) == geometry.rowTop(index))
            }
            #expect(geometry.rowHeight(layout: layout) == geometry.rowHeight)
            #expect(layout.bottom == geometry.topMargin + 3 * geometry.rowDots)
        }
    }

    @Test func layout_withGap_keepsTheWindowAndOpensOnlyAtTheChosenSeam() {
        let geometry = self.geometry
        let plain = geometry.rowLayout(gapIndex: nil)
        for gapIndex in 0...2 {
            let layout = geometry.rowLayout(gapIndex: gapIndex)
            #expect(layout.gapDots == geometry.fullGapDots)
            #expect(layout.gapDots > 0)
            // 3 行ぶんの高さの中に収まる。
            #expect(layout.top(0) >= plain.top(0))
            #expect(layout.bottom <= plain.bottom)
            #expect(plain.bottom - layout.bottom <= 2)
            // 行のあいだの間隔は、隙間のある所だけ広い。
            for seam in 1...2 {
                let space = layout.top(seam) - (layout.top(seam - 1) + layout.rowDots)
                #expect(space == (seam == gapIndex ? layout.gapDots : 0))
            }
            #expect(layout.rowDots >= 16)
        }
    }

    @Test func layout_gapGrowsWithOpenness() {
        let geometry = self.geometry
        let half = geometry.rowLayout(gapIndex: 1, openness: 0.5)
        let full = geometry.rowLayout(gapIndex: 1, openness: 1)
        #expect(half.gapDots > 0)
        #expect(half.gapDots < full.gapDots)
        #expect(half.rowDots > full.rowDots)
        #expect(geometry.rowLayout(gapIndex: 1, openness: 2).gapDots == full.gapDots)
    }

    @Test func layout_seamIsTheGapCenterWhereOpen() {
        let geometry = self.geometry
        let layout = geometry.rowLayout(gapIndex: 1)
        let gapTop = layout.top(0) + layout.rowDots
        #expect(layout.seam(1) == gapTop + layout.gapDots / 2)
        #expect(layout.seam(2) == layout.top(2))
        #expect(layout.seam(0) == layout.top(0))
    }

    @Test func compose_gapRowsStayDark_andBothSidesStayLit() {
        let geometry = self.geometry
        for gapIndex in 0...2 {
            let count = 2
            var input = HubDotBoardComposer.Input(items: items(count))
            input.gapIndex = gapIndex
            let frame = HubDotBoardComposer.compose(input, geometry: geometry, cache: cache)
            let layout = geometry.rowLayout(gapIndex: gapIndex)
            let gapTop = layout.top(gapIndex) - layout.gapDots
            #expect(rowSum(frame, from: gapTop, to: gapTop + layout.gapDots) == 0)
            if gapIndex > 0 {
                #expect(rowSum(frame, from: layout.top(0), to: layout.top(0) + layout.rowDots) > 0)
            }
            #expect(rowSum(frame, from: layout.top(gapIndex), to: layout.top(gapIndex) + layout.rowDots) > 0)
        }
    }

    @Test func compose_withoutGap_isUnchanged() {
        let geometry = self.geometry
        let base = HubDotBoardComposer.compose(.init(items: items(2)), geometry: geometry, cache: cache)
        var input = HubDotBoardComposer.Input(items: items(2))
        input.gapIndex = 1
        input.gapOpenness = 0
        let closed = HubDotBoardComposer.compose(input, geometry: geometry, cache: cache)
        #expect(closed.levels == base.levels)
        input.gapIndex = nil
        input.gapOpenness = 1
        let none = HubDotBoardComposer.compose(input, geometry: geometry, cache: cache)
        #expect(none.levels == base.levels)
    }
}

private extension Date {
    init(timeIntervalSince base: Date, offset: TimeInterval) {
        // 波の 1 周期の頭にそろえてから足す。
        let cycle = DepartChevronWave.period
        let now = Date().timeIntervalSince(base)
        let start = (now / cycle).rounded(.down) * cycle
        self = base.addingTimeInterval(start + offset)
    }
}
