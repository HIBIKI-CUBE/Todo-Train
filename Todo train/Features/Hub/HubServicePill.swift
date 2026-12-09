//
//  HubServicePill.swift
//  Todo train
//
//  Hub 左上の「運行管理」。運行の盤を開く。ランプの色が運行の状態。
//

import SwiftUI

enum HubServicePillPhase: Equatable {
    case beforeService
    case inService
    case previousDayOpen(monthDay: String)

    var accessibilityValue: String {
        switch self {
        case .beforeService:
            "運行前"
        case .inService:
            "運行中"
        case .previousDayOpen(let monthDay):
            monthDay.isEmpty ? "昨日の運行が未終了" : "昨日の運行が未終了 \(monthDay)"
        }
    }

    var monthDay: String? {
        if case .previousDayOpen(let monthDay) = self, !monthDay.isEmpty {
            return monthDay
        }
        return nil
    }

    var showsGlow: Bool {
        switch self {
        case .beforeService:
            false
        case .inService, .previousDayOpen:
            true
        }
    }

    /// 昨日が未終了のときは、運行中より先に見る。
    static func resolve(
        isInService: Bool,
        needsServiceDayEndPrompt: Bool,
        dayKey: String?
    ) -> HubServicePillPhase {
        if needsServiceDayEndPrompt {
            let monthDay = dayKey.flatMap(DayKeyFormatting.monthSlashDay(from:)) ?? ""
            return .previousDayOpen(monthDay: monthDay)
        }
        if isInService {
            return .inService
        }
        return .beforeService
    }
}

struct HubServicePill: View {
    var onOpen: () -> Void = {}

    @Environment(SessionManager.self) private var sessionManager
    @Environment(\.colorScheme) private var colorScheme

    private var phase: HubServicePillPhase {
        HubServicePillPhase.resolve(
            isInService: sessionManager.isInService,
            needsServiceDayEndPrompt: sessionManager.needsServiceDayEndPrompt,
            dayKey: sessionManager.activeServiceDay?.calendarDayKey
        )
    }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 6) {
                lamp
                Text("運行管理")
                    .lineLimit(1)
                if let monthDay = phase.monthDay {
                    Text(monthDay)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(labelInk)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(plate, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("運行管理")
        .accessibilityValue(phase.accessibilityValue)
        .accessibilityHint("運行の盤を開きます")
        .accessibilityAddTraits(.isButton)
    }

    private var plate: Color {
        colorScheme == .dark ? Color(.secondarySystemBackground) : Color.white
    }

    private var labelInk: Color {
        colorScheme == .dark ? Color.white : Color(red: 0.11, green: 0.11, blue: 0.12)
    }

    private var lamp: some View {
        let ink = lampInk
        return ZStack {
            Circle()
                .fill(ink.ring)
                .frame(width: 20, height: 20)
            Circle()
                .fill(ink.lens)
                .frame(width: 14, height: 14)
                .shadow(color: ink.glow, radius: phase.showsGlow ? 6 : 0)
        }
        .frame(width: 20, height: 20)
        .accessibilityHidden(true)
    }

    private var lampInk: (ring: Color, lens: Color, glow: Color) {
        switch phase {
        case .beforeService:
            return (rgb(0xD9DADE), rgb(0x55585E), Color.clear)
        case .inService:
            let lens = rgb(0x2EB84F)
            return (rgb(0xCBE8CF), lens, lens.opacity(0.5))
        case .previousDayOpen:
            let lens = rgb(0xFFB000)
            return (rgb(0xF3E2B8), lens, lens.opacity(0.5))
        }
    }

    private func rgb(_ hex: UInt32) -> Color {
        Color(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
