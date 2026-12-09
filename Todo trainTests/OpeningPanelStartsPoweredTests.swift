//
//  OpeningPanelStartsPoweredTests.swift
//  Todo trainTests
//

import Foundation
import Testing
@testable import Todo_train

@MainActor
struct OpeningPanelStartsPoweredTests {
    @Test func startsPoweredSettlesTheInstrumentsWithoutStartingService() {
        let scheduler = StartsPoweredScheduler()
        let feedback = StartsPoweredFeedback()
        var starts = 0
        let state = OpeningPanelState(
            scheduler: scheduler,
            feedback: feedback,
            ticketCount: 2,
            startsPowered: true,
            onStartService: { starts += 1 }
        )

        #expect(starts == 0)
        #expect(feedback.cues.isEmpty)
        #expect(state.isPowered)
        #expect(state.serviceStarted)
        #expect(state.lampCheck == .done)
        #expect(state.powerLEDCount == OpeningPanelTiming.ledCount)
        #expect(state.powerSettled)
        #expect(state.checkStep(for: .master) == 0)
        #expect(state.checkIsLit(.master))
        #expect(state.isLockLit(.master))
        #expect(state.clockStage == .live)
        #expect(state.timetableStage == .drawn)
        #expect(state.ticketsStage == .shown(2))
        #expect(state.ticketGrowthStep == OpeningPanelTiming.ticketGrowthSteps)
        #expect(state.confirmation(of: .clock) == .confirmed)
        #expect(state.confirmation(of: .timetable) == .confirmed)
        #expect(state.confirmation(of: .tickets) == .confirmed)
        #expect(state.checkStep(for: .clock) == OpeningPanelTiming.checkBlinkLast)
        #expect(state.checkStep(for: .timetable) == OpeningPanelTiming.checkBlinkLast)
        #expect(state.checkStep(for: .tickets) == OpeningPanelTiming.checkBlinkLast)
        #expect(state.isLockLit(.clock))
        #expect(state.isLockLit(.timetable))
        #expect(state.isLockLit(.tickets))
        #expect(state.isReady)
        #expect(!state.isSequencing)
        #expect(!state.sequenceLampLit)
        #expect(!state.hasDeparted)
        #expect(state.nextAutomaticModule == nil)

        scheduler.advance(by: 5)
        #expect(starts == 0)
        #expect(state.clockStage == .live)
        #expect(state.timetableStage == .drawn)
        #expect(state.ticketsStage == .shown(2))
        #expect(feedback.cues.isEmpty)
    }

    @Test func startsPoweredDepartShowsTheHubWithoutStartingService() {
        let scheduler = StartsPoweredScheduler()
        var starts = 0
        var hubs = 0
        let state = OpeningPanelState(
            scheduler: scheduler,
            feedback: OpeningPanelFeedbackSilent(),
            ticketCount: 1,
            serviceAlreadyRunning: true,
            startsPowered: true,
            onStartService: { starts += 1 },
            onShowHub: { hubs += 1 }
        )
        state.pressDepart()
        scheduler.advance(by: OpeningPanelTiming.hubSwitch + 0.05)
        #expect(hubs == 1)
        #expect(starts == 0)
        #expect(state.hasDeparted)
    }

    @Test func startsUnpoweredStaysDark() {
        let state = OpeningPanelState(
            scheduler: StartsPoweredScheduler(),
            feedback: OpeningPanelFeedbackSilent(),
            startsPowered: false
        )
        #expect(!state.isPowered)
        #expect(!state.serviceStarted)
        #expect(state.lampCheck == .off)
        #expect(state.powerLEDCount == 0)
        #expect(!state.powerSettled)
        #expect(state.clockStage == .dark)
        #expect(!state.isReady)
    }

    @Test func holdProgressClampsToTheSecond() {
        #expect(OpeningPanelMasterHold.progress(elapsed: 0, holdSeconds: 1) == 0)
        #expect(OpeningPanelMasterHold.progress(elapsed: 0.5, holdSeconds: 1) == 0.5)
        #expect(OpeningPanelMasterHold.progress(elapsed: 1, holdSeconds: 1) == 1)
        #expect(OpeningPanelMasterHold.progress(elapsed: 1.4, holdSeconds: 1) == 1)
        #expect(OpeningPanelMasterHold.progress(elapsed: -0.2, holdSeconds: 1) == 0)
    }

    @Test func holdRingAppearsOnlyWhenThePressStartsPowered() {
        let hold = OpeningPanelMasterHold()
        hold.beginPress(powered: true)
        #expect(hold.showsRing)
        #expect(hold.isPressing)
        #expect(hold.progress == 0)
        hold.progress = OpeningPanelMasterHold.progress(elapsed: 1, holdSeconds: 1)
        hold.endPress()
        #expect(!hold.showsRing)
        #expect(hold.progress == 0)

        hold.beginPress(powered: false)
        #expect(!hold.showsRing)
        #expect(!hold.isPressing)
        #expect(hold.progress == 0)
    }

    @Test func holdingMasterOffForASecondStillTurnsPowerOn() {
        let state = OpeningPanelState(
            scheduler: StartsPoweredScheduler(),
            feedback: OpeningPanelFeedbackSilent()
        )
        let hold = OpeningPanelMasterHold()
        hold.powered = state.isPowered
        hold.beginPress(powered: hold.powered)
        #expect(!state.isPowered)
        #expect(!hold.showsRing)
        #expect(OpeningPanelMasterHold.progress(elapsed: 1.2, holdSeconds: 1) == 1)

        let suppressRelease = OpeningPanelMasterHold.suppressesFollowingTap(powered: hold.powered)
        #expect(!suppressRelease)
        if !suppressRelease {
            state.pressMaster()
        }
        hold.endPress()
        #expect(state.isPowered)
        #expect(state.serviceStarted)
    }
}

@MainActor
private final class StartsPoweredScheduler: OpeningPanelScheduling {
    private struct Item {
        var id: Int
        var due: TimeInterval
        var action: () -> Void
    }

    private var now: TimeInterval = 0
    private var nextID = 0
    private var items: [Item] = []

    func schedule(after seconds: TimeInterval, execute: @escaping () -> Void) -> OpeningPanelTask {
        let id = nextID
        nextID += 1
        items.append(Item(id: id, due: now + seconds, action: execute))
        return OpeningPanelTask { [weak self] in
            self?.items.removeAll { $0.id == id }
        }
    }

    func advance(by seconds: TimeInterval) {
        let target = now + seconds
        while let index = items.indices.min(by: { items[$0].due < items[$1].due }),
              items[index].due <= target {
            let item = items.remove(at: index)
            now = item.due
            item.action()
        }
        now = target
    }
}

private final class StartsPoweredFeedback: OpeningPanelFeedback {
    var cues: [OpeningPanelCue] = []

    func play(_ cue: OpeningPanelCue) {
        cues.append(cue)
    }
}
