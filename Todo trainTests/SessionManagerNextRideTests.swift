//
//  SessionManagerNextRideTests.swift
//  Todo trainTests
//

import Foundation
import SwiftData
import Testing
import TodoTrainSync
@testable import Todo_train

@MainActor
struct SessionManagerNextRideTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func reserveNextRide_whileRiding_doesNotBoard() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness(now: start)
        try manager.startService()
        let riding = try SessionManagerFixtures.makeTicket(context, title: "今")
        let next = try SessionManagerFixtures.makeTicket(context, title: "次")
        try manager.board(ticket: riding)
        let rideID = try #require(manager.activeSession?.id)

        try manager.reserveNextRide(ticket: next, via: .riding)

        #expect(manager.phase == .running)
        #expect(manager.activeSession?.id == rideID)
        #expect(manager.activeSession?.ticket?.id == riding.id)
        #expect(next.reservedAt == start)
        #expect(next.reservedFromRideId == rideID)
        #expect(next.reservedVia == .riding)
        #expect(manager.reservedNextTicket()?.id == next.id)
        #expect(riding.reservedAt == nil)
    }

    @Test func reserveNextRide_appendsWithoutDroppingEarlierReservations() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness(now: start)
        try manager.startService()
        let riding = try SessionManagerFixtures.makeTicket(context, title: "今")
        let first = try SessionManagerFixtures.makeTicket(context, title: "先")
        let second = try SessionManagerFixtures.makeTicket(context, title: "後")
        try manager.board(ticket: riding)
        try manager.reserveNextRide(ticket: first, via: .riding)
        clock.advance(by: 30)

        try manager.reserveNextRide(ticket: second, via: .riding)

        #expect(first.reservedAt == start)
        #expect(second.reservedAt == start.addingTimeInterval(30))
        #expect(manager.reservedNextTicket()?.id == first.id)
        #expect(manager.activeNextRideReservations().map(\.id) == [first.id, second.id])
        #expect(manager.phase == .running)
    }

    @Test func reserveNextRide_refusesTheCurrentTicketAndAClosedTicket() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let riding = try SessionManagerFixtures.makeTicket(context, title: "今")
        let closed = try SessionManagerFixtures.makeTicket(context, title: "閉")
        closed.closedAt = .now
        try context.save()
        try manager.board(ticket: riding)

        #expect(throws: SessionError.cannotReserveCurrentRide) {
            try manager.reserveNextRide(ticket: riding, via: .riding)
        }
        #expect(throws: SessionError.ticketAlreadyClosed) {
            try manager.reserveNextRide(ticket: closed, via: .riding)
        }
        #expect(manager.reservedNextTicket() == nil)
    }

    @Test func reserveNextRide_allowsWithoutARide() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness(now: start)
        try manager.startService()
        let ticket = try SessionManagerFixtures.makeTicket(context)

        try manager.reserveNextRide(ticket: ticket, via: .hub)

        #expect(manager.phase == .idle)
        #expect(manager.activeSession == nil)
        #expect(ticket.reservedAt == start)
        #expect(ticket.reservedFromRideId == nil)
        #expect(ticket.reservedVia == .hub)
        #expect(manager.reservedNextTicket()?.id == ticket.id)
        #expect(throws: SessionError.noActiveSession) {
            try manager.clearNextRideReservation()
        }
    }

    @Test func reserveNextRide_allowsBeforeServiceStarts_andEnforcesCapacity() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness(now: start)
        #expect(!manager.isInService)
        let a = try SessionManagerFixtures.makeTicket(context, title: "A")
        let b = try SessionManagerFixtures.makeTicket(context, title: "B")
        let c = try SessionManagerFixtures.makeTicket(context, title: "C")
        let d = try SessionManagerFixtures.makeTicket(context, title: "D")
        let closed = try SessionManagerFixtures.makeTicket(context, title: "閉")
        closed.closedAt = start
        try context.save()

        try manager.reserveNextRide(ticket: a, via: .hub)
        clock.advance(by: 1)
        try manager.reserveNextRide(ticket: b, via: .hub)
        clock.advance(by: 1)
        try manager.reserveNextRide(ticket: c, via: .hub)

        #expect(a.reservedFromRideId == nil)
        #expect(a.reservedVia == .hub)
        #expect(manager.activeNextRideReservations().map(\.id) == [a.id, b.id, c.id])
        #expect(throws: SessionError.nextRideQueueFull) {
            try manager.reserveNextRide(ticket: d, via: .hub)
        }
        #expect(d.reservedAt == nil)
        #expect(throws: SessionError.ticketAlreadyClosed) {
            try manager.reserveNextRide(ticket: closed, via: .hub)
        }
    }

    @Test func clearNextRideReservation_clearsOnlyTheHead() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness(now: start)
        try manager.startService()
        let riding = try SessionManagerFixtures.makeTicket(context, title: "今")
        let first = try SessionManagerFixtures.makeTicket(context, title: "先")
        let second = try SessionManagerFixtures.makeTicket(context, title: "後")
        try manager.board(ticket: riding)
        try manager.reserveNextRide(ticket: first, via: .riding)
        clock.advance(by: 30)
        try manager.reserveNextRide(ticket: second, via: .riding)

        try manager.clearNextRideReservation()

        #expect(first.reservedAt == nil)
        #expect(second.reservedAt == start.addingTimeInterval(30))
        #expect(manager.reservedNextTicket()?.id == second.id)
        #expect(manager.phase == .running)
        #expect(manager.activeSession?.ticket?.id == riding.id)
    }

    @Test func boardingTheReservedTicket_clearsOnlyThatReservation() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let riding = try SessionManagerFixtures.makeTicket(context, title: "今")
        let reserved = try SessionManagerFixtures.makeTicket(context, title: "予約")
        let other = try SessionManagerFixtures.makeTicket(context, title: "別")
        try manager.board(ticket: riding)
        try manager.reserveNextRide(ticket: reserved, via: .riding)
        try manager.arrive()

        try manager.board(ticket: other)
        #expect(reserved.isReservedAsNextRide)
        #expect(manager.phase == .running)

        try manager.arrive()
        try manager.board(ticket: reserved)
        #expect(reserved.reservedAt != nil)
        #expect(reserved.reservedVia == .riding)
        #expect(manager.reservedNextTicket() == nil)
    }

    @Test func resumingTheReservedTicket_clearsTheReservation() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let later = try SessionManagerFixtures.makeTicket(context, title: "あと")
        let reserved = try SessionManagerFixtures.makeTicket(context, title: "停車")
        try manager.board(ticket: reserved)
        try manager.pause()
        try manager.board(ticket: later)
        try manager.reserveNextRide(ticket: reserved, via: .riding)
        try manager.arrive()

        try manager.board(ticket: reserved)

        #expect(manager.phase == .running)
        #expect(manager.activeSession?.ticket?.id == reserved.id)
        #expect(reserved.reservedAt != nil)
        #expect(manager.reservedNextTicket() == nil)
    }

    @Test func passengerAboard_allowsReserveAndClear() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness(now: start)
        try manager.startService()
        _ = insertBlock(context)
        let riding = try SessionManagerFixtures.makeTicket(context, title: "今")
        let next = try SessionManagerFixtures.makeTicket(context, title: "次")
        try manager.board(ticket: riding)
        manager.boardPassenger()

        try manager.reserveNextRide(ticket: next, via: .riding)
        #expect(manager.reservedNextTicket()?.id == next.id)

        try manager.clearNextRideReservation()
        #expect(next.reservedAt == nil)
        #expect(manager.reservedNextTicket() == nil)
    }

    @Test func reserveNextRide_refusesTheFourthReservation() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness(now: start)
        try manager.startService()
        let riding = try SessionManagerFixtures.makeTicket(context, title: "今")
        let a = try SessionManagerFixtures.makeTicket(context, title: "A")
        let b = try SessionManagerFixtures.makeTicket(context, title: "B")
        let c = try SessionManagerFixtures.makeTicket(context, title: "C")
        let d = try SessionManagerFixtures.makeTicket(context, title: "D")
        try manager.board(ticket: riding)
        try manager.reserveNextRide(ticket: a, via: .riding)
        clock.advance(by: 1)
        try manager.reserveNextRide(ticket: b, via: .riding)
        clock.advance(by: 1)
        try manager.reserveNextRide(ticket: c, via: .riding)

        #expect(throws: SessionError.nextRideQueueFull) {
            try manager.reserveNextRide(ticket: d, via: .riding)
        }
        #expect(manager.activeNextRideReservations().count == 3)
        #expect(d.reservedAt == nil)
    }

    @Test func boardingTheHeadRemovesOnlyTheHeadFromTheQueue() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness(now: start)
        try manager.startService()
        let riding = try SessionManagerFixtures.makeTicket(context, title: "今")
        let head = try SessionManagerFixtures.makeTicket(context, title: "先頭")
        let backup = try SessionManagerFixtures.makeTicket(context, title: "控え")
        try manager.board(ticket: riding)
        try manager.reserveNextRide(ticket: head, via: .riding)
        clock.advance(by: 1)
        try manager.reserveNextRide(ticket: backup, via: .riding)
        try manager.arrive()

        try manager.board(ticket: head)

        #expect(manager.reservedNextTicket()?.id == backup.id)
        #expect(head.isReservedAsNextRide)
    }

    @Test func boardingABackupRemovesOnlyThatTicket() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness(now: start)
        try manager.startService()
        let riding = try SessionManagerFixtures.makeTicket(context, title: "今")
        let head = try SessionManagerFixtures.makeTicket(context, title: "先頭")
        let backup = try SessionManagerFixtures.makeTicket(context, title: "控え")
        try manager.board(ticket: riding)
        try manager.reserveNextRide(ticket: head, via: .riding)
        clock.advance(by: 1)
        try manager.reserveNextRide(ticket: backup, via: .riding)
        try manager.arrive()

        try manager.board(ticket: backup)

        #expect(manager.reservedNextTicket()?.id == head.id)
        #expect(backup.isReservedAsNextRide)
    }

    @Test func boardingANonQueuedTicketLeavesTheQueue() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness(now: start)
        try manager.startService()
        let riding = try SessionManagerFixtures.makeTicket(context, title: "今")
        let head = try SessionManagerFixtures.makeTicket(context, title: "先頭")
        let other = try SessionManagerFixtures.makeTicket(context, title: "別")
        try manager.board(ticket: riding)
        try manager.reserveNextRide(ticket: head, via: .riding)
        clock.advance(by: 1)
        try manager.arrive()

        try manager.board(ticket: other)
        try manager.arrive()

        #expect(manager.reservedNextTicket()?.id == head.id)
    }

    @Test func reservedSnapUsesOnlyTheHead() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness(now: start)
        try manager.startService()
        let riding = try SessionManagerFixtures.makeTicket(context, title: "今", seconds: 1200)
        let head = try SessionManagerFixtures.makeTicket(context, title: "先頭", seconds: 900)
        let backup = try SessionManagerFixtures.makeTicket(context, title: "控え", seconds: 600)
        try manager.board(ticket: riding)
        try manager.reserveNextRide(ticket: head, via: .riding)
        clock.advance(by: 1)
        try manager.reserveNextRide(ticket: backup, via: .riding)

        let snap = RideWireSnap.make(
            sessionManager: manager,
            settings: manager.settings,
            rev: 1,
            now: clock.now
        )
        #expect(snap.reserved?.ticketId == head.id)
        #expect(snap.reserved?.title == "先頭")
    }

    @Test func clearNextRideReservationTicket_whileIdle_removesSecondAndPromotesThird() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness(now: start)
        try manager.startService()
        let riding = try SessionManagerFixtures.makeTicket(context, title: "今")
        let first = try SessionManagerFixtures.makeTicket(context, title: "先発")
        let second = try SessionManagerFixtures.makeTicket(context, title: "次発")
        let third = try SessionManagerFixtures.makeTicket(context, title: "次々発")
        let outside = try SessionManagerFixtures.makeTicket(context, title: "列外")
        try manager.board(ticket: riding)
        try manager.reserveNextRide(ticket: first, via: .riding)
        clock.advance(by: 1)
        try manager.reserveNextRide(ticket: second, via: .riding)
        clock.advance(by: 1)
        try manager.reserveNextRide(ticket: third, via: .riding)
        try manager.arrive()

        #expect(manager.activeSession == nil)
        #expect(manager.phase == .idle)

        let tickBeforeClear = manager.companionSyncTick
        try manager.clearNextRideReservation(ticket: second)

        #expect(second.reservedAt == nil)
        #expect(second.reservedFromRideId == nil)
        #expect(second.reservedVia == nil)
        #expect(manager.activeNextRideReservations().map(\.id) == [first.id, third.id])
        #expect(manager.reservedNextTicket()?.id == first.id)
        #expect(manager.companionSyncTick == tickBeforeClear + 1)

        let tickBeforeNoOp = manager.companionSyncTick
        try manager.clearNextRideReservation(ticket: outside)

        #expect(outside.reservedAt == nil)
        #expect(manager.activeNextRideReservations().map(\.id) == [first.id, third.id])
        #expect(manager.companionSyncTick == tickBeforeNoOp)
    }

    // MARK: - 入れる位置を選ぶ予約

    private func reservedTimesAscend(_ manager: SessionManager) -> Bool {
        let times = manager.activeNextRideReservations().compactMap(\.reservedAt)
        return zip(times, times.dropFirst()).allSatisfy { $0 < $1 }
            && times.count == manager.activeNextRideReservations().count
    }

    @Test func reserveAt_head_putsTheTicketFirstAndKeepsTheOthersInOrder() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness(now: start)
        try manager.startService()
        let a = try SessionManagerFixtures.makeTicket(context, title: "a")
        let b = try SessionManagerFixtures.makeTicket(context, title: "b")
        try manager.reserveNextRide(ticket: a, via: .hub)
        clock.advance(by: 5)
        try manager.reserveNextRide(ticket: b, via: .hub)
        clock.advance(by: 5)
        let x = try SessionManagerFixtures.makeTicket(context, title: "x")

        try manager.reserveNextRide(ticket: x, via: .hub, at: 0)

        #expect(manager.activeNextRideReservations().map(\.id) == [x.id, a.id, b.id])
        #expect(manager.reservedNextTicket()?.id == x.id)
        #expect(reservedTimesAscend(manager))
        #expect(x.reservedVia == .hub)
    }

    @Test func reserveAt_middle_leavesTheTicketsBeforeUntouched() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness(now: start)
        try manager.startService()
        let a = try SessionManagerFixtures.makeTicket(context, title: "a")
        let b = try SessionManagerFixtures.makeTicket(context, title: "b")
        try manager.reserveNextRide(ticket: a, via: .hub)
        clock.advance(by: 5)
        try manager.reserveNextRide(ticket: b, via: .hub)
        clock.advance(by: 5)
        let aBefore = try #require(a.reservedAt)
        let x = try SessionManagerFixtures.makeTicket(context, title: "x")

        try manager.reserveNextRide(ticket: x, via: .hub, at: 1)

        #expect(manager.activeNextRideReservations().map(\.id) == [a.id, x.id, b.id])
        #expect(a.reservedAt == aBefore)
        #expect(manager.reservedNextTicket()?.id == a.id)
        #expect(reservedTimesAscend(manager))
    }

    @Test func reserveAt_tail_andPastTheEnd_append() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness(now: start)
        try manager.startService()
        let a = try SessionManagerFixtures.makeTicket(context, title: "a")
        try manager.reserveNextRide(ticket: a, via: .hub)
        clock.advance(by: 5)
        let aBefore = try #require(a.reservedAt)
        let b = try SessionManagerFixtures.makeTicket(context, title: "b")
        let c = try SessionManagerFixtures.makeTicket(context, title: "c")

        try manager.reserveNextRide(ticket: b, via: .hub, at: 1)
        clock.advance(by: 5)
        try manager.reserveNextRide(ticket: c, via: .hub, at: 99)

        #expect(manager.activeNextRideReservations().map(\.id) == [a.id, b.id, c.id])
        #expect(a.reservedAt == aBefore)
        #expect(reservedTimesAscend(manager))
    }

    @Test func reserveAt_negativePosition_meansTheHead() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness(now: start)
        try manager.startService()
        let a = try SessionManagerFixtures.makeTicket(context, title: "a")
        try manager.reserveNextRide(ticket: a, via: .hub)
        clock.advance(by: 5)
        let x = try SessionManagerFixtures.makeTicket(context, title: "x")

        try manager.reserveNextRide(ticket: x, via: .hub, at: -3)

        #expect(manager.activeNextRideReservations().map(\.id) == [x.id, a.id])
    }

    @Test func reserveAt_whenFull_refusesAndChangesNothing() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness(now: start)
        try manager.startService()
        var queue: [Ticket] = []
        for title in ["a", "b", "c"] {
            queue.append(try SessionManagerFixtures.makeTicket(context, title: title))
            try manager.reserveNextRide(ticket: queue.last!, via: .hub)
            clock.advance(by: 2)
        }
        let before = queue.map { $0.reservedAt }
        let x = try SessionManagerFixtures.makeTicket(context, title: "x")

        for position in [0, 1, 3] {
            #expect(throws: SessionError.nextRideQueueFull) {
                try manager.reserveNextRide(ticket: x, via: .hub, at: position)
            }
        }

        #expect(x.reservedAt == nil)
        #expect(manager.activeNextRideReservations().map(\.id) == queue.map(\.id))
        #expect(queue.map { $0.reservedAt } == before)
    }

    @Test func reserveAt_insertsKeepOrderEvenWhenTheClockDoesNotMove() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness(now: start)
        try manager.startService()
        let a = try SessionManagerFixtures.makeTicket(context, title: "a")
        let x = try SessionManagerFixtures.makeTicket(context, title: "x")
        let y = try SessionManagerFixtures.makeTicket(context, title: "y")
        try manager.reserveNextRide(ticket: a, via: .hub, at: 0)

        try manager.reserveNextRide(ticket: x, via: .hub, at: 0)
        try manager.reserveNextRide(ticket: y, via: .hub, at: 1)

        #expect(manager.activeNextRideReservations().map(\.id) == [x.id, y.id, a.id])
        #expect(reservedTimesAscend(manager))
    }

    @Test func reserveAt_isNotMistakenForBoarded() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness(now: start)
        try manager.startService()
        let riding = try SessionManagerFixtures.makeTicket(context, title: "今")
        try manager.board(ticket: riding)
        clock.advance(by: 30)
        let a = try SessionManagerFixtures.makeTicket(context, title: "a")
        let b = try SessionManagerFixtures.makeTicket(context, title: "b")
        let x = try SessionManagerFixtures.makeTicket(context, title: "x")
        try manager.reserveNextRide(ticket: a, via: .hub, at: 0)
        try manager.reserveNextRide(ticket: b, via: .hub, at: 1)

        try manager.reserveNextRide(ticket: x, via: .hub, at: 0)

        #expect(manager.activeNextRideReservations().map(\.id) == [x.id, a.id, b.id])
    }

    @Test func reserveAt_bumpsCompanionSyncAndMovesTheWireHeadOnlyWhenTheHeadChanges() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness(now: start)
        try manager.startService()
        let a = try SessionManagerFixtures.makeTicket(context, title: "a")
        let b = try SessionManagerFixtures.makeTicket(context, title: "b")
        try manager.reserveNextRide(ticket: a, via: .hub)
        clock.advance(by: 3)
        try manager.reserveNextRide(ticket: b, via: .hub)
        clock.advance(by: 3)

        func wireHead(_ rev: Int) -> UUID? {
            RideWireSnap.make(sessionManager: manager, settings: manager.settings, rev: rev, now: clock.now)
                .reserved?.ticketId
        }
        #expect(wireHead(1) == a.id)

        // 真ん中: 先頭は変わらず、外へ見せる先頭も同じ。
        let tickBeforeMiddle = manager.companionSyncTick
        let mid = try SessionManagerFixtures.makeTicket(context, title: "mid")
        try manager.reserveNextRide(ticket: mid, via: .hub, at: 1)
        #expect(manager.companionSyncTick > tickBeforeMiddle)
        #expect(wireHead(2) == a.id)

        // 先頭: 外へ見せる先頭が入れた切符へ替わる（満杯のあとなので、先発が出て 1 つ空いた状態にする）。
        clock.advance(by: 3)
        try manager.clearNextRideReservation(ticket: b)
        let tickBeforeHead = manager.companionSyncTick
        let x = try SessionManagerFixtures.makeTicket(context, title: "x")
        try manager.reserveNextRide(ticket: x, via: .hub, at: 0)
        #expect(manager.companionSyncTick == tickBeforeHead + 1)
        #expect(wireHead(3) == x.id)
        #expect(manager.activeNextRideReservations().map(\.id) == [x.id, a.id, mid.id])
    }

    @Test func reserveAt_headChange_makesAStaleBoardReservedCommandBeRefused() throws {
        let (manager, context, clock, _) = try SessionManagerFixtures.makeHarness(now: start)
        try manager.startService()
        let a = try SessionManagerFixtures.makeTicket(context, title: "a")
        let x = try SessionManagerFixtures.makeTicket(context, title: "x")
        try manager.reserveNextRide(ticket: a, via: .hub)
        clock.advance(by: 3)
        try manager.reserveNextRide(ticket: x, via: .hub, at: 0)
        let at = Int(clock.now.timeIntervalSince1970)

        // Mac が古い先頭（a）で発車を送っても、入れ替わったあとの先頭が乗らないよう断る。
        let stale = manager.applyNudgeCommand(
            CommandPlaintext(id: UUID(), op: .boardReserved, sessionId: nil, at: at, ticketId: a.id)
        )
        #expect(stale.ok == false)
        #expect(manager.activeSession == nil)

        let fresh = manager.applyNudgeCommand(
            CommandPlaintext(id: UUID(), op: .boardReserved, sessionId: nil, at: at, ticketId: x.id)
        )
        #expect(fresh.ok == true)
        #expect(manager.activeSession?.ticket?.id == x.id)
    }

    @Test func departureBoardHelpers_formatMinutesReserveTitleAndAccessibilityLabel() {
        #expect(HubDepartureBoard.estimateMinutes(for: 0) == 1)
        #expect(HubDepartureBoard.estimateMinutes(for: 30) == 1)
        #expect(HubDepartureBoard.estimateMinutes(for: 89) == 1)
        #expect(HubDepartureBoard.estimateMinutes(for: 90) == 2)
        #expect(HubDepartureBoard.estimateMinutes(for: 900) == 15)

        #expect(HubDepartureBoard.reserveButtonTitle(count: 0) == "予約")
        #expect(HubDepartureBoard.reserveButtonTitle(count: 1) == "予約 1/3")
        #expect(HubDepartureBoard.reserveButtonTitle(count: 3) == "予約 3/3")
        #expect(HubDepartureBoard.reserveButtonTitle(count: 4) == "予約 3/3")

        #expect(
            HubDepartureBoard.rowAccessibilityLabel(role: "先発", title: "議事録", minutes: 15)
                == "先発 議事録 15分"
        )
    }

    private func insertBlock(_ context: ModelContext) -> TimetableBlock {
        let block = TimetableBlock(
            title: "週次",
            startsAt: start,
            endsAt: start.addingTimeInterval(3600),
            source: .manual
        )
        context.insert(block)
        try? context.save()
        return block
    }
}
