//
//  EstimateHeuristicTests.swift
//  Todo trainTests
//

import Foundation
import Testing
@testable import Todo_train

struct EstimateHeuristicTests {
    @Test func weightedEstimate_lowerMedianWithEqualWeights() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let three = scoredRides(durations: [900, 300, 600], score: 0.35, at: now)
        let oddResult = EstimateHeuristic.weightedEstimate(scored: three, at: now)
        #expect(oddResult?.seconds == 600)
        #expect(oddResult?.nEff == 3)
        #expect(oddResult?.contributorCount == 3)

        let four = scoredRides(durations: [300, 600, 900, 1200], score: 0.35, at: now)
        let evenResult = EstimateHeuristic.weightedEstimate(scored: four, at: now)
        // 下側重み付き中央値: 4 件等重みでは 2 * (1 + 1) >= 4 となる 2 番目 (600) を選ぶ。
        #expect(evenResult?.seconds == 600)
        #expect(evenResult?.nEff == 4)
        #expect(evenResult?.contributorCount == 4)
    }

    @Test func weightedEstimate_emptyOrZeroWeightIsNil() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        #expect(EstimateHeuristic.weightedEstimate(scored: [], at: now) == nil)
        let zeros = scoredRides(durations: [300, 600, 900, 1200], score: 0, at: now)
        #expect(EstimateHeuristic.weightedEstimate(scored: zeros, at: now) == nil)
    }

    @Test func weightedEstimate_unrelatedZeroSimilarityRidesDoNotChangeResult() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let calendar = Calendar(identifier: .gregorian)
        let query = RideSimilarity.Query(
            title: "週報作成",
            tagIDs: [],
            ticketID: nil,
            lineageGroupID: nil,
            at: now
        )
        let passing = [600.0, 900.0, 1200.0].map { duration in
            RideSimilarity.Ride(
                id: UUID(),
                ticketID: UUID(),
                title: "週報作成",
                tagIDs: [],
                lineageGroupID: nil,
                startedAt: now,
                activeSeconds: duration
            )
        }
        let unrelated = (0..<6).map { index in
            RideSimilarity.Ride(
                id: UUID(),
                ticketID: UUID(),
                title: "買い物\(index)",
                tagIDs: [],
                lineageGroupID: nil,
                startedAt: now,
                activeSeconds: 60
            )
        }
        let base = EstimateHeuristic.weightedEstimate(
            scored: RideSimilarity.rank(query: query, rides: passing, calendar: calendar),
            at: now
        )
        let withUnrelated = EstimateHeuristic.weightedEstimate(
            scored: RideSimilarity.rank(query: query, rides: passing + unrelated, calendar: calendar),
            at: now
        )
        #expect(base != nil)
        #expect(base?.seconds == withUnrelated?.seconds)
        #expect(base?.nEff == withUnrelated?.nEff)
        #expect(base?.contributorCount == withUnrelated?.contributorCount)
    }

    @Test func weightedEstimate_recentSameTitleOutweighsOldSameTitleWithFourteenDayHalfLife() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let calendar = Calendar(identifier: .gregorian)
        let query = RideSimilarity.Query(
            title: "週報作成",
            tagIDs: [],
            ticketID: nil,
            lineageGroupID: nil,
            at: now
        )
        let fourteenDaysAgo = now.addingTimeInterval(-14 * 86_400)
        // 旧 2 件 (10 分, 14 日前で重み 0.5*sim) vs 新 2 件 (30 分, 当日で重み 1.0*sim):
        // W = 3*sim, n_eff = 9/2.5 = 3.6 >= 3。旧 2 件の累積は 1.0*sim (2*1.0 < 3.0)、新 1 件目で 30 分になる。
        let rides = [
            RideSimilarity.Ride(id: UUID(), ticketID: UUID(), title: "週報作成", tagIDs: [], lineageGroupID: nil, startedAt: fourteenDaysAgo, activeSeconds: 600),
            RideSimilarity.Ride(id: UUID(), ticketID: UUID(), title: "週報作成", tagIDs: [], lineageGroupID: nil, startedAt: fourteenDaysAgo, activeSeconds: 600),
            RideSimilarity.Ride(id: UUID(), ticketID: UUID(), title: "週報作成", tagIDs: [], lineageGroupID: nil, startedAt: now, activeSeconds: 1800),
            RideSimilarity.Ride(id: UUID(), ticketID: UUID(), title: "週報作成", tagIDs: [], lineageGroupID: nil, startedAt: now, activeSeconds: 1800),
        ]
        let scored = RideSimilarity.rank(query: query, rides: rides, calendar: calendar)
        let estimate = EstimateHeuristic.weightedEstimate(scored: scored, at: now)
        #expect(estimate?.seconds == 1800)
        #expect(estimate?.contributorCount == 4)
        #expect((estimate?.nEff ?? 0) >= 3)
    }

    @Test func weightedEstimate_requiresKishEffectiveSamplesAtLeastThree() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        // 等重み 2 件は n_eff = 2 < 3 -> nil
        let two = scoredRides(durations: [600, 900], score: 1.0, at: now)
        #expect(EstimateHeuristic.weightedEstimate(scored: two, at: now) == nil)

        // 支配的な 1 件 (w=3) + 極小重みの 5 件 (w=0.05) + 無関係 (w=0) -> 件数は 6 でも n_eff < 3 -> nil
        let dominant = scoredRides(durations: [1800], score: 3.0, at: now)
        let tiny = scoredRides(durations: [300, 400, 500, 600, 700], score: 0.05, at: now)
        let zero = scoredRides(durations: [100, 200], score: 0, at: now)
        #expect(EstimateHeuristic.weightedSamples(scored: dominant + tiny + zero, at: now).count == 6)
        #expect(EstimateHeuristic.weightedEstimate(scored: dominant + tiny + zero, at: now) == nil)

        // 同日の等重み 3 件 -> 値が出て n_eff == 3
        let three = scoredRides(durations: [600, 900, 1200], score: 0.378, at: now)
        let passing = EstimateHeuristic.weightedEstimate(scored: three, at: now)
        #expect(passing?.seconds == 900)
        #expect(passing?.nEff == 3)
        #expect(passing?.contributorCount == 3)
    }

    @Test func weightedEstimate_isDeterministicAcrossReversalsAndTieShuffles() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let ids = (0..<4).map { _ in UUID() }.sorted { $0.uuidString < $1.uuidString }
        let rides: [RideSimilarity.ScoredRide] = [
            scoredRide(id: ids[3], startedAt: now.addingTimeInterval(-120), activeSeconds: 600, score: 1.0),
            scoredRide(id: ids[1], startedAt: now, activeSeconds: 600, score: 1.0),
            scoredRide(id: ids[0], startedAt: now, activeSeconds: 600, score: 1.0),
            scoredRide(id: ids[2], startedAt: now.addingTimeInterval(-60), activeSeconds: 1200, score: 1.0),
        ]
        let forward = EstimateHeuristic.weightedEstimate(scored: rides, at: now)
        let reversed = EstimateHeuristic.weightedEstimate(scored: rides.reversed(), at: now)
        let rotated = EstimateHeuristic.weightedEstimate(scored: Array(rides.dropFirst(2) + rides.prefix(2)), at: now)
        #expect(forward != nil)
        #expect(forward == reversed)
        #expect(forward == rotated)
        // 同秒は発車が新しい順、同発車は id 昇順。
        #expect(forward?.contributors.map(\.ride.id) == [ids[0], ids[1], ids[3], ids[2]])
    }

    @Test func snapToPresetMinutes_roundsToNearest() {
        #expect(EstimateHeuristic.snapToPresetMinutes(22 * 60) == 20)
        #expect(EstimateHeuristic.snapToPresetMinutes(27 * 60) == 30)
        #expect(EstimateHeuristic.snapToPresetMinutes(5 * 60) == 5)
        #expect(EstimateHeuristic.snapToPresetMinutes(60 * 60) == 60)
    }

    @Test func snapToPresetMinutes_tiePrefersLower() {
        // Midpoint between 20 and 30 is 25 → equal distance; prefer lower (20).
        #expect(EstimateHeuristic.snapToPresetMinutes(25 * 60) == 20)
    }

    @Test func suggestion_requiresEffectiveSamples() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let two = EstimateHeuristic.weightedEstimate(
            scored: scoredRides(durations: [600, 900], score: 1.0, at: now),
            at: now
        )
        #expect(EstimateHeuristic.suggestion(from: two) == nil)

        let three = EstimateHeuristic.weightedEstimate(
            scored: scoredRides(durations: [600, 900, 1200], score: 1.0, at: now),
            at: now
        )
        let suggestion = EstimateHeuristic.suggestion(from: three)
        #expect(suggestion?.sampleCount == 3)
        #expect(suggestion?.minutes == 15) // median 900s = 15m
    }

    @Test func caption_format() {
        #expect(
            EstimateHeuristic.caption(minutes: 20, sampleCount: 5)
                == "過去の中央値 約20分（5件）"
        )
    }

    @Test func arrivedRides_dropsImmediateArrivalButKeepsEarlyFinish() {
        let ticket = Ticket(title: "T", estimatedSeconds: 30 * 60)
        let immediate = ride(ticket: ticket, active: 8, estimate: 30 * 60)
        let almostMinute = ride(ticket: ticket, active: 59, estimate: 30 * 60)
        let justRode = ride(ticket: ticket, active: 60, estimate: 30 * 60)
        let earlyFinish = ride(ticket: ticket, active: 8 * 60, estimate: 30 * 60)

        let samples = EstimateHeuristic.arrivedSamples(
            from: [immediate, almostMinute, justRode, earlyFinish],
            matchingAnyTagIDs: nil
        )
        #expect(samples == [60, 8 * 60])
    }

    private func scoredRides(
        durations: [TimeInterval],
        score: Double,
        at date: Date
    ) -> [RideSimilarity.ScoredRide] {
        durations.map { duration in
            scoredRide(id: UUID(), startedAt: date, activeSeconds: duration, score: score)
        }
    }

    private func scoredRide(
        id: UUID,
        startedAt: Date,
        activeSeconds: TimeInterval,
        score: Double
    ) -> RideSimilarity.ScoredRide {
        RideSimilarity.ScoredRide(
            ride: RideSimilarity.Ride(
                id: id,
                ticketID: UUID(),
                title: "T",
                tagIDs: [],
                lineageGroupID: nil,
                startedAt: startedAt,
                activeSeconds: activeSeconds
            ),
            cues: RideSimilarity.CueScores(
                titleNGram: score > 0 ? 1 : 0,
                tag: 0,
                lineage: 0,
                sameTicket: 0,
                hourAffinity: 0
            ),
            score: score
        )
    }

    private func ride(ticket: Ticket, active: TimeInterval, estimate: Int) -> WorkSession {
        let session = WorkSession(
            startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            estimatedSecondsAtStart: estimate,
            ticket: ticket
        )
        session.endedAt = session.startedAt.addingTimeInterval(active)
        session.outcome = .arrived
        session.accumulatedActiveSeconds = active
        session.budgetSecondsAtStart = estimate
        return session
    }
}
