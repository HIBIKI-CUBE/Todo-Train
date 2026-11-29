//
//  BoardingForecast.swift
//  Todo train
//
//  Wall-clock if boarded now, plus a prediction (not a recorded arrival).
//  Samples come from RideSimilarity. On-device model may refine minutes.
//

import Foundation

enum BoardingForecast {
    struct Snapshot: Equatable, Sendable {
        var scheduledArrival: Date
        var scheduledMinutes: Int
        var predictedArrival: Date?
        var predictedMinutes: Int?
        var sampleCount: Int

        var scheduledScaleMinutes: Int {
            TicketDurationScale.clampedMinutes(scheduledMinutes)
        }

        var predictedScaleMinutes: Int? {
            predictedMinutes.map(TicketDurationScale.clampedMinutes)
        }

        var hasPrediction: Bool { predictedArrival != nil && predictedMinutes != nil }

        /// Caret caption only. Hidden when it would duplicate the scheduled hero clock.
        var showsPredictedClock: Bool {
            guard hasPrediction, let predictedMinutes else { return false }
            return predictedMinutes != scheduledMinutes
        }

        func withPredictedMinutes(_ minutes: Int?, now: Date) -> Snapshot {
            guard let minutes else { return self }
            let clamped = max(minutes, 1)
            var copy = self
            copy.predictedMinutes = clamped
            copy.predictedArrival = now.addingTimeInterval(TimeInterval(clamped * 60))
            return copy
        }
    }

    static func tagFilter(for ticket: Ticket) -> Set<UUID>? {
        let ids = Set(ticket.tags.map(\.id))
        return ids.isEmpty ? nil : ids
    }

    static func make(
        now: Date,
        ticket: Ticket,
        sessions: [WorkSession],
        calendar: Calendar = .current
    ) -> Snapshot {
        let selection = RideSimilarity.select(
            title: ticket.title,
            tagIDs: tagFilter(for: ticket) ?? [],
            ticket: ticket,
            sessions: sessions,
            now: now,
            calendar: calendar
        )
        let weighted = EstimateHeuristic.weightedSamples(scored: selection.scored, at: now)
        let estimate = EstimateHeuristic.weightedEstimate(from: weighted)
        return make(
            now: now,
            estimatedSeconds: ticket.estimatedSeconds,
            estimate: estimate,
            contributorCount: weighted.count
        )
    }

    static func make(
        now: Date,
        estimatedSeconds: Int,
        sessions: [WorkSession],
        matchingAnyTagIDs tagIDs: Set<UUID>?,
        calendar: Calendar = .current
    ) -> Snapshot {
        let selection = RideSimilarity.select(
            title: "",
            tagIDs: tagIDs ?? [],
            ticket: nil,
            sessions: sessions,
            now: now,
            calendar: calendar
        )
        let weighted = EstimateHeuristic.weightedSamples(scored: selection.scored, at: now)
        let estimate = EstimateHeuristic.weightedEstimate(from: weighted)
        return make(
            now: now,
            estimatedSeconds: estimatedSeconds,
            estimate: estimate,
            contributorCount: weighted.count
        )
    }

    private static func make(
        now: Date,
        estimatedSeconds: Int,
        estimate: EstimateHeuristic.WeightedEstimate?,
        contributorCount: Int
    ) -> Snapshot {
        let scheduled = max(estimatedSeconds, 0)
        let scheduledMinutes = max(scheduled / 60, 1)
        let scheduledArrival = now.addingTimeInterval(TimeInterval(scheduled))
        guard let predicted = predictedDuration(from: estimate) else {
            return Snapshot(
                scheduledArrival: scheduledArrival,
                scheduledMinutes: scheduledMinutes,
                predictedArrival: nil,
                predictedMinutes: nil,
                sampleCount: contributorCount
            )
        }
        return Snapshot(
            scheduledArrival: scheduledArrival,
            scheduledMinutes: scheduledMinutes,
            predictedArrival: now.addingTimeInterval(predicted.seconds),
            predictedMinutes: predicted.minutes,
            sampleCount: predicted.sampleCount
        )
    }

    /// Weighted median minutes, not snapped to presets. Nil below the n_eff floor.
    nonisolated static func predictedDuration(
        from estimate: EstimateHeuristic.WeightedEstimate?
    ) -> (seconds: TimeInterval, minutes: Int, sampleCount: Int)? {
        guard let estimate else { return nil }
        let minutes = max(Int((estimate.seconds / 60).rounded()), 1)
        return (estimate.seconds, minutes, estimate.contributorCount)
    }

    static func timeString(from date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    static func predictedTimeString(from date: Date, timeZone: TimeZone = .current) -> String {
        "約 \(timeString(from: date, timeZone: timeZone))"
    }

    /// Wall-clock if you board now — the printed estimate, not remaining time.
    static let scheduledHeadline = "予定の到着"
    /// Forecast, not a recorded arrival.
    static let predictedHeadline = "予測の到着"

    static func durationLabel(minutes: Int) -> String {
        "\(minutes)分"
    }

    static func predictedDurationLabel(minutes: Int) -> String {
        "約\(minutes)分"
    }

    static func predictedCaption(minutes: Int, sampleCount: Int) -> String {
        "予測 約\(minutes)分 · 参考\(sampleCount)件"
    }

    static func forecastContext(
        ticket: Ticket,
        sessions: [WorkSession],
        now: Date,
        calendar: Calendar = .current
    ) -> ArrivalForecastContext? {
        let selection = RideSimilarity.select(
            title: ticket.title,
            tagIDs: tagFilter(for: ticket) ?? [],
            ticket: ticket,
            sessions: sessions,
            now: now,
            calendar: calendar
        )
        guard let estimate = EstimateHeuristic.weightedEstimate(scored: selection.scored, at: now),
              let predicted = predictedDuration(from: estimate) else {
            return nil
        }
        let contributorIDs = Set(estimate.contributors.map(\.ride.id))
        let chosen = selection.eligible.filter { contributorIDs.contains($0.id) }
        return ArrivalForecast.context(
            ticket: ticket,
            rides: chosen,
            pooled: chosen,
            medianMinutes: predicted.minutes,
            now: now,
            calendar: calendar
        )
    }
}
