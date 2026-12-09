//
//  HubDotBoardWindow.swift
//  Todo train
//
//  16 ドットの窓。点の格子は一度だけ描き、点いている点の絵は中身が変わったときだけ作り直す。
//

import SwiftUI
import UIKit

/// 1 枚の点を画素へ落とす。格子（消えている点）と、点いている点を別の絵にする。
final class HubDotBoardRenderer {
    static let background: (UInt8, UInt8, UInt8) = (0x04, 0x05, 0x06)
    static let unlitInk: (UInt8, UInt8, UInt8) = (0xFF, 0xC8, 0x78)
    static let unlitAlpha: Float = 0.075

    let sprites = HubDotBoardComposer.SpriteCache()
    private var latticeGeometry: HubDotBoardGeometry?
    private var latticeImage: CGImage?
    private var litFrame: HubDotBoardFrame?
    private var litGeometry: HubDotBoardGeometry?
    private var litImage: CGImage?
    private var mask: [Float] = []
    private var maskPitch = 0

    func lattice(for geometry: HubDotBoardGeometry) -> CGImage? {
        if latticeGeometry == geometry, let latticeImage { return latticeImage }
        prepareMask(pitch: geometry.pitchPixels)
        let width = geometry.pixelWidth
        let height = geometry.pixelHeight
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        let bg = Self.background
        for index in 0..<(width * height) {
            pixels[index * 4] = bg.0
            pixels[index * 4 + 1] = bg.1
            pixels[index * 4 + 2] = bg.2
        }
        let ink = Self.unlitInk
        let pitch = geometry.pitchPixels
        for row in 0..<geometry.rows {
            for column in 0..<geometry.columns {
                let x0 = geometry.originX + column * pitch
                let y0 = geometry.originY + row * pitch
                for dy in 0..<pitch {
                    for dx in 0..<pitch {
                        let alpha = mask[dy * pitch + dx] * Self.unlitAlpha
                        guard alpha > 0 else { continue }
                        let offset = ((y0 + dy) * width + x0 + dx) * 4
                        pixels[offset] = Self.mix(bg.0, ink.0, alpha)
                        pixels[offset + 1] = Self.mix(bg.1, ink.1, alpha)
                        pixels[offset + 2] = Self.mix(bg.2, ink.2, alpha)
                    }
                }
            }
        }
        latticeImage = Self.image(pixels: pixels, width: width, height: height)
        latticeGeometry = geometry
        return latticeImage
    }

    /// 点いている点だけの絵（透明の地、乗算済み）。中身が同じなら前の絵を返す。
    func lit(_ frame: HubDotBoardFrame, geometry: HubDotBoardGeometry) -> CGImage? {
        if litFrame == frame, litGeometry == geometry, let litImage { return litImage }
        prepareMask(pitch: geometry.pitchPixels)
        let width = geometry.pixelWidth
        let height = geometry.pixelHeight
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let pitch = geometry.pitchPixels
        for row in 0..<frame.rows {
            for column in 0..<frame.columns {
                let level = frame.level(row: row, column: column)
                guard level > 0.03 else { continue }
                let quantized = Float(min(15, max(1, Int((level * 15).rounded())))) / 15
                let ink = frame.ink(row: row, column: column).rgb
                let x0 = geometry.originX + column * pitch
                let y0 = geometry.originY + row * pitch
                for dy in 0..<pitch {
                    for dx in 0..<pitch {
                        let alpha = mask[dy * pitch + dx] * quantized
                        guard alpha > 0 else { continue }
                        let offset = ((y0 + dy) * width + x0 + dx) * 4
                        pixels[offset] = UInt8(Float(ink.0) * alpha)
                        pixels[offset + 1] = UInt8(Float(ink.1) * alpha)
                        pixels[offset + 2] = UInt8(Float(ink.2) * alpha)
                        pixels[offset + 3] = UInt8(255 * alpha)
                    }
                }
            }
        }
        litImage = Self.image(pixels: pixels, width: width, height: height)
        litFrame = frame
        litGeometry = geometry
        return litImage
    }

    /// 1 点の形。角を少し丸めた四角（モックの tile と同じ寸法）。
    private func prepareMask(pitch: Int) {
        guard maskPitch != pitch else { return }
        maskPitch = pitch
        let side = pitch >= 5 ? CGFloat(pitch) - 1.5 : CGFloat(pitch) - 1
        var bytes = [UInt8](repeating: 0, count: pitch * pitch)
        bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: pitch,
                height: pitch,
                bitsPerComponent: 8,
                bytesPerRow: pitch,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
            ) else { return }
            context.setFillColor(gray: 1, alpha: 1)
            // ビットマップは下が原点。上端にそろえて描く。
            let rect = CGRect(x: 0, y: CGFloat(pitch) - side, width: side, height: side)
            if side <= 1.01 {
                context.fill(rect)
            } else {
                let radius = side * 0.34
                context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
                context.fillPath()
            }
        }
        mask = bytes.map { Float($0) / 255 }
    }

    private static func mix(_ base: UInt8, _ ink: UInt8, _ alpha: Float) -> UInt8 {
        UInt8(min(255, max(0, Float(base) * (1 - alpha) + Float(ink) * alpha)))
    }

    private static func image(pixels: [UInt8], width: Int, height: Int) -> CGImage? {
        let data = Data(pixels) as CFData
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }
}

/// 窓の中身。時計は呼び出し側が渡す（明滅の境と、流れる題名の 1 点ごとにだけ進む）。
struct HubDotBoardWindow: View {
    var input: HubDotBoardComposer.Input
    var renderer: HubDotBoardRenderer
    var geometry: HubDotBoardGeometry?

    var body: some View {
        ZStack {
            Color(red: 4 / 255, green: 5 / 255, blue: 6 / 255)
            if let geometry {
                let frame = HubDotBoardComposer.compose(input, geometry: geometry, cache: renderer.sprites)
                if let lattice = renderer.lattice(for: geometry) {
                    Image(decorative: lattice, scale: geometry.scale)
                        .resizable()
                        .interpolation(.none)
                }
                if let lit = renderer.lit(frame, geometry: geometry) {
                    let image = Image(decorative: lit, scale: geometry.scale).resizable().interpolation(.none)
                    image
                    image
                        .blur(radius: 1.4)
                        .blendMode(.screen)
                        .opacity(0.55)
                    image
                        .blur(radius: 6)
                        .blendMode(.screen)
                        .opacity(0.5)
                }
                separators(geometry, layout: geometry.rowLayout(gapIndex: input.gapIndex, openness: input.gapOpenness))
            }
            LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(0.075), location: 0),
                    .init(color: Color.white.opacity(0.02), location: 0.34),
                    .init(color: Color.white.opacity(0), location: 0.52),
                ],
                startPoint: UnitPoint(x: 0.43, y: 0),
                endPoint: UnitPoint(x: 0.57, y: 1)
            )
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: HubDotBoardGeometry.windowHeight)
        .compositingGroup()
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.white.opacity(0.05), lineWidth: 1)
        }
        .overlay(alignment: .top) {
            LinearGradient(colors: [Color.black.opacity(0.9), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 5)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .allowsHitTesting(false)
        }
        .background {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color(red: 8 / 255, green: 9 / 255, blue: 10 / 255))
                .padding(-1)
                .shadow(color: Color.white.opacity(0.13), radius: 0, y: 1)
        }
        .accessibilityHidden(true)
    }

    private func separators(_ geometry: HubDotBoardGeometry, layout: HubDotBoardRowLayout) -> some View {
        let line = 1 / geometry.scale
        return ZStack(alignment: .topLeading) {
            ForEach(1..<3, id: \.self) { index in
                // 隙間のところには引かない。そこには印が入る。
                if !(layout.gapDots > 0 && index == layout.gapIndex) {
                    Rectangle()
                        .fill(Color.white.opacity(0.055))
                        .frame(height: line)
                        .offset(y: geometry.rowTop(index, layout: layout) - line)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}
