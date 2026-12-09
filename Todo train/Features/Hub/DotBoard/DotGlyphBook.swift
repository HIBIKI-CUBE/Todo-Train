//
//  DotGlyphBook.swift
//  Todo train
//
//  掲示板の字を 16×16 の点にする。
//  1. DotGothic16（同梱。OFL）
//  2. JF Dot jiskan16s の漢字だけの部分（同梱。DotGothic16 に無い第 3・第 4 水準）
//  3. どちらにも無い字は、システムの字を 16×16 に描いて二値化する。
//  1 と 2 は点の格子で作られた字形なので、16px で点の中心が画素の中心に来るようにずらして描き、
//  覆いが半分以上の画素だけを点ける。点は画素をほぼ覆い、隣の画素には 1 割ほどしかかからない。
//

import CoreGraphics
import CoreText
import Foundation
import UIKit

/// 16 行の点の字。行ごとに 1 語で、ビット `(width - 1)` が左端。
struct DotGlyph: Equatable, Sendable {
    static let height = 16

    var width: Int
    var rows: [UInt32]

    init(width: Int, rows: [UInt32]) {
        precondition(width > 0 && width <= 32)
        precondition(rows.count == Self.height)
        self.width = width
        self.rows = rows
    }

    func pixel(row: Int, col: Int) -> Bool {
        guard row >= 0, row < Self.height, col >= 0, col < width else { return false }
        return (rows[row] >> UInt32(width - 1 - col)) & 1 == 1
    }

    var litCount: Int {
        rows.reduce(0) { $0 + $1.nonzeroBitCount }
    }

    var debugArt: String {
        (0..<Self.height).map { row in
            String((0..<width).map { pixel(row: row, col: $0) ? "#" : "." })
        }.joined(separator: "\n")
    }

    static func blank(width: Int) -> DotGlyph {
        DotGlyph(width: width, rows: Array(repeating: 0, count: height))
    }
}

enum DotGlyphSource: Equatable, Sendable {
    /// 役の字（先発・次発・次々発）。案 3 で決めた太字の点をそのまま持つ。
    case roleBold
    case dotGothic
    case jiskanKanji
    /// どちらの点字形にも無い。システムの字を 16×16 で描いて二値化した。
    case system
}

final class DotGlyphBook: @unchecked Sendable {
    static let shared = DotGlyphBook()

    static let size = 16
    /// 点の格子のずれ（px）。x は横のずらし（負なら左）、baseline は上から数えた基準線。
    /// DotGothic16 は点の幅が約 1.18px・間隔が約 0.99px で、点 0 の中心が原点から 1.09px にある。
    /// jiskan16s は em 1024 を 16 等分した格子で、基準線の下に 2.25 点ある。
    struct GridOffset: Equatable {
        var x: CGFloat
        var baseline: CGFloat
    }

    static let dotGothicOffset = GridOffset(x: -0.55, baseline: 13.67)
    static let jiskanOffset = GridOffset(x: 0, baseline: 13.75)
    /// システムの字の基準線。em の上端が 0 行目に来る。
    static let systemBaseline: CGFloat = 14
    static let dotGothicResource = "DotGothic16-Regular"
    static let jiskanResource = "JFDotJiskan16sKanji"

    private let dotGothic: CTFont?
    private let jiskan: CTFont?
    private let lock = NSLock()
    private var cache: [Character: Entry] = [:]
    private var roleCache: [Character: Entry] = [:]

    private struct Entry {
        var glyph: DotGlyph
        var source: DotGlyphSource
    }

    init(bundle: Bundle = Bundle(for: DotGlyphBook.self)) {
        dotGothic = Self.loadFont(resource: Self.dotGothicResource, bundle: bundle)
        jiskan = Self.loadFont(resource: Self.jiskanResource, bundle: bundle)
    }

    var hasDotGothic: Bool { dotGothic != nil }
    var hasJiskan: Bool { jiskan != nil }

    func glyph(for character: Character) -> DotGlyph {
        entry(for: character).glyph
    }

    func source(for character: Character) -> DotGlyphSource {
        entry(for: character).source
    }

    /// 役の字。太字の点があればそれを、無ければ本文と同じ字を使う。
    func roleGlyph(for character: Character) -> DotGlyph {
        if let bold = DotRoleGlyphs.bold[character] {
            return bold
        }
        return glyph(for: character)
    }

    private func entry(for character: Character) -> Entry {
        lock.lock()
        if let hit = cache[character] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        let made = make(character)
        lock.lock()
        cache[character] = made
        lock.unlock()
        return made
    }

    private func make(_ character: Character) -> Entry {
        if let font = dotGothic, let glyph = Self.gridGlyph(character, font: font, offset: Self.dotGothicOffset) {
            return Entry(glyph: glyph, source: .dotGothic)
        }
        if let font = jiskan, let glyph = Self.gridGlyph(character, font: font, offset: Self.jiskanOffset) {
            return Entry(glyph: glyph, source: .jiskanKanji)
        }
        return Entry(glyph: Self.systemGlyph(character), source: .system)
    }

    // MARK: - Fonts

    private static func loadFont(resource: String, bundle: Bundle) -> CTFont? {
        guard let url = bundle.url(forResource: resource, withExtension: "ttf"),
              let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              let descriptor = descriptors.first
        else {
            return nil
        }
        return CTFontCreateWithFontDescriptor(descriptor, CGFloat(size), nil)
    }

    // MARK: - Rasterize

    /// 点字形の字。字形が無ければ nil（次の字体へ回す）。
    static func gridGlyph(_ character: Character, font: CTFont, offset: GridOffset) -> DotGlyph? {
        let units = Array(String(character).utf16)
        guard !units.isEmpty, units.count <= 2 else { return nil }
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        guard CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count),
              glyphs[0] != 0
        else {
            return nil
        }
        // サロゲート対は 2 つ目が 0。結合文字などで 2 つとも字形がある字は 1 字に収まらないので回す。
        if units.count == 2, glyphs[1] != 0 { return nil }

        var glyph = glyphs[0]
        var advance = CGSize.zero
        CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
        let width = min(max(Int(advance.width.rounded()), 1), size)
        // 字の描画は原点を整数の画素へ丸め、アンチエイリアスなしは少しでも触れた画素を塗る。
        // どちらも点の格子をずらすので、輪郭を図形として塗り、覆いが半分以上の画素を点ける。
        guard let path = CTFontCreatePathForGlyph(font, glyph, nil) else {
            return DotGlyph.blank(width: width)
        }
        return rasterize(width: width, antialias: true) { context in
            // ビットマップの座標は下が原点。
            context.translateBy(x: offset.x, y: CGFloat(size) - offset.baseline)
            context.addPath(path)
            context.fillPath()
        }
    }

    /// システムの字を 16×16 に描き、覆いが半分以上の升だけを点ける。
    static func systemGlyph(_ character: Character) -> DotGlyph {
        let font = CTFontCreateUIFontForLanguage(.system, CGFloat(size), "ja" as CFString)
            ?? CTFontCreateWithName("HiraginoSans-W6" as CFString, CGFloat(size), nil)
        let attributed = NSAttributedString(
            string: String(character),
            attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
            ]
        )
        let line = CTLineCreateWithAttributedString(attributed)
        let advance = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let wide = character.unicodeScalars.contains { $0.value >= 0x2E80 }
        let width = wide ? size : min(max(Int(advance.rounded()), 1), size)
        let inset = max(0, (CGFloat(width) - advance) / 2)
        return rasterize(width: width, antialias: true) { context in
            context.textPosition = CGPoint(x: inset, y: CGFloat(size) - systemBaseline)
            CTLineDraw(line, context)
        }
    }

    private static func rasterize(
        width: Int,
        antialias: Bool,
        draw: (CGContext) -> Void
    ) -> DotGlyph {
        let height = size
        var bytes = [UInt8](repeating: 0, count: width * height)
        let drawn: Bool = bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
            ) else {
                return false
            }
            context.setShouldAntialias(antialias)
            context.setAllowsAntialiasing(antialias)
            context.setShouldSmoothFonts(false)
            context.setAllowsFontSmoothing(false)
            context.setShouldSubpixelPositionFonts(false)
            context.setShouldSubpixelQuantizeFonts(false)
            context.setFillColor(gray: 1, alpha: 1)
            draw(context)
            return true
        }
        guard drawn else { return DotGlyph.blank(width: width) }
        // ビットマップの 0 行目が上端。
        var rows = [UInt32](repeating: 0, count: height)
        for row in 0..<height {
            var line: UInt32 = 0
            for col in 0..<width where bytes[row * width + col] >= 128 {
                line |= 1 << UInt32(width - 1 - col)
            }
            rows[row] = line
        }
        return DotGlyph(width: width, rows: rows)
    }
}

/// 役の字の太い点。案 3〜8 のモックで決めた字形（16 ドット・太字）をそのまま持つ。
enum DotRoleGlyphs {
    static let bold: [Character: DotGlyph] = [
        "先": DotGlyph(width: 16, rows: [
            0x1980, 0x1FFC, 0x3FFC, 0x3180, 0x7180, 0x0180, 0x7FFE, 0x7FFE,
            0x0660, 0x0C60, 0x0C60, 0x0C62, 0x1866, 0x787E, 0x603C, 0x0000,
        ]),
        "発": DotGlyph(width: 16, rows: [
            0x0040, 0x3FD8, 0x3E70, 0x2666, 0x3C3C, 0x1C18, 0x3FFE, 0x6FF6,
            0x4660, 0x0660, 0x3FFC, 0x3FFC, 0x0E64, 0x1C66, 0x787E, 0x203C,
        ]),
        "次": DotGlyph(width: 16, rows: [
            0x0180, 0x2380, 0x7300, 0x3BFE, 0x17FE, 0x0666, 0x0E6E, 0x046C,
            0x18E0, 0x18E0, 0x30F0, 0x71B0, 0x6398, 0x071E, 0x0E0E, 0x0802,
        ]),
        "々": DotGlyph(width: 16, rows: [
            0x0300, 0x0300, 0x0700, 0x07F8, 0x0FFC, 0x0C18, 0x1C38, 0x1830,
            0x3370, 0x37E0, 0x01E0, 0x00F0, 0x0030, 0x0010, 0x0000, 0x0000,
        ]),
    ]
}
