//
//  HubLandscapeDepartTimelineTests.swift
//  Todo trainTests
//

import CoreGraphics
import SwiftUI
import Testing
@testable import Todo_train

@MainActor
struct HubLandscapeDepartTimelineTests {
    private let rest = CGPoint(x: 631, y: 169.5)
    private let board = CGRect(x: 8, y: 8, width: 378, height: 230)
    private let destinationX: CGFloat = 1161

    @Test func constants_matchTheMock() {
        #expect(HubLandscapeDepartTimeline.sideLeaveDuration == 0.22)
        #expect(HubLandscapeDepartTimeline.sideLeaveShift == 90)
        #expect(HubLandscapeDepartTimeline.sideLeaveStagger == 0.014)
        #expect(HubLandscapeDepartTimeline.settleDuration == 0.26)
        #expect(HubLandscapeDepartTimeline.infoLeaveDelay == 0.06)
        #expect(HubLandscapeDepartTimeline.infoLeaveDuration == 0.26)
        #expect(HubLandscapeDepartTimeline.infoLeaveShift == 520)
        #expect(HubLandscapeDepartTimeline.signEnterDelay == 0.18)
        #expect(HubLandscapeDepartTimeline.signEnterDuration == 0.26)
        #expect(HubLandscapeDepartTimeline.signEnterShift == 480)
        #expect(HubLandscapeDepartTimeline.flyWait == 0.76)
        #expect(HubLandscapeDepartTimeline.flyDuration == 0.28)
        #expect(HubLandscapeDepartTimeline.flyPower == 3)
        #expect(HubLandscapeDepartTimeline.flyEdge == 20)
        #expect(HubLandscapeDepartTimeline.dimFadeDuration == 0.42)
        #expect(HubLandscapeDepartTimeline.lead(for: .board) == 0.36)
        #expect(HubLandscapeDepartTimeline.lead(for: .held(offset: .zero)) == 0)
        #expect(HubLandscapeDepartTimeline.lead(for: .deck(center: .zero, tiltDegrees: 0)) == 0)
    }

    @Test func flyStart_waitsForTheSignThenTheHold() {
        #expect(abs(HubLandscapeDepartTimeline.flyStart(signAlreadyShown: true) - 1.02) < 0.01)
        #expect(abs(HubLandscapeDepartTimeline.flyStart(signAlreadyShown: false) - 1.20) < 0.01)
        let boardStart = HubLandscapeDepartTimeline.lead(for: .board)
            + HubLandscapeDepartTimeline.flyStart(signAlreadyShown: false)
        #expect(abs(boardStart - 1.56) < 0.01)
    }

    @Test func curves_followTheCubicBeziers() {
        #expect(abs(HubLandscapeDepartTimeline.settleCurve.value(at: 0.25) - 0.7611) < 0.001)
        #expect(abs(HubLandscapeDepartTimeline.settleCurve.value(at: 0.5) - 0.9499) < 0.001)
        #expect(abs(HubLandscapeDepartTimeline.settleCurve.value(at: 0.75) - 0.9930) < 0.001)
        #expect(abs(HubLandscapeDepartTimeline.signEnterCurve.value(at: 0.25) - 0.8425) < 0.001)
        #expect(abs(HubLandscapeDepartTimeline.signEnterCurve.value(at: 0.5) - 0.9656) < 0.001)
        #expect(abs(HubLandscapeDepartTimeline.signEnterCurve.value(at: 0.75) - 0.9949) < 0.001)
    }

    @Test func held_settlesToRestThenFlies() throws {
        let source = HubLandscapeDeparture.Source.held(offset: CGSize(width: 150, height: 0))
        let start = try pose(source, at: 0)
        #expect(abs(start.center.x - 781) < 0.01)
        #expect(abs(start.center.y - rest.y) < 0.01)

        let mid = try pose(source, at: 0.13)
        #expect(abs(mid.center.x - 638.51) < 0.05)
        #expect(abs(mid.center.y - rest.y) < 0.05)

        let settled = try pose(source, at: 0.26)
        expectRest(settled)
        #expect(settled.scale == 1)
        #expect(settled.opacity == 1)

        let waiting = try pose(source, at: 0.5)
        expectRest(waiting)

        let flyStart = try pose(source, at: 1.02)
        #expect(abs(flyStart.center.x - 631) < 0.01)
        #expect(abs(flyStart.center.y - 169.5) < 0.01)
        #expect(flyStart.scale == 1)

        let half = try pose(source, at: 1.16)
        #expect(abs(half.center.x - 697.25) < 0.01)
        #expect(abs(half.center.y - 169.5) < 0.01)
        #expect(half.scale == 1)

        let gone = try pose(source, at: 1.30)
        #expect(abs(gone.center.x - 1161) < 0.01)
        #expect(abs(gone.center.y - 169.5) < 0.01)
        #expect(gone.scale == 1)

        let capped = try pose(source, at: 2.0)
        #expect(abs(capped.center.x - 1161) < 0.01)
        #expect(abs(capped.center.y - 169.5) < 0.01)
        #expect(capped.scale == 1)
    }

    @Test func deck_settlesCenterAndTilt() throws {
        let source = HubLandscapeDeparture.Source.deck(
            center: CGPoint(x: 700, y: 300),
            tiltDegrees: 3
        )
        let start = try pose(source, at: 0)
        #expect(abs(start.center.x - 700) < 0.01)
        #expect(abs(start.center.y - 300) < 0.01)
        #expect(abs(start.tiltDegrees - 3) < 0.01)

        let mid = try pose(source, at: 0.13)
        #expect(abs(mid.center.x - 634.45) < 0.01)
        #expect(abs(mid.center.y - 176.03) < 0.01)
        #expect(abs(mid.tiltDegrees - 0.150) < 0.02)

        let settled = try pose(source, at: 0.26)
        expectRest(settled)
        #expect(abs(settled.tiltDegrees) < 0.01)
    }

    @Test func board_emergesFromTheHeadRowThenFlies() throws {
        #expect(HubLandscapeDepartTimeline.flightPose(
            elapsed: 0.05,
            source: .board,
            restCenter: rest,
            boardFrame: board,
            destinationCenterX: destinationX
        ) == nil)

        let emerge = try pose(.board, at: 0.10)
        let head = CGPoint(
            x: board.midX,
            y: board.minY + HubDepartureBoard.Layout.headRowCenterY
        )
        #expect(abs(emerge.center.x - head.x) < 0.01)
        #expect(abs(emerge.center.y - head.y) < 0.01)
        #expect(abs(emerge.scale - 0.2) < 0.01)
        #expect(abs(emerge.opacity) < 0.01)
        #expect(emerge.tiltDegrees == 0)

        let mid = try pose(.board, at: 0.23)
        let eased = 0.875
        #expect(abs(mid.scale - 0.9) < 0.01)
        #expect(abs(mid.opacity - 1) < 0.01)
        #expect(abs(mid.center.x - (head.x + CGFloat(eased) * (rest.x - head.x))) < 0.01)
        #expect(abs(mid.center.y - (head.y + CGFloat(eased) * (rest.y - head.y))) < 0.01)

        let settled = try pose(.board, at: 0.36)
        expectRest(settled)
        #expect(abs(settled.scale - 1) < 0.01)

        let holding = try pose(.board, at: 1.56)
        expectRest(holding)

        let half = try pose(.board, at: 1.70)
        #expect(abs(half.center.x - 697.25) < 0.01)
        #expect(abs(half.center.y - rest.y) < 0.01)

        let gone = try pose(.board, at: 1.84)
        #expect(abs(gone.center.x - 1161) < 0.01)
        #expect(abs(gone.center.y - rest.y) < 0.01)
    }

    @Test func sign_entersForBoardAndDeckAndStaysOffWhileHeld() {
        #expect(sign(.board, at: 0.53) == nil)
        let boardIn = sign(.board, at: 0.54)
        #expect(boardIn?.opacity == 1)
        #expect(abs((boardIn?.offsetX ?? 0) - (-480)) < 0.01)
        let boardMid = sign(.board, at: 0.67)
        #expect(abs((boardMid?.offsetX ?? 0) - (-16.53)) < 0.05)
        let boardDone = sign(.board, at: 0.80)
        #expect(abs(boardDone?.offsetX ?? 1) < 0.01)

        #expect(sign(.held(offset: CGSize(width: 40, height: -10)), at: 0) == nil)
        #expect(sign(.held(offset: .zero), at: 0.18) == nil)
        #expect(sign(.held(offset: .zero), at: 1.2) == nil)

        let deck = HubLandscapeDeparture.Source.deck(center: CGPoint(x: 700, y: 300), tiltDegrees: 3)
        #expect(sign(deck, at: 0.17) == nil)
        let deckIn = sign(deck, at: 0.18)
        #expect(abs((deckIn?.offsetX ?? 0) - (-480)) < 0.01)
        #expect(deckIn?.opacity == 1)
        let deckDone = sign(deck, at: 0.44)
        #expect(abs(deckDone?.offsetX ?? 1) < 0.01)
    }

    @Test func sideLeave_staggersFourteenMilliseconds() {
        let stagger = HubLandscapeDepartTimeline.sideLeaveStagger
        #expect(abs(Double(0) * stagger) < 0.01)
        #expect(abs(Double(3) * stagger - 0.042) < 0.01)
        #expect(abs(HubLandscapeDepartTimeline.sideLeaveDuration + Double(5) * stagger - 0.29) < 0.01)
    }

    private func pose(
        _ source: HubLandscapeDeparture.Source,
        at elapsed: TimeInterval
    ) throws -> HubLandscapeDepartTimeline.FlightPose {
        try #require(HubLandscapeDepartTimeline.flightPose(
            elapsed: elapsed,
            source: source,
            restCenter: rest,
            boardFrame: board,
            destinationCenterX: destinationX
        ))
    }

    private func expectRest(_ pose: HubLandscapeDepartTimeline.FlightPose) {
        #expect(abs(pose.center.x - rest.x) < 0.01)
        #expect(abs(pose.center.y - rest.y) < 0.01)
    }

    private func sign(
        _ source: HubLandscapeDeparture.Source,
        at elapsed: TimeInterval
    ) -> (offsetX: CGFloat, opacity: Double)? {
        HubLandscapeDepartTimeline.signPose(elapsed: elapsed, source: source)
    }
}
