//
//  EstimateHeuristic.swift
//  Todo train
//

import Foundation
import TodoTrainSync

enum EstimateHeuristic {
    static let presets = EstimateChips.ticketPresets
    static let minimumSampleCount = 3
    nonisolated static let minimumEffectiveSamples = 3.0
    static let defaultHighlightMinutes = 30
    /// Below this, an arrival is 開始忘れ→すぐ到着, not a ride to learn from.
    /// Genuine 早着 that already rode for a while stays in the sample.
    nonisolated static let immediateArrivalLimitSeconds: TimeInterval = 60

    nonisolated struct WeightedSample: Equatable, Sendable {
        var ride: RideSimilarity.Ride
        var weight: Double
    }

    nonisolated struct WeightedEstimate: Equatable, Sendable {
        var seconds: TimeInterval
        var nEff: Double
        var contributorCount: Int
        var contributors: [WeightedSample]
    }

    /// 正の重みを持つ乗車だけを取り出し、所要時間昇順・発車新しい順・id 昇順で並べる。
    nonisolated static func weightedSamples(
        scored: [RideSimilarity.ScoredRide],
        at queryAt: Date
    ) -> [WeightedSample] {
        var samples: [WeightedSample] = []
        samples.reserveCapacity(scored.count)
        for item in scored {
            let weight = RideSimilarity.weight(of: item, at: queryAt)
            guard weight > 0 else { continue }
            samples.append(WeightedSample(ride: item.ride, weight: weight))
        }
        return sortedWeightedSamples(samples)
    }

    /// 下側重み付き中央値と Kish n_eff。総重み 0 または n_eff < 3 は nil。
    nonisolated static func weightedEstimate(
        scored: [RideSimilarity.ScoredRide],
        at queryAt: Date
    ) -> WeightedEstimate? {
        weightedEstimate(from: weightedSamples(scored: scored, at: queryAt))
    }

    /// すでに重み付けされた乗車だけを受け取る共有経路。無重みの秒列は受け取らない。
    nonisolated static func weightedEstimate(
        from weightedSamples: [WeightedSample]
    ) -> WeightedEstimate? {
        let positive = sortedWeightedSamples(
            weightedSamples.filter { $0.weight > 0 && $0.weight.isFinite }
        )
        guard !positive.isEmpty,
              let maxWeight = positive.map(\.weight).max(),
              maxWeight > 0 else {
            return nil
        }
        var totalWeight = 0.0
        var totalWeightSquared = 0.0
        for sample in positive {
            let normalized = sample.weight / maxWeight
            totalWeight += normalized
            totalWeightSquared += normalized * normalized
        }
        guard totalWeight > 0, totalWeightSquared > 0 else { return nil }
        let nEff = (totalWeight * totalWeight) / totalWeightSquared
        guard nEff >= minimumEffectiveSamples else { return nil }

        var cumulative = 0.0
        var medianSeconds = positive[positive.count - 1].ride.activeSeconds
        for sample in positive {
            cumulative += sample.weight / maxWeight
            if 2 * cumulative >= totalWeight {
                medianSeconds = sample.ride.activeSeconds
                break
            }
        }
        return WeightedEstimate(
            seconds: medianSeconds,
            nEff: nEff,
            contributorCount: positive.count,
            contributors: positive
        )
    }

    nonisolated private static func sortedWeightedSamples(
        _ samples: [WeightedSample]
    ) -> [WeightedSample] {
        samples.sorted { lhs, rhs in
            if lhs.ride.activeSeconds != rhs.ride.activeSeconds {
                return lhs.ride.activeSeconds < rhs.ride.activeSeconds
            }
            if lhs.ride.startedAt != rhs.ride.startedAt {
                return lhs.ride.startedAt > rhs.ride.startedAt
            }
            return lhs.ride.id.uuidString < rhs.ride.id.uuidString
        }
    }

    /// Nearest preset minutes in `presets` (ties prefer the lower preset).
    static func snapToPresetMinutes(_ seconds: TimeInterval) -> Int {
        let minutes = Int((seconds / 60).rounded())
        return presets.min(by: { lhs, rhs in
            let dL = abs(lhs - minutes)
            let dR = abs(rhs - minutes)
            if dL == dR { return lhs < rhs }
            return dL < dR
        }) ?? defaultHighlightMinutes
    }

    /// Suggestion for UI from the shared weighted estimate: snapped preset minutes + w>0 count.
    static func suggestion(from estimate: WeightedEstimate?) -> (minutes: Int, sampleCount: Int)? {
        guard let estimate else { return nil }
        return (snapToPresetMinutes(estimate.seconds), estimate.contributorCount)
    }

    /// Past arrivals scored by `RideSimilarity`, then weighted median snapped to presets.
    @MainActor
    static func suggestion(
        title: String,
        tagIDs: Set<UUID> = [],
        ticket: Ticket? = nil,
        sessions: [WorkSession],
        now: Date = .now,
        calendar: Calendar = .current
    ) -> (minutes: Int, sampleCount: Int)? {
        let selection = RideSimilarity.select(
            title: title,
            tagIDs: tagIDs,
            ticket: ticket,
            sessions: sessions,
            now: now,
            calendar: calendar
        )
        return suggestion(from: weightedEstimate(scored: selection.scored, at: now))
    }

    static func caption(minutes: Int, sampleCount: Int) -> String {
        "過去の中央値 約\(minutes)分（\(sampleCount)件）"
    }

    nonisolated struct ArrivedRide: Equatable, Sendable {
        var id: UUID
        var ticketID: UUID?
        var title: String
        var tagIDs: Set<UUID>
        var startedAt: Date
        var activeSeconds: TimeInterval
        var estimatedSeconds: Int
        var budgetSeconds: Int
        var extensionAddedSeconds: Int
        var extensionReasons: [String]
        var punctuality: ArrivalPunctuality
        /// Sum of stored `macActiveSeconds` on pauses held by `user`.
        var pauseInputSeconds: TimeInterval
    }

    /// Arrived rides, optionally filtered by tag IDs (any match).
    static func arrivedRides(
        from sessions: [WorkSession],
        matchingAnyTagIDs tagIDs: Set<UUID>?
    ) -> [ArrivedRide] {
        sessions.compactMap { session -> ArrivedRide? in
            guard session.endedAt != nil, session.outcome == .arrived else { return nil }
            guard session.accumulatedActiveSeconds >= immediateArrivalLimitSeconds else { return nil }
            if let tagIDs, !tagIDs.isEmpty {
                let ticketTags = Set(session.ticket?.tags.map(\.id) ?? [])
                guard !ticketTags.isDisjoint(with: tagIDs) else { return nil }
            }
            let added = session.extensions.reduce(0) { $0 + $1.addedSeconds }
            let reasons = session.extensions.compactMap { extensionRecord -> String? in
                let reason = extensionRecord.reason?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return reason.isEmpty ? nil : String(reason.prefix(40))
            }
            return ArrivedRide(
                id: session.id,
                ticketID: session.ticket?.id,
                title: session.ticket?.title ?? "",
                tagIDs: Set(session.ticket?.tags.map(\.id) ?? []),
                startedAt: session.startedAt,
                activeSeconds: session.accumulatedActiveSeconds,
                estimatedSeconds: session.estimatedSecondsAtStart,
                budgetSeconds: session.activeBudgetSeconds,
                extensionAddedSeconds: added,
                extensionReasons: reasons,
                punctuality: Punctuality.classify(session),
                pauseInputSeconds: ForecastExclusion.pauseInputSeconds(
                    session.pauses.map {
                        PauseInputReading(heldByRaw: $0.heldByRaw, macActiveSeconds: $0.macActiveSeconds)
                    }
                )
            )
        }
    }

    /// Collect active seconds from arrived sessions, optionally filtered by tag IDs (any match).
    static func arrivedSamples(
        from sessions: [WorkSession],
        matchingAnyTagIDs tagIDs: Set<UUID>?
    ) -> [TimeInterval] {
        arrivedRides(from: sessions, matchingAnyTagIDs: tagIDs).map(\.activeSeconds)
    }
}
