//
//  HubServicePillTests.swift
//  Todo trainTests
//

import Foundation
import Testing
@testable import Todo_train

struct HubServicePillTests {
    @Test func phaseBeforeService() {
        let phase = HubServicePillPhase.resolve(
            isInService: false,
            needsServiceDayEndPrompt: false,
            dayKey: nil
        )
        #expect(phase == .beforeService)
        #expect(phase.accessibilityValue == "運行前")
        #expect(!phase.showsGlow)
    }

    @Test func phaseInService() {
        let phase = HubServicePillPhase.resolve(
            isInService: true,
            needsServiceDayEndPrompt: false,
            dayKey: "2026-12-09"
        )
        #expect(phase == .inService)
        #expect(phase.accessibilityValue == "運行中")
        #expect(phase.showsGlow)
        #expect(phase.monthDay == nil)
    }

    @Test func phasePreviousDayOpenUsesTheOpenDay() {
        let phase = HubServicePillPhase.resolve(
            isInService: false,
            needsServiceDayEndPrompt: true,
            dayKey: "2026-12-08"
        )
        #expect(phase == .previousDayOpen(monthDay: "12/08"))
        #expect(phase.accessibilityValue == "昨日の運行が未終了 12/08")
        #expect(phase.monthDay == "12/08")
        #expect(phase.showsGlow)
    }

    @Test func previousDayPromptWinsWhenBothFlagsAreSet() {
        let phase = HubServicePillPhase.resolve(
            isInService: true,
            needsServiceDayEndPrompt: true,
            dayKey: "2026-12-08"
        )
        #expect(phase == .previousDayOpen(monthDay: "12/08"))
    }

    @Test func monthSlashDayPadsAndRejectsABrokenKey() {
        #expect(DayKeyFormatting.monthSlashDay(from: "2026-12-08") == "12/08")
        #expect(DayKeyFormatting.monthSlashDay(from: "2026-1-8") == "01/08")
        #expect(DayKeyFormatting.monthSlashDay(from: "12/08") == nil)
        #expect(DayKeyFormatting.monthSlashDay(from: "2026-13-01") == nil)
    }
}
