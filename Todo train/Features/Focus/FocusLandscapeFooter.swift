//
//  FocusLandscapeFooter.swift
//  Todo train
//

import SwiftUI

extension FocusLandscapeFooter {
    struct Minutes: Equatable {
        var estimate: Int
        var reestimate: Int
    }

    static func minutesPair(estimateSeconds: Int, budgetSeconds: Int) -> Minutes? {
        let estimateMinutes = estimateSeconds / 60
        let reestimateMinutes = budgetSeconds / 60
        guard estimateMinutes != reestimateMinutes else { return nil }
        return Minutes(estimate: estimateMinutes, reestimate: reestimateMinutes)
    }

    static func arrivalTimeText(deadline: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: deadline)
    }

    static let arrivalCaption = "予定の到着"
}

struct FocusLandscapeFooter: View {
    let minutes: Minutes?
    let deadline: Date

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                if let minutes {
                    leftGroup(minutes)
                }

                rightGroup(gaugeWidth: geo.size.width)
            }
            .padding(.top, 6)
            .padding(.bottom, 2)
        }
        .frame(height: 50)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabelText)
    }

    private func leftGroup(_ minutes: Minutes) -> some View {
        HStack(alignment: .bottom, spacing: 12) {
            minuteCell(caption: "見積もり", value: minutes.estimate, valueColor: Color.white.opacity(0.86))

            Text("→")
                .font(.system(size: 16, weight: .medium, design: .default))
                .foregroundStyle(Color.white.opacity(0.4))
                .padding(.bottom, 5)

            minuteCell(
                caption: "見積もり直し",
                value: minutes.reestimate,
                valueColor: CockpitColors.approach
            )
        }
        .padding(.leading, 14)
    }

    private func minuteCell(caption: String, value: Int, valueColor: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(caption)
                .font(.system(size: 12, weight: .medium, design: .default))
                .foregroundStyle(Color.white.opacity(0.5))

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(value)")
                    .font(.system(size: 22, weight: .semibold, design: .default))
                    .monospacedDigit()
                    .foregroundStyle(valueColor)

                Text("分")
                    .font(.system(size: 14, weight: .medium, design: .default))
                    .foregroundStyle(Color.white.opacity(0.6))
            }
        }
    }

    private func rightGroup(gaugeWidth: CGFloat) -> some View {
        let plannedX = FocusLandscapeLayout.plannedEndX(gaugeWidth: gaugeWidth)
        return VStack(alignment: .trailing, spacing: 2) {
            Text(Self.arrivalCaption)
                .font(.system(size: 12, weight: .medium, design: .default))
                .foregroundStyle(Color.white.opacity(0.5))

            Text(Self.arrivalTimeText(deadline: deadline))
                .font(.system(size: 22, weight: .semibold, design: .default))
                .monospacedDigit()
                .foregroundStyle(Color.white.opacity(0.86))
        }
        .frame(width: plannedX, alignment: .trailing)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .overlay(alignment: .topTrailing) {
            Rectangle()
                .fill(Color.white.opacity(0.55))
                .frame(width: 1.5, height: 6)
                .offset(y: -6)
        }
    }

    private var accessibilityLabelText: String {
        let arrival = "\(Self.arrivalCaption) \(Self.arrivalTimeText(deadline: deadline))"
        guard let minutes else { return arrival }
        return "見積もり \(minutes.estimate)分、見積もり直し \(minutes.reestimate)分、\(arrival)"
    }
}