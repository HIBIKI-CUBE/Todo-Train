//
//  HubOccupancyStationSign.swift
//  Todo train
//
//  Hub の駅名標。運行サマリの帯から混雑の計器だけを残したもの。
//

import SwiftUI

struct HubOccupancyStationSign: View {
    @Environment(SessionManager.self) private var sessionManager

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let fit = sessionManager.timetableFit(at: context.date)
            TimetableOccupancyMeter(
                rows: TimetableFit.occupancyRows(
                    fit: fit,
                    now: context.date,
                    calendar: sessionManager.calendar
                ),
                marks: TimetableFit.occupancyMarks(fit: fit, now: context.date),
                chrome: .grouped
            )
            .opacity(sessionManager.isInService || sessionManager.needsServiceDayEndPrompt ? 1 : 0.32)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
