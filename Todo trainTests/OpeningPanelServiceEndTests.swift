//
//  OpeningPanelServiceEndTests.swift
//  Todo trainTests
//

import Foundation
import SwiftData
import Testing
@testable import Todo_train

@MainActor
struct OpeningPanelServiceEndTests {
    @Test func end_blocksWhileRunningAndKeepsTheService() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let ticket = try SessionManagerFixtures.makeTicket(context)
        try manager.board(ticket: ticket)

        let result = OpeningPanelServiceEnd.perform(sessionManager: manager)
        #expect(
            result == .blocked(
                message: SessionError.cannotEndServiceWhileRunning.localizedDescription
            )
        )
        #expect(manager.isInService)
        #expect(manager.activeServiceDay != nil)
        #expect(manager.phase == .running)
    }

    @Test func end_blocksWhileATicketIsPaused() throws {
        let (manager, context, _, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let ticket = try SessionManagerFixtures.makeTicket(context)
        try manager.board(ticket: ticket)
        try manager.pause()

        let result = OpeningPanelServiceEnd.perform(sessionManager: manager)
        #expect(
            result == .blocked(
                message: SessionError.unresolvedPausedTickets.localizedDescription
            )
        )
        #expect(manager.isInService)
        #expect(manager.pausedTicketCount == 1)
    }

    @Test func end_finishesWhenNothingIsRunning() throws {
        let (manager, _, _, _) = try SessionManagerFixtures.makeHarness()
        try manager.startService()
        let dayKey = try #require(manager.activeServiceDay?.calendarDayKey)
        let startedAt = try #require(manager.activeServiceDay?.startedAt)

        let result = OpeningPanelServiceEnd.perform(sessionManager: manager)
        #expect(result == .ended(dayKey: dayKey, startedAt: startedAt))
        #expect(!manager.isInService)
        #expect(manager.activeServiceDay == nil)
    }

    @Test func end_reportsNoServiceWhenNoneIsOpen() throws {
        let (manager, _, _, _) = try SessionManagerFixtures.makeHarness()
        let result = OpeningPanelServiceEnd.perform(sessionManager: manager)
        #expect(result == .noService)
        #expect(manager.activeServiceDay == nil)
    }

    @Test func end_closesYesterdaysOpenDayAndKeepsThatKey() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let day1 = Date(timeIntervalSince1970: 1_700_000_000)
        let day2 = calendar.date(byAdding: .day, value: 1, to: day1)!
        let container = try AppModelContainer.make(inMemory: true)
        let context = ModelContext(container)
        let clock = FixedSessionClock(day1)
        let manager = SessionManager(
            modelContext: context,
            clock: clock,
            calendar: calendar,
            settings: AppSettings.makeForTesting()
        )
        try manager.startService()
        let dayKey = try #require(manager.activeServiceDay?.calendarDayKey)
        let startedAt = try #require(manager.activeServiceDay?.startedAt)
        #expect(dayKey == ServiceDay.dayKey(for: day1, calendar: calendar))

        clock.advance(by: day2.timeIntervalSince(day1))
        manager.reconcile()
        #expect(manager.needsServiceDayEndPrompt)
        #expect(!manager.isInService)

        let result = OpeningPanelServiceEnd.perform(sessionManager: manager)
        #expect(result == .ended(dayKey: dayKey, startedAt: startedAt))
        #expect(!manager.isInService)
        #expect(manager.activeServiceDay == nil)
        #expect(!manager.needsServiceDayEndPrompt)
    }
}
