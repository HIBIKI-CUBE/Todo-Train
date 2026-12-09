//
//  ReservationSlotPlate.swift
//  Todo train
//

import SwiftUI

/// 予約モードで掲示板の下端からせり出す投入口。平面の色だけで描く。
struct ReservationSlotPlate: View {
    var isFull: Bool

    fileprivate enum Palette {
        static let plateFill = Color(red: 0xF4 / 255.0, green: 0xC4 / 255.0, blue: 0x30 / 255.0)
        static let bottomLip = Color(red: 0xD9 / 255.0, green: 0xA9 / 255.0, blue: 0x15 / 255.0)
        static let engraving = Color(red: 60.0 / 255.0, green: 45.0 / 255.0, blue: 0, opacity: 0.55)
        static let triangle = Color(red: 60.0 / 255.0, green: 45.0 / 255.0, blue: 0, opacity: 0.45)
        static let slitNormal = Color(red: 0x2B / 255.0, green: 0x2A / 255.0, blue: 0x26 / 255.0)
        static let slitFull = Color(red: 0xB8 / 255.0, green: 0x94 / 255.0, blue: 0x18 / 255.0)
    }

    private static let plateShape = UnevenRoundedRectangle(
        topLeadingRadius: 0,
        bottomLeadingRadius: 8,
        bottomTrailingRadius: 8,
        topTrailingRadius: 0,
        style: .continuous
    )

    var body: some View {
        ZStack(alignment: .top) {
            Palette.plateFill

            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Rectangle()
                    .fill(Palette.bottomLip)
                    .frame(height: 2)
            }

            RoundedRectangle(cornerRadius: ReservationFlowLayout.slitCornerRadius, style: .continuous)
                .fill(isFull ? Palette.slitFull : Palette.slitNormal)
                .frame(
                    width: ReservationFlowLayout.slitWidth,
                    height: ReservationFlowLayout.slitHeight
                )
                .padding(.top, ReservationFlowLayout.slitTopOffset)

            HStack(alignment: .top, spacing: 0) {
                Text("IN")
                    .font(.system(size: 10, weight: .heavy))
                    .tracking(1.4)
                    .foregroundStyle(Palette.engraving)
                    .padding(.leading, 12)
                    .padding(.top, 15)

                Spacer(minLength: 0)

                UpwardTriangle()
                    .fill(Palette.triangle)
                    .frame(width: 14, height: 10)
                    .padding(.trailing, 14)
                    .padding(.top, 13)
            }
        }
        .frame(height: ReservationFlowLayout.slotPlateHeight)
        .clipShape(Self.plateShape)
        .accessibilityHidden(true)
    }
}

private struct UpwardTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// 横持ちの予約モードで、掲示板の右辺からせり出す投入口。
struct ReservationSlotPlateSide: View {
    var isFull: Bool

    private static let plateShape = UnevenRoundedRectangle(
        topLeadingRadius: 0,
        bottomLeadingRadius: 0,
        bottomTrailingRadius: 8,
        topTrailingRadius: 8,
        style: .continuous
    )

    var body: some View {
        GeometryReader { geo in
            let plateHeight = geo.size.height
            ZStack(alignment: .topLeading) {
                ReservationSlotPlate.Palette.plateFill

                Rectangle()
                    .fill(ReservationSlotPlate.Palette.bottomLip)
                    .frame(width: 2, height: plateHeight)
                    .offset(x: geo.size.width - 2)

                RoundedRectangle(cornerRadius: ReservationFlowLayout.slitCornerRadius, style: .continuous)
                    .fill(isFull ? ReservationSlotPlate.Palette.slitFull : ReservationSlotPlate.Palette.slitNormal)
                    .frame(
                        width: ReservationFlowLayout.slitHeight,
                        height: ReservationFlowLayout.slitWidth
                    )
                    .offset(
                        x: ReservationFlowLayout.Landscape.slitLeadingOffset,
                        y: ReservationFlowLayout.Landscape.slitTop(plateHeight: plateHeight)
                    )

                Text("IN")
                    .font(.system(size: 10, weight: .heavy))
                    .tracking(1.4)
                    .foregroundStyle(ReservationSlotPlate.Palette.engraving)
                    .offset(x: 28, y: 12)

                LeftwardTriangle()
                    .fill(ReservationSlotPlate.Palette.triangle)
                    .frame(width: 10, height: 14)
                    .offset(x: 28, y: plateHeight - 13 - 14)
            }
        }
        .frame(width: ReservationFlowLayout.Landscape.slotPlateWidth)
        .clipShape(Self.plateShape)
        .accessibilityHidden(true)
    }
}

private struct LeftwardTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
