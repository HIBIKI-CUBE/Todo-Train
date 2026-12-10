//
//  HubNowBand.swift
//  Todo train
//
//  Hub のただいま帯。RunStatusLogic.nowReading と今日の運転状況を一枚で見せる。
//

import SwiftUI

struct HubNowBand: View {
    var range: TimetableRange
    var bands: [RunStatusBand]
    var calendar: Calendar = .current

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let reading = RunStatusLogic.nowReading(now: context.date, range: range, bands: bands)
            let model = reading.displayModel(calendar: calendar)
            HubNowBandContent(
                range: range,
                bands: bands,
                now: context.date,
                reading: reading,
                model: model,
                calendar: calendar
            )
        }
    }
}

private struct HubNowBandContent: View {
    var range: TimetableRange
    var bands: [RunStatusBand]
    var now: Date
    var reading: RunStatusNow
    var model: RunStatusNowDisplayModel
    var calendar: Calendar

    private enum Palette {
        static let normal = Color(red: 1, green: 176 / 255, blue: 0)
        static let denseA = Color(red: 242 / 255, green: 166 / 255, blue: 0)
        static let denseB = Color(red: 1, green: 243 / 255, blue: 209 / 255)
        static let hold = Color(red: 43 / 255, green: 44 / 255, blue: 46 / 255)
        static let outside = Color(red: 227 / 255, green: 227 / 255, blue: 232 / 255)
        static let reference = Color(red: 26 / 255, green: 56 / 255, blue: 107 / 255)
        static let preEdge = Color(red: 60 / 255, green: 60 / 255, blue: 67 / 255, opacity: 0.62)
        static let chipWell = Color(uiColor: .tertiarySystemGroupedBackground)
    }

    var body: some View {
        VStack(spacing: 0) {
            topRow
                .frame(height: 38)
            timelineRow
                .frame(height: 40)
        }
        .frame(height: 92)
        .background(TrainTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    @ViewBuilder
    private var topRow: some View {
        HStack(alignment: .center, spacing: 8) {
            switch model {
            case .serviceEnded:
                Spacer(minLength: 0)
                Text(RunStatusNowCopy.serviceEndedToday)
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(TrainTheme.muted)
                    .multilineTextAlignment(.trailing)
            case .endedTodayNormal(let chip, let title):
                statusPill(chip: chip, title: title)
                Spacer(minLength: 8)
                Text(RunStatusNowCopy.normalEndedToday)
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(TrainTheme.ink)
                    .multilineTextAlignment(.trailing)
            default:
                if let chipTitle = chipTitle {
                    statusPill(chip: chipTitle.chip, title: chipTitle.title)
                }
                Spacer(minLength: 8)
                trailingNumbers
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(.horizontal, 10)
    }

  private var chipTitle: (chip: RunStatusNowChipKind, title: String)? {
        switch model {
        case .ridingNormal:
            return (.normal, RunStatusNowCopy.normalShort)
        case .waiting(let chip, let title, _, _):
            return (chip, title)
        case .endedTodayNormal, .serviceEnded:
            return nil
        }
    }

    @ViewBuilder
    private func statusPill(chip: RunStatusNowChipKind, title: String) -> some View {
        HStack(spacing: 6) {
            HubNowStatusChip(kind: chip)
            Text(title)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(TrainTheme.ink)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Palette.chipWell)
        }
    }

    @ViewBuilder
    private var trailingNumbers: some View {
        switch model {
        case .ridingNormal(let remaining, let until):
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(RunStatusNowCopy.after)
                    .font(.system(size: 15))
                    .foregroundStyle(TrainTheme.muted)
                Text(RunStatusLogic.formatHM(remaining))
                    .font(.system(size: 36, weight: .bold, design: .monospaced))
                    .foregroundStyle(TrainTheme.ink)
                HStack(spacing: 0) {
                    Text(until)
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    Text(RunStatusNowCopy.untilSuffix)
                        .font(.system(size: 13))
                }
                .foregroundStyle(TrainTheme.muted)
            }
        case .waiting(_, _, let untilNormal, _):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(RunStatusLogic.formatHM(untilNormal))
                    .font(.system(size: 36, weight: .bold, design: .monospaced))
                    .foregroundStyle(TrainTheme.ink)
                Text("\(RunStatusNowCopy.normalShort)\(RunStatusNowCopy.untilSuffix)")
                    .font(.system(size: 15))
                    .foregroundStyle(TrainTheme.muted)
            }
        case .endedTodayNormal, .serviceEnded:
            EmptyView()
        }
    }

    private var timelineRow: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let axis = timelineAxis()
            let bandTop: CGFloat = 0
            let bandHeight: CGFloat = 16
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Palette.outside)
                    .frame(width: width, height: bandHeight)
                    .offset(y: bandTop)

                ForEach(bands) { band in
                    let frame = bandFrame(band: band, width: width, axis: axis)
                    if frame.width > 0.5 {
                        bandShape(band: band, width: frame.width)
                            .frame(width: frame.width, height: bandHeight)
                            .offset(x: frame.minX, y: bandTop)
                            .overlay {
                                if band.isPast(relativeTo: now) {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(TrainTheme.surface.opacity(0.42))
                                }
                            }
                            .overlay {
                                if band.isReferenced(by: reading) {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .strokeBorder(Palette.reference, lineWidth: 2)
                                }
                            }
                    }
                }

                let nowX = x(of: now, width: width, axis: axis)
                nowMarker
                    .position(x: nowX, y: bandTop + bandHeight / 2)

                ForEach(bands) { band in
                    let frame = bandFrame(band: band, width: width, axis: axis)
                    if frame.width >= width * 0.06 {
                        Text(RunStatusColumnLayout.shortName(band.kind))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(labelColor(band.kind))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(width: frame.width)
                            .position(x: frame.midX, y: bandTop + bandHeight + 12)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
    }

    private var nowMarker: some View {
        ZStack(alignment: .top) {
            Rectangle()
                .fill(Palette.reference)
                .frame(width: 3, height: 24)
                .overlay {
                    Rectangle()
                        .strokeBorder(Color.white, lineWidth: 1.5)
                }
            Rectangle()
                .fill(Palette.reference)
                .frame(width: 12, height: 5)
                .offset(y: -2)
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func bandShape(band: RunStatusBand, width: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
        switch band.kind {
        case .normal:
            shape.fill(Palette.normal)
        case .dense:
            shape.fill(Palette.denseB)
                .overlay {
                    HubNowDenseStripeFill(stroke: Palette.denseA)
                        .clipShape(shape)
                }
        case .hold:
            shape.fill(Palette.hold)
        }
    }

    private func labelColor(_ kind: RunStatusKind) -> Color {
        switch kind {
        case .normal:
            return TrainTheme.ink
        case .dense:
            return TrainTheme.muted
        case .hold:
            return TrainTheme.muted
        }
    }

    private struct TimelineAxis {
        var layoutStart: Date
        var layoutEnd: Date
        var rangeStart: Date
        var rangeEnd: Date

        var layoutSpan: TimeInterval {
            max(1, layoutEnd.timeIntervalSince(layoutStart))
        }
    }

    private func timelineAxis() -> TimelineAxis {
        var axisStart = range.startsAt
        var axisEnd = range.endsAt
        if now < axisStart { axisStart = now }
        if now > axisEnd { axisEnd = now }
        let coreSpan = max(1, axisEnd.timeIntervalSince(axisStart))
        let pad = coreSpan * 0.03
        return TimelineAxis(
            layoutStart: axisStart.addingTimeInterval(-pad),
            layoutEnd: axisEnd.addingTimeInterval(pad),
            rangeStart: range.startsAt,
            rangeEnd: range.endsAt
        )
    }

    private func bandFrame(band: RunStatusBand, width: CGFloat, axis: TimelineAxis) -> CGRect {
        let rawStart = x(of: band.startsAt, width: width, axis: axis)
        let rawEnd = x(of: band.endsAt, width: width, axis: axis)
        let rangeMin = x(of: axis.rangeStart, width: width, axis: axis)
        let rangeMax = x(of: axis.rangeEnd, width: width, axis: axis)
        let clippedMin = max(rawStart, rangeMin)
        let clippedMax = min(rawEnd, rangeMax)
        let w = max(0, clippedMax - clippedMin)
        return CGRect(x: clippedMin, y: 0, width: w, height: 16)
    }

    private func x(of date: Date, width: CGFloat, axis: TimelineAxis) -> CGFloat {
        let fraction = date.timeIntervalSince(axis.layoutStart) / axis.layoutSpan
        return CGFloat(fraction) * width
    }

    private var accessibilityLabel: String {
        let top = topAccessibilityText
        let bandNames = bands.map { RunStatusColumnLayout.shortName($0.kind) }.joined(separator: " ")
        if bandNames.isEmpty {
            return top
        }
        return "\(top) \(bandNames)"
    }

    private var topAccessibilityText: String {
        switch model {
        case .ridingNormal(let remaining, let until):
            return "\(RunStatusNowCopy.normalLong) \(RunStatusNowCopy.after) \(RunStatusLogic.formatHM(remaining)) \(until)\(RunStatusNowCopy.untilSuffix)"
        case .waiting(_, let title, let untilNormal, let thenLength):
            return "\(title) \(RunStatusNowCopy.untilNormal) \(RunStatusLogic.formatHM(untilNormal)) \(RunStatusNowCopy.thenFrom) \(RunStatusLogic.formatHM(thenLength))"
        case .endedTodayNormal(_, let title):
            return "\(title) \(RunStatusNowCopy.normalEndedToday)"
        case .serviceEnded:
            return RunStatusNowCopy.serviceEndedToday
        }
    }
}

private struct HubNowStatusChip: View {
    var kind: RunStatusNowChipKind

    private let size = CGSize(width: 16, height: 22)

    var body: some View {
        Group {
            switch kind {
            case .beforeStart:
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(Color.clear)
            case .normal:
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(Color(red: 1, green: 176 / 255, blue: 0))
            case .dense:
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(Color(red: 1, green: 243 / 255, blue: 209 / 255))
            case .hold:
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(Color(red: 43 / 255, green: 44 / 255, blue: 46 / 255))
            }
        }
        .frame(width: size.width, height: size.height)
        .overlay { edgeOverlay }
        .overlay { denseOverlay }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var edgeOverlay: some View {
        switch kind {
        case .beforeStart:
            RoundedRectangle(cornerRadius: 1, style: .continuous)
                .strokeBorder(
                    Color(red: 60 / 255, green: 60 / 255, blue: 67 / 255, opacity: 0.62),
                    lineWidth: 1
                )
        case .hold:
            RoundedRectangle(cornerRadius: 1, style: .continuous)
                .strokeBorder(OpeningPanelTokens.RunStatusChrome.holdEdge, lineWidth: 1)
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var denseOverlay: some View {
        if kind == .dense {
            HubNowDenseStripeFill(stroke: Color(red: 242 / 255, green: 166 / 255, blue: 0))
                .clipShape(RoundedRectangle(cornerRadius: 1, style: .continuous))
        }
    }
}

private struct HubNowDenseStripeFill: View {
    var stroke: Color

    var body: some View {
        GeometryReader { geo in
            let step: CGFloat = 4
            Canvas { context, size in
                var x: CGFloat = -size.height
                while x < size.width + size.height {
                    var path = Path()
                    path.move(to: CGPoint(x: x, y: size.height))
                    path.addLine(to: CGPoint(x: x + size.height, y: 0))
                    context.stroke(path, with: .color(stroke), lineWidth: 2)
                    x += step
                }
            }
        }
    }
}