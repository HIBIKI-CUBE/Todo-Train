//
//  SessionManagerBoardingTests.swift
//  Todo trainTests
//

import Foundation
import SwiftData
import Testing
import TodoTrainSync
@testable import Todo_train

@MainActor
struct SessionManagerBoardingTests {
    @Test func startService_thenBoard_setsRunning() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let ticket = try SessionManagerFixtures.makeTicket(context)

        try manager.board(ticket: ticket)

        #expect(manager.phase == .running)
        #expect(manager.activeSession?.ticket?.id == ticket.id)
        #expect(manager.elapsedSeconds >= 0)
    }

    @Test func cannotBoard_withoutService() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness()
        let ticket = try SessionManagerFixtures.makeTicket(context)

        #expect(throws: SessionError.noActiveService) {
            try manager.board(ticket: ticket)
        }
    }

    @Test func cannotBoard_secondTicket_whileRunning() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let a = try SessionManagerFixtures.makeTicket(context, title: "A")
        let b = try SessionManagerFixtures.makeTicket(context, title: "B")

        try manager.board(ticket: a)

        #expect(throws: SessionError.alreadyBoarding) {
            try manager.board(ticket: b)
        }
    }

    @Test func pause_accumulatesElapsed_andStopsGrowth() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let ticket = try SessionManagerFixtures.makeTicket(context, seconds: 600)

        try manager.board(ticket: ticket)
        clock.advance(by: 120)
        manager.reconcile()
        let elapsedBeforePause = manager.elapsedSeconds

        try manager.pause()
        #expect(manager.phase == .paused)
        #expect(elapsedBeforePause == 120)

        clock.advance(by: 300)
        manager.reconcile()
        #expect(manager.elapsedSeconds == 120)
    }

    @Test func resume_continuesFromPaused() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let ticket = try SessionManagerFixtures.makeTicket(context, seconds: 600)

        try manager.board(ticket: ticket)
        clock.advance(by: 60)
        try manager.pause()
        clock.advance(by: 100)
        try manager.resume()
        clock.advance(by: 30)
        manager.reconcile()

        #expect(manager.phase == .running)
        #expect(manager.elapsedSeconds == 90)
    }

    @Test func pause_recordsInterval_untilResume() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let ticket = try SessionManagerFixtures.makeTicket(context, seconds: 600)

        try manager.board(ticket: ticket)
        clock.advance(by: 60)
        try manager.pause()

        let session = try #require(manager.activeSession)
        #expect(session.pauses.count == 1)
        #expect(session.pauses.first?.startedAt == clock.now)
        #expect(session.pauses.first?.endedAt == nil)

        clock.advance(by: 180)
        try manager.resume()

        let pause = try #require(session.pauses.first)
        #expect(pause.endedAt == clock.now)
        #expect(pause.endedAt?.timeIntervalSince(pause.startedAt) == 180)
        #expect(session.pauses.filter { $0.endedAt == nil }.isEmpty)
    }

    @Test func pause_secondInterval_appendsAnotherRecord() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let ticket = try SessionManagerFixtures.makeTicket(context, seconds: 600)
        try manager.board(ticket: ticket)
        try manager.pause()
        clock.advance(by: 30)
        try manager.resume()
        clock.advance(by: 20)
        try manager.pause()
        clock.advance(by: 40)
        try manager.resume()

        let session = try #require(manager.activeSession)
        let pauses = session.pauses.sorted { $0.startedAt < $1.startedAt }
        #expect(pauses.count == 2)
        #expect(pauses[0].endedAt?.timeIntervalSince(pauses[0].startedAt) == 30)
        #expect(pauses[1].endedAt?.timeIntervalSince(pauses[1].startedAt) == 40)
    }

    @Test func switchBoard_recordsPauseOnParkedRide() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let a = try SessionManagerFixtures.makeTicket(context, title: "A", seconds: 600)
        let b = try SessionManagerFixtures.makeTicket(context, title: "B", seconds: 300)
        try manager.board(ticket: a)
        clock.advance(by: 90)
        try manager.switchBoard(ticket: b)

        let parked = try #require(manager.pausedSessions.first)
        #expect(parked.pauses.count == 1)
        #expect(parked.pauses.first?.endedAt == nil)
        #expect(parked.pauses.first?.startedAt == clock.now)
    }

    @Test func arrive_whilePaused_closesOpenPause() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let ticket = try SessionManagerFixtures.makeTicket(context, seconds: 600)
        try manager.board(ticket: ticket)
        clock.advance(by: 30)
        try manager.pause()
        clock.advance(by: 50)
        try manager.arrive()

        let session = try #require(ticket.sessions.first)
        let pause = try #require(session.pauses.first)
        #expect(pause.endedAt == session.endedAt)
        #expect(pause.endedAt?.timeIntervalSince(pause.startedAt) == 50)
    }

    @Test func pause_alwaysAllowed_boardBlockedWhenTwoPaused() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let a = try SessionManagerFixtures.makeTicket(context, title: "A")
        let b = try SessionManagerFixtures.makeTicket(context, title: "B")
        let c = try SessionManagerFixtures.makeTicket(context, title: "C")

        try manager.board(ticket: a)
        try manager.pause()
        try manager.board(ticket: b)
        try manager.pause()
        #expect(manager.pausedTicketCount == 2)

        #expect(throws: SessionError.pauseLimitReached) {
            try manager.board(ticket: c)
        }
        try manager.board(ticket: a)
        #expect(manager.phase == .running)
        #expect(manager.activeSession?.ticket?.id == a.id)
        try manager.pause()
        #expect(manager.pausedTicketCount == 2)
        #expect(manager.phase == .paused)
    }

    @Test func board_allowed_whenLimitIsThree() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness(pauseLimit: 3)
        try manager.startService()
        let a = try SessionManagerFixtures.makeTicket(context, title: "A")
        let b = try SessionManagerFixtures.makeTicket(context, title: "B")
        let c = try SessionManagerFixtures.makeTicket(context, title: "C")
        let d = try SessionManagerFixtures.makeTicket(context, title: "D")

        try manager.board(ticket: a)
        try manager.pause()
        try manager.board(ticket: b)
        try manager.pause()
        try manager.board(ticket: c)
        try manager.pause()
        #expect(manager.pausedTicketCount == 3)

        #expect(throws: SessionError.pauseLimitReached) {
            try manager.board(ticket: d)
        }
    }

    @Test func switchBoard_pausesCurrent_andRunsNew_withoutPausedPhase() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let a = try SessionManagerFixtures.makeTicket(context, title: "A", seconds: 600)
        let b = try SessionManagerFixtures.makeTicket(context, title: "B", seconds: 300)

        try manager.board(ticket: a)
        clock.advance(by: 90)
        manager.reconcile()

        try manager.switchBoard(ticket: b)

        #expect(manager.phase == .running)
        #expect(manager.activeSession?.ticket?.id == b.id)
        #expect(manager.pausedTicketCount == 1)
        #expect(manager.pausedSessions.first?.ticket?.id == a.id)
        #expect(manager.pausedSessions.first?.elapsedSeconds(at: clock.now) == 90)

        clock.advance(by: 40)
        manager.reconcile()
        #expect(manager.elapsedSeconds == 40)
        #expect(manager.pausedSessions.first?.elapsedSeconds(at: clock.now) == 90)
    }

    @Test func switchBoard_blocked_whenPauseLimitReached_keepsCurrentRunning() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let a = try SessionManagerFixtures.makeTicket(context, title: "A")
        let b = try SessionManagerFixtures.makeTicket(context, title: "B")
        let c = try SessionManagerFixtures.makeTicket(context, title: "C")
        let d = try SessionManagerFixtures.makeTicket(context, title: "D")

        try manager.board(ticket: a)
        try manager.pause()
        try manager.board(ticket: b)
        try manager.switchBoard(ticket: c)
        #expect(manager.pausedTicketCount == 2)
        #expect(manager.activeSession?.ticket?.id == c.id)

        #expect(throws: SessionError.pauseLimitReached) {
            try manager.switchBoard(ticket: d)
        }
        #expect(manager.phase == .running)
        #expect(manager.activeSession?.ticket?.id == c.id)
        #expect(manager.pausedTicketCount == 2)
    }

    @Test func switchBoard_allowed_whenOneAlreadyPaused() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let a = try SessionManagerFixtures.makeTicket(context, title: "A")
        let b = try SessionManagerFixtures.makeTicket(context, title: "B")
        let c = try SessionManagerFixtures.makeTicket(context, title: "C")

        try manager.board(ticket: a)
        try manager.pause()
        try manager.board(ticket: b)
        try manager.switchBoard(ticket: c)

        #expect(manager.phase == .running)
        #expect(manager.activeSession?.ticket?.id == c.id)
        #expect(manager.pausedTicketCount == 2)
    }

    @Test func switchBoard_toPausedTicket_allowedAtLimit() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let a = try SessionManagerFixtures.makeTicket(context, title: "A")
        let b = try SessionManagerFixtures.makeTicket(context, title: "B")
        let c = try SessionManagerFixtures.makeTicket(context, title: "C")

        try manager.board(ticket: a)
        try manager.pause()
        try manager.board(ticket: b)
        try manager.switchBoard(ticket: c)
        #expect(manager.pausedTicketCount == 2)

        try manager.switchBoard(ticket: a)
        #expect(manager.phase == .running)
        #expect(manager.activeSession?.ticket?.id == a.id)
        #expect(manager.pausedTicketCount == 2)
        #expect(manager.pausedSessions.contains { $0.ticket?.id == c.id })
    }

    @Test func switchBoard_sameTicket_isNoOp() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let ticket = try SessionManagerFixtures.makeTicket(context)

        try manager.board(ticket: ticket)
        try manager.switchBoard(ticket: ticket)

        #expect(manager.phase == .running)
        #expect(manager.activeSession?.ticket?.id == ticket.id)
        #expect(manager.pausedTicketCount == 0)
        #expect(manager.reservedNextTicket() == nil)
    }

    @Test func arrive_closesSessionAndTicket() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let ticket = try SessionManagerFixtures.makeTicket(context)

        try manager.board(ticket: ticket)
        clock.advance(by: 10)
        try manager.arrive()

        #expect(manager.phase == .idle)
        #expect(manager.activeSession == nil)
        #expect(ticket.closedAt != nil)
        #expect(ticket.closureKind == .arrived)
        #expect(ticket.sessions.first?.outcome == .arrived)
        #expect(ticket.sessions.first?.endedAt != nil)
    }

    @Test func rideMutations_bumpCompanionSyncTick() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let ticket = try SessionManagerFixtures.makeTicket(context, seconds: 60)
        #expect(manager.companionSyncTick == 1)

        try manager.board(ticket: ticket)
        // Board, then the approach stage is already due on a one-minute ride.
        #expect(manager.companionSyncTick == 3)

        try manager.pause()
        #expect(manager.companionSyncTick == 4)

        try manager.resume()
        #expect(manager.companionSyncTick == 5)

        try manager.extend(by: 60)
        // The new estimate moves approach, so the snap bumps again.
        #expect(manager.companionSyncTick == 7)

        clock.advance(by: 121)
        manager.reconcile()
        #expect(manager.phase == .overtime)
        // Crossing the estimate records that stage and bumps once more.
        #expect(manager.companionSyncTick == 9)
        manager.reconcile()
        #expect(manager.companionSyncTick == 9)

        try manager.arrive()
        #expect(manager.companionSyncTick == 10)
        #expect(manager.phase == .idle)
    }

    @Test func issueAndBoard_usesOneClockForTicketCreatedAtAndRideStart() throws {
        let (manager, _, clock, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let at = clock.now
        try manager.issueAndBoard(title: "同期", estimatedSeconds: 600)
        let ticket = try #require(manager.activeSession?.ticket)
        #expect(ticket.createdAt == at)
        #expect(manager.activeSession?.startedAt == at)
        #expect((manager.activeSession?.startedAt ?? .distantPast) >= ticket.createdAt)
    }

    @Test func extend_coalescesDoubleTapWithinOneSecond() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let ticket = try SessionManagerFixtures.makeTicket(context, seconds: 600)
        try manager.board(ticket: ticket)
        try manager.extend(by: 300, reason: "作業増")
        clock.advance(by: 0.5)
        try manager.extend(by: 300, reason: "作業増")
        #expect(manager.activeSession?.extensions.count == 1)
        try manager.extend(by: 180)
        #expect(manager.activeSession?.extensions.count == 2)
    }

    @Test func issueAndBoard_startsANewRide() throws {
        let (manager, _, _, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()

        try manager.issueAndBoard(title: "  週次レビュー  ", estimatedSeconds: 1500)

        #expect(manager.phase == .running)
        #expect(manager.activeSession?.ticket?.title == "週次レビュー")
        #expect(manager.activeSession?.ticket?.estimatedSeconds == 1500)
    }

    @Test func issueAndBoard_interruptsTheOpenRide() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let current = try SessionManagerFixtures.makeTicket(context, title: "いま")
        try manager.board(ticket: current)
        let previous = manager.activeSession?.id

        try manager.issueAndBoard(title: "割り込み", estimatedSeconds: 600)

        #expect(manager.phase == .running)
        #expect(manager.activeSession?.id != previous)
        #expect(manager.activeSession?.ticket?.title == "割り込み")
        #expect(current.isOpen)
        let parked = try #require(manager.pausedSessions.first { $0.id == previous })
        #expect(parked.pauses.first?.heldBy == .rideSwitch)
        #expect(parked.pauses.first?.pausedOn == .iphone)
        #expect(parked.pauses.first?.heldByInferred == false)
    }

    @Test func issue_appendsAnOpenTicketAndLeavesTheRide() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness()
        let beforeService = try CompanionCommandApplying.apply(
            issueCommand(title: "運行前", seconds: 600),
            sessionManager: manager
        )
        #expect(beforeService.ok)
        #expect(manager.phase == .idle)
        #expect(manager.activeSession == nil)

        try manager.startService()
        let riding = try SessionManagerFixtures.makeTicket(context, title: "いま", seconds: 1500)
        let reserved = try SessionManagerFixtures.makeTicket(context, title: "予約", seconds: 900)
        try manager.board(ticket: riding)
        try manager.reserveNextRide(ticket: reserved, via: .arrivalScreen)
        let rideID = manager.activeSession?.id
        let reservedAt = reserved.reservedAt
        clock.advance(by: 30)

        let ack = try CompanionCommandApplying.apply(
            issueCommand(title: "  あとで  ", seconds: 1500),
            sessionManager: manager
        )
        #expect(ack.ok)
        #expect(ack.error == nil)
        #expect(manager.phase == .running)
        #expect(manager.activeSession?.id == rideID)
        #expect(manager.activeSession?.ticket?.id == riding.id)
        #expect(riding.reservedAt == nil)
        #expect(reserved.reservedAt == reservedAt)
        #expect(manager.reservedNextTicket()?.id == reserved.id)

        let open = try context.fetch(FetchDescriptor<Ticket>(sortBy: [SortDescriptor(\.sortOrder)]))
            .filter(\.isOpen)
        let saved = try #require(open.last)
        #expect(saved.title == "あとで")
        #expect(saved.estimatedSeconds == 1500)
        #expect(saved.id != riding.id)
        #expect(saved.sortOrder > riding.sortOrder)
        #expect(open.map(\.title).contains("運行前"))
    }

    @Test func issue_rejectsInvalidPayloadWithoutWriting() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let riding = try SessionManagerFixtures.makeTicket(context, title: "いま")
        try manager.board(ticket: riding)
        let before = try context.fetch(FetchDescriptor<Ticket>()).count

        let blank = try CompanionCommandApplying.apply(
            issueCommand(title: "   ", seconds: 600),
            sessionManager: manager
        )
        #expect(blank.ok == false)
        #expect(blank.error == .invalidPayload)

        let short = try CompanionCommandApplying.apply(
            issueCommand(title: "短い", seconds: 59),
            sessionManager: manager
        )
        #expect(short.error == .invalidPayload)

        let withSession = try CompanionCommandApplying.apply(
            issueCommand(title: "乗務", seconds: 600, sessionId: manager.activeSession?.id),
            sessionManager: manager
        )
        #expect(withSession.error == .invalidPayload)

        #expect(try context.fetch(FetchDescriptor<Ticket>()).count == before)
        #expect(manager.phase == .running)
        #expect(manager.activeSession?.ticket?.id == riding.id)
    }

    @Test func issueAndBoard_refusesWithoutService() throws {
        let (manager, _, _, _) = try SessionManagerFixtures.makeHarness()
        #expect(throws: SessionError.noActiveService) {
            try manager.issueAndBoard(title: "下書き", estimatedSeconds: 600)
        }
    }

    /// Focus の割り込みも `switchBoard` を通る。停車した切符が次の予約になる。
    @Test func switchBoard_reservesTheParkedTicketViaRiding() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let current = try SessionManagerFixtures.makeTicket(context, title: "いま", seconds: 1500)
        let next = try SessionManagerFixtures.makeTicket(context, title: "次", seconds: 600)
        try manager.board(ticket: current)
        clock.advance(by: 90)

        try manager.switchBoard(ticket: next)

        let rideID = try #require(manager.activeSession?.id)
        #expect(manager.phase == .running)
        #expect(manager.activeSession?.ticket?.id == next.id)
        #expect(current.reservedAt == clock.now)
        #expect(current.reservedFromRideId == rideID)
        #expect(current.reservedVia == .riding)
        #expect(manager.reservedNextTicket()?.id == current.id)
        #expect(next.reservedAt == nil)
        let snap = manager.nudgeSnapFields(now: clock.now)
        #expect(snap.reserved?.ticketId == current.id)
        #expect(snap.reserved?.title == "いま")
    }

    @Test func issueAndBoard_interruptReservesTheParkedTicketOnTheSnap() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let current = try SessionManagerFixtures.makeTicket(context, title: "いま", seconds: 1500)
        try manager.board(ticket: current)
        clock.advance(by: 90)

        try manager.issueAndBoard(title: "割り込み", estimatedSeconds: 600)

        let ride = try #require(manager.activeSession)
        #expect(ride.ticket?.title == "割り込み")
        #expect(manager.phase == .running)
        #expect(current.isOpen)
        #expect(current.reservedVia == .riding)
        #expect(current.reservedFromRideId == ride.id)
        #expect(manager.pausedSessions.contains { $0.ticket?.id == current.id })
        let snap = RideWireSnap.make(
            sessionManager: manager,
            settings: manager.settings,
            rev: 1,
            now: clock.now
        )
        #expect(snap.reserved?.ticketId == current.id)
        #expect(snap.reserved?.title == "いま")
        #expect(snap.reserved?.estimatedSeconds == 1500)
        #expect(snap.sessionId == ride.id)
    }

    @Test func switchBoard_insertsParkedTicketAtHeadWithoutDroppingEarlierReservation() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let riding = try SessionManagerFixtures.makeTicket(context, title: "いま")
        let earlier = try SessionManagerFixtures.makeTicket(context, title: "先の予約")
        let next = try SessionManagerFixtures.makeTicket(context, title: "割り込み")
        try manager.board(ticket: riding)
        try manager.reserveNextRide(ticket: earlier, via: .arrivalScreen)
        clock.advance(by: 45)

        try manager.switchBoard(ticket: next)

        #expect(earlier.reservedAt != nil)
        #expect(earlier.reservedVia == .arrivalScreen)
        #expect(riding.reservedVia == .riding)
        #expect(riding.reservedFromRideId == manager.activeSession?.id)
        #expect(manager.reservedNextTicket()?.id == riding.id)
        #expect(manager.activeNextRideReservations().map(\.id) == [riding.id, earlier.id])
        #expect(next.reservedAt == nil)
    }

    @Test func switchBoard_atQueueCapacity_insertsParkedTicketAsFourth() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let riding = try SessionManagerFixtures.makeTicket(context, title: "いま")
        let a = try SessionManagerFixtures.makeTicket(context, title: "A")
        let b = try SessionManagerFixtures.makeTicket(context, title: "B")
        let c = try SessionManagerFixtures.makeTicket(context, title: "C")
        let next = try SessionManagerFixtures.makeTicket(context, title: "割り込み")
        try manager.board(ticket: riding)
        try manager.reserveNextRide(ticket: a, via: .riding)
        clock.advance(by: 1)
        try manager.reserveNextRide(ticket: b, via: .riding)
        clock.advance(by: 1)
        try manager.reserveNextRide(ticket: c, via: .riding)
        clock.advance(by: 45)

        try manager.switchBoard(ticket: next)

        #expect(manager.activeNextRideReservations().count == 4)
        #expect(manager.reservedNextTicket()?.id == riding.id)
    }

    @Test func switchBoard_atPauseLimit_leavesTheReservation() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let a = try SessionManagerFixtures.makeTicket(context, title: "A")
        let b = try SessionManagerFixtures.makeTicket(context, title: "B")
        let c = try SessionManagerFixtures.makeTicket(context, title: "C")
        let reserved = try SessionManagerFixtures.makeTicket(context, title: "予約")
        let incoming = try SessionManagerFixtures.makeTicket(context, title: "D")
        try manager.board(ticket: a)
        try manager.pause()
        try manager.board(ticket: b)
        try manager.switchBoard(ticket: c)
        try manager.reserveNextRide(ticket: reserved, via: .arrivalScreen)
        let reservedAt = reserved.reservedAt

        #expect(throws: SessionError.pauseLimitReached) {
            try manager.switchBoard(ticket: incoming)
        }
        #expect(manager.phase == .running)
        #expect(manager.activeSession?.ticket?.id == c.id)
        #expect(manager.reservedNextTicket()?.id == reserved.id)
        #expect(reserved.reservedAt == reservedAt)
        #expect(reserved.reservedVia == .arrivalScreen)
        #expect(c.reservedAt == nil)
        #expect(incoming.reservedAt == nil)
    }

    @Test func board_doesNotReserve() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let ticket = try SessionManagerFixtures.makeTicket(context, title: "通常")
        let other = try SessionManagerFixtures.makeTicket(context, title: "在庫")
        try manager.board(ticket: ticket)
        #expect(manager.reservedNextTicket() == nil)
        #expect(ticket.reservedAt == nil)
        #expect(other.reservedAt == nil)
    }

    @Test func issueAndBoard_withoutARide_doesNotReserve() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let stock = try SessionManagerFixtures.makeTicket(context, title: "在庫")
        try manager.issueAndBoard(title: "新規", estimatedSeconds: 600)
        #expect(manager.phase == .running)
        #expect(manager.reservedNextTicket() == nil)
        #expect(stock.reservedAt == nil)
        #expect(manager.activeSession?.ticket?.reservedAt == nil)
    }

    @Test func issueAndBoard_whilePaused_reservesThePausedTicket() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let paused = try SessionManagerFixtures.makeTicket(context, title: "停車中", seconds: 1200)
        try manager.board(ticket: paused)
        try manager.pause()
        clock.advance(by: 20)

        try manager.issueAndBoard(title: "割り込み", estimatedSeconds: 600)

        #expect(manager.phase == .running)
        #expect(manager.activeSession?.ticket?.title == "割り込み")
        #expect(paused.reservedVia == .riding)
        #expect(paused.reservedFromRideId == manager.activeSession?.id)
        #expect(manager.reservedNextTicket()?.id == paused.id)
        #expect(manager.pausedSessions.contains { $0.ticket?.id == paused.id })
    }

    @Test func switchBoard_toPausedTicket_reservesTheTicketJustParked() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let paused = try SessionManagerFixtures.makeTicket(context, title: "停車")
        let riding = try SessionManagerFixtures.makeTicket(context, title: "走行")
        try manager.board(ticket: paused)
        try manager.pause()
        try manager.board(ticket: riding)
        clock.advance(by: 30)

        try manager.switchBoard(ticket: paused)

        #expect(manager.phase == .running)
        #expect(manager.activeSession?.ticket?.id == paused.id)
        #expect(riding.reservedVia == .riding)
        #expect(manager.reservedNextTicket()?.id == riding.id)
        #expect(paused.reservedAt == nil)
    }

    @Test func interruptThenArrive_exposesTheParkedTicketForBoardReserved() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness(now: start)
        try manager.startService()
        let first = try SessionManagerFixtures.makeTicket(context, title: "いま", seconds: 1500)
        try manager.board(ticket: first)
        clock.advance(by: 90)
        try manager.issueAndBoard(title: "割り込み", estimatedSeconds: 600)
        let interruptID = try #require(manager.activeSession?.id)

        try manager.arrive()
        clock.advance(by: 5)
        try manager.recordArrivalStamp(sessionID: interruptID, action: .nextRide)
        manager.iphoneHubVisible = true
        manager.macPipVisible = true
        manager.macAttending = true
        clock.advance(by: 3 * 60)
        manager.reconcile()

        #expect(manager.reservedNextTicket()?.id == first.id)
        #expect(manager.arrivalGapBanner?.prompt == CabinCopy.readyToBoard(title: "いま"))
        let snap = RideWireSnap.make(
            sessionManager: manager,
            settings: manager.settings,
            rev: 2,
            now: clock.now
        )
        #expect(snap.reserved?.ticketId == first.id)
        #expect(snap.reserved?.title == "いま")

        let ack = manager.applyNudgeCommand(
            CommandPlaintext(
                id: UUID(),
                op: .boardReserved,
                sessionId: nil,
                at: Int(clock.now.timeIntervalSince1970),
                ticketId: first.id
            )
        )
        #expect(ack.ok == true)
        #expect(manager.phase == .running)
        #expect(manager.activeSession?.ticket?.id == first.id)
    }

    private func issueCommand(title: String, seconds: Int, sessionId: UUID? = nil) -> CommandPlaintext {
        CommandPlaintext(
            id: UUID(),
            op: .issue,
            sessionId: sessionId,
            at: 1,
            title: title,
            estimatedSeconds: seconds
        )
    }
}
