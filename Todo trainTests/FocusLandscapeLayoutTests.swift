//
//  FocusLandscapeLayoutTests.swift
//  Todo trainTests
//

import CoreGraphics
import Foundation
import Testing
@testable import Todo_train

struct FocusLandscapeLayoutTests {
    @Test func controlColumnWidth_reestimateAndInsets() {
        #expect(FocusLandscapeLayout.controlColumnWidth(containerWidth: 832, trailingInset: 62, isReestimating: false) == 272)
        #expect(FocusLandscapeLayout.controlColumnWidth(containerWidth: 832, trailingInset: 0, isReestimating: false) == 210)
        #expect(FocusLandscapeLayout.controlColumnWidth(containerWidth: 832, trailingInset: -5, isReestimating: false) == 210)
        let reestimating = FocusLandscapeLayout.controlColumnWidth(containerWidth: 832, trailingInset: 62, isReestimating: true)
        #expect(abs(reestimating - 832 * 0.46) < 0.001)
    }

    @Test func timerFontSize_capsAndScales() {
        #expect(FocusLandscapeLayout.timerFontSize(in: CGSize(width: 540, height: 235)) == 211.5)
        #expect(FocusLandscapeLayout.timerFontSize(in: CGSize(width: 1000, height: 1000)) == 260)
        #expect(FocusLandscapeLayout.timerFontSize(in: CGSize(width: 400, height: 100)) == 90)
    }

    @Test func plannedEndX_matchesGaugeSpan() {
        #expect(FocusLandscapeLayout.plannedEndX(gaugeWidth: 600) == 480)
    }

    @Test func minutesPair_roundsDownAndOmitsEqual() {
        #expect(FocusLandscapeFooter.minutesPair(estimateSeconds: 1500, budgetSeconds: 1500) == nil)
        #expect(FocusLandscapeFooter.minutesPair(estimateSeconds: 1500, budgetSeconds: 1530) == nil)
        #expect(
            FocusLandscapeFooter.minutesPair(estimateSeconds: 1500, budgetSeconds: 1800)
                == FocusLandscapeFooter.Minutes(estimate: 25, reestimate: 30)
        )
        #expect(
            FocusLandscapeFooter.minutesPair(estimateSeconds: 1800, budgetSeconds: 1500)
                == FocusLandscapeFooter.Minutes(estimate: 30, reestimate: 25)
        )
    }

    @Test func arrivalTimeText_respectsTimeZone() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        var components = DateComponents()
        components.year = 2026
        components.month = 12
        components.day = 9
        components.hour = 21
        components.minute = 48
        let date = try #require(calendar.date(from: components))

        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        #expect(FocusLandscapeFooter.arrivalTimeText(deadline: date, timeZone: tokyo) == "21:48")

        let utc = try #require(TimeZone(identifier: "UTC"))
        #expect(FocusLandscapeFooter.arrivalTimeText(deadline: date, timeZone: utc) == "12:48")
    }
}