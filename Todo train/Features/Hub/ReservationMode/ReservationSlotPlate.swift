//
//  ReservationSlotPlate.swift
//  Todo train
//

import SwiftUI

/// 予約モードで掲示板の下端からせり出す投入口。平面の色だけで描く。
struct ReservationSlotPlate: View {
    var isFull: Bool

    private enum Palette {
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
