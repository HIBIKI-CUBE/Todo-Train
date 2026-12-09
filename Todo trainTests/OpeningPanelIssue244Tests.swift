//
//  OpeningPanelIssue244Tests.swift
//  Todo trainTests
//
//  予定表の AUTO/24H、LOAD の追従、ハブからの入口、盤の空枠。
//

import SwiftData
import SwiftUI
import UIKit
import Testing
@testable import Todo_train

extension OpeningPanelTimedSuites {
@MainActor
struct OpeningPanelIssue244Tests {
    @Test func timetableScaleStaysOnAutoWhenTheClockChanges() {
        let state = OpeningPanelState(
            scheduler: Issue244Scheduler(),
            feedback: OpeningPanelFeedbackSilent()
        )
        #expect(state.hourCycle == .twentyFour)
        #expect(!state.timetableTwentyFour)

        state.pressTimetableScale()
        #expect(!state.timetableTwentyFour)

        state.pressMaster()
        state.pressHourMode()
        #expect(state.hourCycle == .twelve)
        #expect(!state.timetableTwentyFour)

        state.pressTimetableScale()
        #expect(state.timetableTwentyFour)
        #expect(state.hourCycle == .twelve)

        state.pressHourMode()
        #expect(state.hourCycle == .twentyFour)
        #expect(state.timetableTwentyFour)

        let day = Date(timeIntervalSince1970: 1_699_920_000)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let auto = TimetableRangeLogic.compute(
            scheduledBlocks: [],
            referenceDay: day,
            isTwentyFourHour: false,
            calendar: calendar
        )
        let full = TimetableRangeLogic.compute(
            scheduledBlocks: [],
            referenceDay: day,
            isTwentyFourHour: true,
            calendar: calendar
        )
        #expect(auto.windowLabel != full.windowLabel)
        let shown = TimetableRangeLogic.compute(
            scheduledBlocks: [],
            referenceDay: day,
            isTwentyFourHour: state.timetableTwentyFour,
            calendar: calendar
        )
        #expect(shown == full)
    }

    @Test func loadTakesTheFirstTargetThenFollowsTheCutoffAndAdoption() {
        let scheduler = Issue244Scheduler()
        let player = OpeningPanelLoadPlayer(scheduler: scheduler)
        #expect(player.sample == .dark)

        let now = Issue244Day.at(hour: 13)
        let passing = Issue244Day.board(now: now, stops: false)
        let adopted = Issue244Day.board(now: now, stops: true)
        #expect(adopted.load.freeMinutes < passing.load.freeMinutes)

        let hidden = OpeningPanelLoadWire.target(
            lit: false,
            now: now,
            rangeEndsAt: passing.range.endsAt,
            freeMinutes: passing.load.freeMinutes,
            ticketMinutes: [20, 30, 40]
        )
        #expect(!hidden.lit)
        #expect(hidden.tickets.isEmpty)

        var pushes = 0
        player.onSample = { pushes += 1 }
        let first = OpeningPanelLoadWire.target(
            lit: true,
            now: now,
            rangeEndsAt: passing.range.endsAt,
            freeMinutes: passing.load.freeMinutes,
            ticketMinutes: [20, 30, 40]
        )
        player.set(first)
        #expect(pushes == 1)
        #expect(player.sample == first)
        #expect(OpeningPanelLoadLogic.drawing(player.sample).lit)
        #expect(OpeningPanelLoadLogic.drawing(player.sample).slabs.count == 3)

        let cut = OpeningPanelLoadWire.target(
            lit: true,
            now: now,
            rangeEndsAt: passing.range.endsAt,
            freeMinutes: passing.load.freeMinutes,
            ticketMinutes: [20]
        )
        player.set(cut)
        scheduler.advance(by: OpeningPanelTiming.loadStep * Double(OpeningPanelTiming.loadSteps))
        #expect(player.sample.tickets == [20])
        #expect(player.sample.freeMinutes == Double(passing.load.freeMinutes))

        let afterAdopt = OpeningPanelLoadWire.target(
            lit: true,
            now: now,
            rangeEndsAt: adopted.range.endsAt,
            freeMinutes: adopted.load.freeMinutes,
            ticketMinutes: [20]
        )
        player.set(afterAdopt)
        scheduler.advance(by: OpeningPanelTiming.loadStep * Double(OpeningPanelTiming.loadSteps))
        #expect(player.sample.tickets == [20])
        #expect(player.sample.freeMinutes == Double(adopted.load.freeMinutes))
    }

    @Test func panelEntryOpensDuringServiceWithoutRestartingIt() throws {
        #expect(
            OpeningPanelHubFlow.panelEntry(isInService: false)
                == OpeningPanelHubFlow.PanelEntry(serviceAlreadyRunning: false)
        )
        #expect(
            OpeningPanelHubFlow.panelEntry(isInService: true)
                == OpeningPanelHubFlow.PanelEntry(serviceAlreadyRunning: true)
        )

        let container = try AppModelContainer.make(inMemory: true)
        let context = ModelContext(container)
        let manager = SessionManager(
            modelContext: context,
            settings: AppSettings.makeForTesting(),
            calendarBoard: NoOpCalendarBoard()
        )
        try manager.startService()
        let startedAt = manager.activeServiceDay?.startedAt
        let scheduler = Issue244Scheduler()
        var starts = 0
        var hubs = 0
        let reviewing = OpeningPanelState(
            scheduler: scheduler,
            feedback: OpeningPanelFeedbackSilent(),
            serviceAlreadyRunning: OpeningPanelHubFlow.panelEntry(isInService: true).serviceAlreadyRunning,
            onStartService: {
                starts += 1
                _ = OpeningPanelServiceStart.begin(sessionManager: manager)
            },
            onShowHub: { hubs += 1 }
        )
        reviewing.pressMaster()
        #expect(starts == 0)
        #expect(reviewing.isPowered)
        reviewing.pressMaster()
        #expect(!reviewing.isPowered)
        reviewing.pressMaster()
        #expect(starts == 0)
        reviewing.pressDepart()
        scheduler.advance(by: OpeningPanelTiming.hubSwitch + 0.05)
        #expect(hubs == 1)
        #expect(reviewing.hasDeparted)
        #expect(manager.isInService)
        #expect(manager.activeServiceDay?.startedAt == startedAt)
        #expect(manager.activeServiceDay?.endedAt == nil)

        var freshStarts = 0
        let fresh = OpeningPanelState(
            scheduler: Issue244Scheduler(),
            feedback: OpeningPanelFeedbackSilent(),
            serviceAlreadyRunning: OpeningPanelHubFlow.panelEntry(isInService: false).serviceAlreadyRunning,
            onStartService: { freshStarts += 1 }
        )
        fresh.pressMaster()
        #expect(freshStarts == 1)
        #expect(fresh.isPowered)
    }

    @Test func hubOffersThePanelBeforeAndDuringService() async throws {
        let container = try AppModelContainer.make(inMemory: true)
        let context = ModelContext(container)
        let manager = SessionManager(
            modelContext: context,
            settings: AppSettings.makeForTesting(),
            calendarBoard: NoOpCalendarBoard()
        )
        let host = Issue244Host()
        host.install()
        defer { host.release() }

        host.show(panelBar(manager: manager))
        try await Task.sleep(for: .milliseconds(300))
        var labels = host.labels()
        #expect(labels.contains("運行管理"), Comment(rawValue: labels.joined(separator: " | ")))
        #expect(labels.contains("運行前"), Comment(rawValue: labels.joined(separator: " | ")))

        try manager.startService()
        host.show(panelBar(manager: manager))
        try await Task.sleep(for: .milliseconds(300))
        labels = host.labels()
        #expect(labels.contains("運行管理"), Comment(rawValue: labels.joined(separator: " | ")))
        #expect(labels.contains("運行中"), Comment(rawValue: labels.joined(separator: " | ")))

        let yesterday = try yesterdayManager()
        host.show(panelBar(manager: yesterday.manager))
        try await Task.sleep(for: .milliseconds(300))
        labels = host.labels()
        #expect(labels.contains("運行管理"), Comment(rawValue: labels.joined(separator: " | ")))
        #expect(
            labels.contains("昨日の運行が未終了 \(yesterday.monthDay)"),
            Comment(rawValue: labels.joined(separator: " | "))
        )
    }

    @Test func coverPassesEverySlotAndKeepsTheTimetableOnAuto() async throws {
        let container = try AppModelContainer.make(inMemory: true)
        let context = ModelContext(container)
        let manager = SessionManager(
            modelContext: context,
            settings: AppSettings.makeForTesting(),
            calendarBoard: NoOpCalendarBoard()
        )
        let settings = AppSettings.makeForTesting()
        OpeningPanelSlotProbe.reset()
        OpeningPanelSlotProbe.enabled = true
        let host = Issue244Host()
        host.install()
        defer {
            OpeningPanelSlotProbe.enabled = false
            OpeningPanelSlotProbe.reset()
            host.release()
        }

        host.show(
            OpeningPanelCover(onServiceDayNeedsEnd: {})
                .environment(manager)
                .environment(settings)
                .environment(CompanionSyncRuntime())
                .modelContainer(container)
        )

        let deadline = Date().addingTimeInterval(3)
        var slots: Set<String> = []
        var labels: [String] = []
        while Date() < deadline {
            slots = OpeningPanelSlotProbe.snapshot()
            labels = host.labels()
            if slots == Set(OpeningPanelSlotProbe.names), labels.contains("自動") {
                break
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(slots == Set(OpeningPanelSlotProbe.names))
        #expect(labels.contains("自動"), Comment(rawValue: labels.joined(separator: " | ")))
        #expect(!labels.contains("24時間"), Comment(rawValue: labels.joined(separator: " | ")))
    }

    private func panelBar(manager: SessionManager) -> some View {
        HubServicePill()
            .environment(manager)
            .frame(width: 390)
    }

    private func yesterdayManager() throws -> (manager: SessionManager, monthDay: String) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let day = calendar.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 15))!
        let next = calendar.date(byAdding: .day, value: 1, to: day)!
        let container = try AppModelContainer.make(inMemory: true)
        let context = ModelContext(container)
        let clock = FixedSessionClock(day)
        let manager = SessionManager(
            modelContext: context,
            clock: clock,
            calendar: calendar,
            settings: AppSettings.makeForTesting(),
            calendarBoard: NoOpCalendarBoard()
        )
        try manager.startService()
        clock.advance(by: next.timeIntervalSince(day))
        manager.reconcile()
        let key = try #require(manager.activeServiceDay?.calendarDayKey)
        return (manager, try #require(DayKeyFormatting.monthSlashDay(from: key)))
    }
}
}

private enum Issue244Day {
    static let start = Date(timeIntervalSince1970: 1_699_920_000)
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    static func at(hour: Int, minute: Int = 0) -> Date {
        calendar.date(byAdding: .minute, value: hour * 60 + minute, to: start)!
    }

    static func board(now: Date, stops: Bool) -> OpeningTimetableBoard {
        let id = UUID()
        let entry = OpeningTimetableEntry(
            kind: stops ? .stop(blockID: id) : .passManual(blockID: id),
            title: "歯医者",
            startsAt: at(hour: 16, minute: 30),
            endsAt: at(hour: 18, minute: 30)
        )
        return OpeningTimetableBoard.make(
            entries: [entry],
            now: now,
            isTwentyFourHour: false,
            referenceDay: start,
            ticketsAboveCutoff: [],
            calendar: calendar
        )
    }
}

@MainActor
private final class Issue244Scheduler: OpeningPanelScheduling {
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

@MainActor
private final class Issue244Host {
    private var window: UIWindow?

    func install() {
        Self.enableAccessibilityAutomation()
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        window.rootViewController = UIHostingController(rootView: Color.black)
        window.makeKeyAndVisible()
        self.window = window
    }

    func show<V: View>(_ view: V) {
        window?.rootViewController = UIHostingController(rootView: view)
        window?.makeKeyAndVisible()
        window?.layoutIfNeeded()
    }

    func release() {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    func labels() -> [String] {
        guard let root = window?.rootViewController?.view else { return [] }
        root.layoutIfNeeded()
        var found: [String] = []
        var seen = Set<ObjectIdentifier>()
        func walk(_ object: NSObject) {
            let identity = ObjectIdentifier(object)
            guard seen.insert(identity).inserted else { return }
            if let label = object.accessibilityLabel, !label.isEmpty {
                found.append(label)
                if label == "運行管理",
                   let value = object.accessibilityValue, !value.isEmpty {
                    found.append(value)
                }
            }
            if let view = object as? UIView {
                for child in view.subviews {
                    walk(child)
                }
            }
            if let elements = object.accessibilityElements as? [NSObject] {
                for child in elements {
                    walk(child)
                }
            }
            let selector = NSSelectorFromString("_accessibilityUserTestingChildren")
            if object.responds(to: selector),
               let result = object.perform(selector)?.takeUnretainedValue() as? [NSObject] {
                for child in result {
                    walk(child)
                }
            }
        }
        walk(root)
        return found
    }

    /// iOS 27 の SwiftUI は、自動化が有効なときだけアクセシビリティの要素を返す。
    private static func enableAccessibilityAutomation() {
        typealias SetFlag = @convention(c) (Bool) -> Void
        let names = [
            "_AXSSetAutomationEnabled",
            "_AXSApplicationAccessibilitySetEnabled",
            "_AXSSetAccessibilityEnabled",
        ]
        guard let handle = dlopen(nil, RTLD_NOW) else { return }
        for name in names {
            guard let symbol = dlsym(handle, name) else { continue }
            unsafeBitCast(symbol, to: SetFlag.self)(true)
        }
    }
}
