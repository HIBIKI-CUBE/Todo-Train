//
//  HubDotBoardFrame.swift
//  Todo train
//
//  16 ドットの掲示板の 1 枚。どの点がどの色でどれだけ明るいかだけを決める（描画はしない）。
//

import CoreGraphics
import Foundation

/// 点の並び。画素の間隔は約 1.4pt で、画素に合わせて丸める。
struct HubDotBoardGeometry: Equatable {
    static let pitchPoints: CGFloat = 1.4
    static let windowHeight: CGFloat = 136
    static let sidePadPoints: CGFloat = 9

    /// 1 点の画素数。
    var pitchPixels: Int
    var columns: Int
    var rows: Int
    var originX: Int
    var originY: Int
    var rowDots: Int
    var topMargin: Int
    /// 左右の余白と、札と題名のあいだ（点の数）。
    var pad: Int
    var gap: Int
    var pixelWidth: Int
    var pixelHeight: Int
    var scale: CGFloat

    init?(size: CGSize, scale: CGFloat) {
        guard size.width > 1, size.height > 1, scale > 0 else { return nil }
        let pixelWidth = Int((size.width * scale).rounded())
        let pixelHeight = Int((size.height * scale).rounded())
        let pitch = max(2, Int((Self.pitchPoints * scale).rounded()))
        let columns = pixelWidth / pitch
        let rows = pixelHeight / pitch
        guard columns > 0, rows >= 3 * DotGlyph.height else { return nil }
        self.pitchPixels = pitch
        self.columns = columns
        self.rows = rows
        self.originX = (pixelWidth - columns * pitch) / 2
        self.originY = (pixelHeight - rows * pitch) / 2
        self.rowDots = rows / 3
        self.topMargin = (rows - 3 * (rows / 3)) / 2
        self.pad = Int((Self.sidePadPoints * scale / CGFloat(pitch)).rounded())
        self.gap = Int((Self.sidePadPoints * scale / CGFloat(pitch)).rounded())
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.scale = scale
    }

    /// 行 `index` の上端（pt、窓の左上から）。
    func rowTop(_ index: Int) -> CGFloat {
        CGFloat(originY + (topMargin + index * rowDots) * pitchPixels) / scale
    }

    var rowHeight: CGFloat {
        CGFloat(rowDots * pitchPixels) / scale
    }
}

/// 行の並び（点の数）。予約モードで入れる位置の隙間を開けると、行が少し縮み、
/// `gapIndex` 番目の行の前に隙間が入る。隙間が無ければ、いつもの並びと同じ。
struct HubDotBoardRowLayout: Equatable {
    var margin: Int
    var rowDots: Int
    var gapDots: Int
    var gapIndex: Int

    /// 行 `slot` の上端（点、窓の上から）。
    func top(_ slot: Int) -> Int {
        margin + slot * rowDots + (gapDots > 0 && slot >= gapIndex ? gapDots : 0)
    }

    /// 3 行の下端。
    var bottom: Int { top(2) + rowDots }

    /// 行のあいだ `index` の高さ（点）。隙間のある位置は隙間の中央。
    func seam(_ index: Int) -> Int {
        gapDots > 0 && index == gapIndex ? margin + gapIndex * rowDots + gapDots / 2 : top(index)
    }
}

extension HubDotBoardGeometry {
    /// 隙間の高さ（pt）。
    static let gapPoints: CGFloat = 22

    var fullGapDots: Int {
        Int((Self.gapPoints * scale / CGFloat(pitchPixels)).rounded())
    }

    /// `gapIndex` が nil か、開き具合が 0 なら、隙間なしの並び。
    func rowLayout(gapIndex: Int?, openness: Double = 1) -> HubDotBoardRowLayout {
        let plain = HubDotBoardRowLayout(margin: topMargin, rowDots: rowDots, gapDots: 0, gapIndex: 0)
        guard let gapIndex, openness > 0 else { return plain }
        let gap = Int((Double(fullGapDots) * min(1, openness)).rounded())
        guard gap > 0 else { return plain }
        let total = 3 * rowDots
        let eff = (total - gap) / 3
        let leftover = total - gap - 3 * eff
        return HubDotBoardRowLayout(
            margin: topMargin + leftover / 2,
            rowDots: eff,
            gapDots: gap,
            gapIndex: min(max(gapIndex, 0), 2)
        )
    }

    /// 点の位置（窓の上から）を pt にする。
    func y(ofDot dot: Int) -> CGFloat {
        CGFloat(originY + dot * pitchPixels) / scale
    }

    func rowTop(_ index: Int, layout: HubDotBoardRowLayout) -> CGFloat {
        y(ofDot: layout.top(index))
    }

    func rowHeight(layout: HubDotBoardRowLayout) -> CGFloat {
        CGFloat(layout.rowDots * pitchPixels) / scale
    }
}

/// 点の色の種類。赤は使わない。
enum HubDotInk: UInt8, CaseIterable {
    case none = 0
    case head
    case follow
    case minutes
    case chip
    case dim

    /// sRGB の 0…255。
    var rgb: (UInt8, UInt8, UInt8) {
        switch self {
        case .none: (0, 0, 0)
        case .head: (0xFF, 0xC6, 0x3D)
        case .follow: (0xE9, 0xB8, 0x4A)
        case .minutes: (0xA6, 0xE0, 0x5C)
        case .chip, .dim: (0xFF, 0xB0, 0x00)
        }
    }
}

/// 小さな点の絵。明るさ 0…1 と色。
struct HubDotSprite: Equatable {
    var width: Int
    var height: Int
    var levels: [Float]
    var inks: [UInt8]

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
        levels = Array(repeating: 0, count: width * height)
        inks = Array(repeating: 0, count: width * height)
    }

    static func text(
        _ string: String,
        ink: HubDotInk,
        glyph: (Character) -> DotGlyph
    ) -> HubDotSprite {
        let glyphs = string.map(glyph)
        let width = max(1, glyphs.reduce(0) { $0 + $1.width })
        var sprite = HubDotSprite(width: width, height: DotGlyph.height)
        var x = 0
        for item in glyphs {
            for row in 0..<DotGlyph.height {
                for col in 0..<item.width where item.pixel(row: row, col: col) {
                    let index = row * width + x + col
                    sprite.levels[index] = 1
                    sprite.inks[index] = ink.rawValue
                }
            }
            x += item.width
        }
        return sprite
    }

    /// 反転した地の札。字の点を抜き、四隅を落とす。
    func chip(padX: Int, padY: Int) -> HubDotSprite {
        let w = width + padX * 2
        let h = height + padY * 2
        var chip = HubDotSprite(width: w, height: h)
        for index in 0..<(w * h) {
            chip.levels[index] = 1
            chip.inks[index] = HubDotInk.chip.rawValue
        }
        for y in 0..<height {
            for x in 0..<width where levels[y * width + x] > 0 {
                chip.levels[(y + padY) * w + x + padX] = 0
            }
        }
        for (x, y) in [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)] {
            chip.levels[y * w + x] = 0
        }
        return chip
    }

    func dimmed(_ factor: Float) -> HubDotSprite {
        var copy = self
        for index in copy.levels.indices {
            copy.levels[index] *= factor
        }
        return copy
    }
}

/// 掲示板の 1 枚ぶんの点。
struct HubDotBoardFrame: Equatable {
    var columns: Int
    var rows: Int
    var levels: [Float]
    var inks: [UInt8]

    init(columns: Int, rows: Int) {
        self.columns = columns
        self.rows = rows
        levels = Array(repeating: 0, count: columns * rows)
        inks = Array(repeating: 0, count: columns * rows)
    }

    func level(row: Int, column: Int) -> Float {
        levels[row * columns + column]
    }

    func ink(row: Int, column: Int) -> HubDotInk {
        HubDotInk(rawValue: inks[row * columns + column]) ?? .none
    }

    mutating func blit(
        _ sprite: HubDotSprite,
        x dx: Int,
        y dy: Int,
        clipLeft: Int,
        clipRight: Int,
        clipTop: Int,
        clipBottom: Int,
        multiplier: Float = 1
    ) {
        for y in 0..<sprite.height {
            let gy = dy + y
            guard gy >= clipTop, gy < clipBottom, gy >= 0, gy < rows else { continue }
            for x in 0..<sprite.width {
                let level = sprite.levels[y * sprite.width + x]
                guard level > 0 else { continue }
                let gx = dx + x
                guard gx >= clipLeft, gx < clipRight, gx >= 0, gx < columns else { continue }
                let index = gy * columns + gx
                levels[index] = level * multiplier
                inks[index] = sprite.inks[y * sprite.width + x]
            }
        }
    }
}

/// 掲示板の中身から 1 枚を組む。モック（案 8）の drawBoard と同じ並べ方。
enum HubDotBoardComposer {
    static let roleNames = ["先発", "次発", "次々発"]
    static let chipPad = 2
    /// 長い題名は 1.4 秒止めてから流す。
    static let marqueeHold: TimeInterval = 1.4
    static let marqueeSpeedPoints: CGFloat = 36
    static let marqueeGapPoints: CGFloat = 28

    struct Item: Equatable {
        var id: UUID
        var title: String
        var minutes: Int
    }

    struct Input: Equatable {
        var items: [Item]
        /// 先発の明るさ（明滅）。
        var headLevel: Double = 1
        var blinkScope: HubHeadBlink.Scope = HubHeadBlink.scope
        /// 先発の題名を抜いた（きっぷになった）。
        var taken = false
        /// 行送りの段（0…4）。
        var rollStage = 0
        /// 長い題名を流してからの秒。
        var marqueeElapsed: TimeInterval = 0
        /// 「外す」を出している行。分数を消す。
        var armedIndex: Int?
        /// 入れる位置の隙間を開ける、行のあいだの番号。nil なら開けない。
        var gapIndex: Int?
        /// 隙間の開き具合（0…1）。出入りのあいだだけ途中の値になる。
        var gapOpenness: Double = 1
    }

    final class SpriteCache {
        private var store: [String: HubDotSprite] = [:]
        let book: DotGlyphBook

        init(book: DotGlyphBook = .shared) {
            self.book = book
        }

        func sprite(_ key: String, make: () -> HubDotSprite) -> HubDotSprite {
            if let hit = store[key] { return hit }
            let made = make()
            if store.count > 64 { store.removeAll(keepingCapacity: true) }
            store[key] = made
            return made
        }

        func role(_ index: Int, mode: RoleMode) -> HubDotSprite {
            sprite("r\(index)\(mode)") {
                let base = HubDotSprite.text(
                    roleNames[index],
                    ink: mode == .chip ? .chip : (mode == .bright ? .follow : .dim),
                    glyph: book.roleGlyph(for:)
                )
                switch mode {
                case .chip: return base.chip(padX: chipPad, padY: chipPad)
                case .bright: return base
                case .dim: return base.dimmed(0.3)
                }
            }
        }

        func title(_ text: String, head: Bool) -> HubDotSprite {
            sprite("t\(head ? "h" : "f")\(text)") {
                HubDotSprite.text(text, ink: head ? .head : .follow, glyph: book.glyph(for:))
            }
        }

        func minutes(_ minutes: Int) -> HubDotSprite {
            sprite("m\(minutes)") {
                HubDotSprite.text("\(minutes)分", ink: .minutes, glyph: book.glyph(for:))
            }
        }

        func dash() -> HubDotSprite {
            sprite("dash") {
                HubDotSprite.text("—", ink: .dim, glyph: book.glyph(for:)).dimmed(0.3)
            }
        }
    }

    enum RoleMode: Equatable {
        case chip
        case bright
        case dim
    }

    /// 長い題名があるか。あれば流すための時計が要る。
    static func hasOverflow(input: Input, geometry: HubDotBoardGeometry, cache: SpriteCache) -> Bool {
        let titleX = titleStart(geometry: geometry, cache: cache)
        let minRight = geometry.columns - geometry.pad
        for (index, item) in input.items.prefix(3).enumerated() {
            let title = cache.title(item.title, head: index == 0)
            let minutes = cache.minutes(item.minutes)
            let available = (minRight - minutes.width) - geometry.gap - titleX
            if title.width > available { return true }
        }
        return false
    }

    static func marqueeSpeed(geometry: HubDotBoardGeometry) -> Int {
        max(1, Int((marqueeSpeedPoints * geometry.scale / CGFloat(geometry.pitchPixels)).rounded()))
    }

    static func titleStart(geometry: HubDotBoardGeometry, cache: SpriteCache) -> Int {
        let roleWidth = max(
            cache.role(0, mode: .chip).width,
            cache.role(1, mode: .bright).width,
            cache.role(2, mode: .bright).width
        )
        return geometry.pad + roleWidth + geometry.gap
    }

    static func compose(
        _ input: Input,
        geometry: HubDotBoardGeometry,
        cache: SpriteCache
    ) -> HubDotBoardFrame {
        var frame = HubDotBoardFrame(columns: geometry.columns, rows: geometry.rows)
        let layout = geometry.rowLayout(gapIndex: input.gapIndex, openness: input.gapOpenness)
        let rowDots = layout.rowDots
        let count = input.items.count
        let stage = input.rollStage
        let shift = Int((Double(stage * rowDots) / Double(HubDepartTimeline.rollSteps)).rounded())
        let remaining = stage > 0 ? count - 1 : count
        let level = Float(input.headLevel)
        let titleX = titleStart(geometry: geometry, cache: cache)
        let minRight = geometry.columns - geometry.pad

        // 札は送らない。行の中身だけが上がる。
        for index in 0..<3 {
            let mode: RoleMode = (index == 0 && remaining > 0) ? .chip : (index < remaining ? .bright : .dim)
            let sprite = cache.role(index, mode: mode)
            let y0 = layout.top(index)
            frame.blit(
                sprite,
                x: geometry.pad,
                y: y0 + (rowDots - sprite.height) / 2,
                clipLeft: 0,
                clipRight: geometry.columns,
                clipTop: 0,
                clipBottom: geometry.rows,
                multiplier: mode == .chip ? level : 1
            )
        }

        let clipTop = layout.top(0)
        let clipBottom = layout.bottom
        let speed = marqueeSpeed(geometry: geometry)
        let marqueeOffset = Int((max(0, input.marqueeElapsed - marqueeHold) * Double(speed)).rounded(.down))
        let marqueeGap = Int((marqueeGapPoints * geometry.scale / CGFloat(geometry.pitchPixels)).rounded())

        for slot in 0..<4 {
            if slot == 0, input.taken { continue }
            let y = layout.top(slot) - shift
            guard slot < count else {
                if slot < 3 || stage > 0 {
                    let dash = cache.dash()
                    frame.blit(
                        dash,
                        x: titleX,
                        y: y + (rowDots - dash.height) / 2,
                        clipLeft: 0,
                        clipRight: geometry.columns,
                        clipTop: clipTop,
                        clipBottom: clipBottom
                    )
                }
                continue
            }
            let item = input.items[slot]
            let isHead = (slot - (stage >= 3 ? 1 : 0)) == 0
            let title = cache.title(item.title, head: isHead)
            let minutes = cache.minutes(item.minutes)
            let multiplier: Float = (slot == 0 && remaining > 0 && input.blinkScope == .row) ? level : 1
            let available = (minRight - minutes.width) - geometry.gap - titleX
            if input.armedIndex != slot {
                frame.blit(
                    minutes,
                    x: minRight - minutes.width,
                    y: y + (rowDots - minutes.height) / 2,
                    clipLeft: 0,
                    clipRight: geometry.columns,
                    clipTop: clipTop,
                    clipBottom: clipBottom,
                    multiplier: multiplier
                )
            }
            let left = titleX
            let right = input.armedIndex == slot ? minRight : titleX + available
            let titleY = y + (rowDots - title.height) / 2
            if title.width <= available {
                frame.blit(
                    title, x: left, y: titleY,
                    clipLeft: left, clipRight: right, clipTop: clipTop, clipBottom: clipBottom,
                    multiplier: multiplier
                )
            } else {
                let span = title.width + marqueeGap
                let offset = marqueeOffset % max(span, 1)
                for start in [left - offset, left - offset + span] {
                    frame.blit(
                        title, x: start, y: titleY,
                        clipLeft: left, clipRight: right, clipTop: clipTop, clipBottom: clipBottom,
                        multiplier: multiplier
                    )
                }
            }
        }
        return frame
    }
}
