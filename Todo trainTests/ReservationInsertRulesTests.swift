//
//  ReservationInsertRulesTests.swift
//  Todo trainTests
//

import CoreGraphics
import Testing
@testable import Todo_train

struct ReservationInsertRulesTests {
    // MARK: - 印を出すか

    @Test func marker_showsOnlyWithTicketsToInsertAndRoomInTheQueue() {
        #expect(ReservationInsertRules.showsMarker(reservationCount: 0, hasTicketsToInsert: true))
        #expect(ReservationInsertRules.showsMarker(reservationCount: 2, hasTicketsToInsert: true))
        #expect(!ReservationInsertRules.showsMarker(reservationCount: 3, hasTicketsToInsert: true))
        #expect(!ReservationInsertRules.showsMarker(reservationCount: 1, hasTicketsToInsert: false))
    }

    // MARK: - 位置

    @Test func effectiveIndex_defaultsToTheTailAndClampsToTheQueue() {
        #expect(ReservationInsertRules.effectiveIndex(requested: nil, reservationCount: 0) == 0)
        #expect(ReservationInsertRules.effectiveIndex(requested: nil, reservationCount: 2) == 2)
        #expect(ReservationInsertRules.effectiveIndex(requested: 0, reservationCount: 2) == 0)
        #expect(ReservationInsertRules.effectiveIndex(requested: 1, reservationCount: 2) == 1)
        // 予約が減ったあとに古い番号が残っていても、列の中に収める。
        #expect(ReservationInsertRules.effectiveIndex(requested: 2, reservationCount: 1) == 1)
        #expect(ReservationInsertRules.effectiveIndex(requested: -4, reservationCount: 2) == 0)
    }

    @Test func requested_storesTheTailAsNilSoItFollowsTheQueue() {
        #expect(ReservationInsertRules.requested(forSeam: 2, reservationCount: 2) == nil)
        #expect(ReservationInsertRules.requested(forSeam: 9, reservationCount: 2) == nil)
        #expect(ReservationInsertRules.requested(forSeam: 0, reservationCount: 2) == 0)
        #expect(ReservationInsertRules.requested(forSeam: 1, reservationCount: 2) == 1)
        #expect(ReservationInsertRules.requested(forSeam: 0, reservationCount: 0) == nil)
    }

    // MARK: - 引いたときの吸い付き

    @Test func nearestSeam_snapsToTheClosestSeam() {
        let seams: [CGFloat] = [10, 48, 86, 124]
        #expect(ReservationInsertRules.nearestSeam(y: -50, seamYs: seams) == 0)
        #expect(ReservationInsertRules.nearestSeam(y: 10, seamYs: seams) == 0)
        #expect(ReservationInsertRules.nearestSeam(y: 28, seamYs: seams) == 0)
        #expect(ReservationInsertRules.nearestSeam(y: 30, seamYs: seams) == 1)
        #expect(ReservationInsertRules.nearestSeam(y: 66, seamYs: seams) == 1)
        #expect(ReservationInsertRules.nearestSeam(y: 68, seamYs: seams) == 2)
        #expect(ReservationInsertRules.nearestSeam(y: 104, seamYs: seams) == 2)
        #expect(ReservationInsertRules.nearestSeam(y: 106, seamYs: seams) == 3)
        #expect(ReservationInsertRules.nearestSeam(y: 900, seamYs: seams) == 3)
    }

    @Test func nearestSeam_withFewerRowsOnlyOffersTheExistingSeams() {
        // 予約 1 本なら、あいだは先頭と末尾の 2 つ。
        let seams: [CGFloat] = [10, 48]
        #expect(ReservationInsertRules.nearestSeam(y: 20, seamYs: seams) == 0)
        #expect(ReservationInsertRules.nearestSeam(y: 200, seamYs: seams) == 1)
        #expect(ReservationInsertRules.nearestSeam(y: 5, seamYs: []) == 0)
    }

    @Test func nearestSeam_dragAcrossTheWindowVisitsEverySeamInOrder() {
        let seams: [CGFloat] = [10, 48, 86, 124]
        var visited: [Int] = []
        var y: CGFloat = 0
        while y <= 140 {
            let seam = ReservationInsertRules.nearestSeam(y: y, seamYs: seams)
            if visited.last != seam { visited.append(seam) }
            y += 1
        }
        #expect(visited == [0, 1, 2, 3])
        while y >= 0 {
            let seam = ReservationInsertRules.nearestSeam(y: y, seamYs: seams)
            if visited.last != seam { visited.append(seam) }
            y -= 1
        }
        #expect(visited == [0, 1, 2, 3, 2, 1, 0])
    }

    // MARK: - 当たり

    @Test func seamBand_staysInsideTheWindow() {
        let middle = ReservationInsertRules.seamBand(centerY: 60, windowHeight: 136)
        #expect(middle.top == 60 - ReservationInsertRules.seamBandHeight / 2)
        #expect(middle.height == ReservationInsertRules.seamBandHeight)

        let top = ReservationInsertRules.seamBand(centerY: 4, windowHeight: 136)
        #expect(top.top == 0)
        #expect(top.height == 4 + ReservationInsertRules.seamBandHeight / 2)

        let bottom = ReservationInsertRules.seamBand(centerY: 134, windowHeight: 136)
        #expect(bottom.top + bottom.height == 136)
    }

    // MARK: - 言い方

    @Test func label_describesThePositionWithoutNamingTickets() {
        #expect(ReservationInsertRules.label(index: 0, reservationCount: 0) == "列の先頭")
        #expect(ReservationInsertRules.label(index: 0, reservationCount: 2) == "列の先頭")
        #expect(ReservationInsertRules.label(index: 2, reservationCount: 2) == "列の末尾")
        #expect(ReservationInsertRules.label(index: 1, reservationCount: 2) == "先発と次発のあいだ")
        #expect(ReservationInsertRules.label(index: 2, reservationCount: 3) == "次発と次々発のあいだ")
    }
}
