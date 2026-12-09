//
//  ReservationFlowLayoutTests.swift
//  Todo trainTests
//

import CoreGraphics
import Foundation
import Testing
@testable import Todo_train

struct ReservationFlowLayoutTests {
    // MARK: - Cover Flow Pose

    @Test func cardDimensionsAndVerticalPlacementMatchSpec() {
        #expect(ReservationFlowLayout.rotatedHeight == 236)
        #expect(abs(ReservationFlowLayout.rotatedWidth - (236 * 57.5 / 85)) < 0.001)
        #expect(abs(ReservationFlowLayout.rotatedWidth - 159.647) < 0.01)

        // 切符タブでの切符の幅が 361pt（393 - 32）のとき倍率 s = 236 / 361
        let scale = ReservationFlowLayout.baseScale(stackCardWidth: 361)
        #expect(abs(scale - (236.0 / 361.0)) < 0.0001)

        // 掲示板の上端 = バー下端 + 8pt、投入口の下端 = 掲示板の下端 + 46pt、中央 Y = 投入口下端 + 118 + 118
        let topBarTopY: CGFloat = 59
        let boardTop = ReservationFlowLayout.boardTargetTopY(topBarTopY: topBarTopY)
        #expect(boardTop == CGFloat(59 + 44 + 8))
        let boardBottom: CGFloat = boardTop + 176
        let slotBottom = ReservationFlowLayout.slotBottomY(boardBottomY: boardBottom)
        #expect(slotBottom == boardBottom + 46)
        #expect(ReservationFlowLayout.slitCenterY(boardBottomY: boardBottom) == boardBottom + 22)
        #expect(ReservationFlowLayout.flowCenterY(boardBottomY: boardBottom) == slotBottom + 118 + 118)
        #expect(ReservationFlowLayout.hintTopY(boardBottomY: boardBottom) == slotBottom + 236 + 118 + 22)
    }

    @Test func cardPose_centerFirstSecondAndSymmetricSides() {
        let center = ReservationFlowLayout.cardPose(distance: 0)
        #expect(center.offsetX == 0)
        #expect(center.scaleFactor == 1.0)
        #expect(center.yawDegrees == 0)

        let firstRight = ReservationFlowLayout.cardPose(distance: 1)
        #expect(abs(firstRight.offsetX - ReservationFlowLayout.rotatedWidth * 0.86) < 0.001)
        #expect(abs(firstRight.offsetX - 137.3) < 0.1)
        #expect(abs(firstRight.scaleFactor - 0.86) < 0.0001)
        #expect(abs(firstRight.yawDegrees - (-48)) < 0.0001)

        let secondRight = ReservationFlowLayout.cardPose(distance: 2)
        let outerDelta = secondRight.offsetX - firstRight.offsetX
        #expect(abs(outerDelta - ReservationFlowLayout.rotatedWidth * 0.34) < 0.001)
        #expect(abs(outerDelta - 54.28) < 0.1)
        #expect(abs(secondRight.scaleFactor - 0.86) < 0.0001)
        #expect(abs(secondRight.yawDegrees - (-48)) < 0.0001)

        let firstLeft = ReservationFlowLayout.cardPose(distance: -1)
        #expect(abs(firstLeft.offsetX + firstRight.offsetX) < 0.001)
        #expect(abs(firstLeft.scaleFactor - 0.86) < 0.0001)
        #expect(abs(firstLeft.yawDegrees - 48) < 0.0001)

        // 中央の切符が一番手前
        #expect(center.zIndex > firstRight.zIndex)
        #expect(firstRight.zIndex > secondRight.zIndex)
    }

    // MARK: - Direction Lock (8pt)

    @Test func directionLock_decidesAt8pt() {
        let centerRect = ReservationFlowLayout.centerCardRect(centerX: 200, centerY: 560)

        // 8pt 未満は未決定
        #expect(
            ReservationGestureRules.resolveDirection(
                startPoint: CGPoint(x: 200, y: 560),
                translation: CGSize(width: 0, height: -7.9),
                centerCardRect: centerRect
            ) == .undecided
        )

        // 上向きで中央の上 → 持ち上げ
        #expect(
            ReservationGestureRules.resolveDirection(
                startPoint: CGPoint(x: 200, y: 560),
                translation: CGSize(width: 2, height: -8),
                centerCardRect: centerRect
            ) == .lift
        )

        // 中央切符の外形 + 12pt の内側 → 持ち上げ
        #expect(
            ReservationGestureRules.resolveDirection(
                startPoint: CGPoint(x: centerRect.maxX + 11, y: centerRect.minY - 11),
                translation: CGSize(width: 0, height: -9),
                centerCardRect: centerRect
            ) == .lift
        )

        // 中央切符の外形 + 12pt の外側で上向き → 何もしない
        #expect(
            ReservationGestureRules.resolveDirection(
                startPoint: CGPoint(x: centerRect.maxX + 13, y: 560),
                translation: CGSize(width: 0, height: -10),
                centerCardRect: centerRect
            ) == .ignore
        )

        // 下向き → 何もしない
        #expect(
            ReservationGestureRules.resolveDirection(
                startPoint: CGPoint(x: 200, y: 560),
                translation: CGSize(width: 1, height: 9),
                centerCardRect: centerRect
            ) == .ignore
        )

        // 横が大きい → 横送り（中央の外でも横送り）
        #expect(
            ReservationGestureRules.resolveDirection(
                startPoint: CGPoint(x: 30, y: 560),
                translation: CGSize(width: -9, height: -2),
                centerCardRect: centerRect
            ) == .scroll
        )
    }

    // MARK: - Swallow Conditions

    @Test func swallowConditions_proximityAndVelocityThresholds() {
        let slitCenterY: CGFloat = 310

        // 上端がスリット中心 + 36 以内 → 吸い込み
        #expect(
            ReservationGestureRules.shouldSwallowWhileDragging(
                ticketTopY: slitCenterY + 36,
                slitCenterY: slitCenterY,
                upwardDistance: 10,
                upwardVelocity: 0
            )
        )
        #expect(
            !ReservationGestureRules.shouldSwallowWhileDragging(
                ticketTopY: slitCenterY + 37,
                slitCenterY: slitCenterY,
                upwardDistance: 10,
                upwardVelocity: 1200
            )
        )

        // 24pt 超かつ 900pt/s 超 → 吸い込み
        #expect(
            ReservationGestureRules.shouldSwallowWhileDragging(
                ticketTopY: slitCenterY + 120,
                slitCenterY: slitCenterY,
                upwardDistance: 25,
                upwardVelocity: 901
            )
        )
        // 速度ちょうど 900pt/s は超えていないので吸い込まない
        #expect(
            !ReservationGestureRules.shouldSwallowWhileDragging(
                ticketTopY: slitCenterY + 120,
                slitCenterY: slitCenterY,
                upwardDistance: 40,
                upwardVelocity: 900
            )
        )
        // 距離が 24pt 未満なら高速でもドラッグ中吸い込みは発火しない
        #expect(
            !ReservationGestureRules.shouldSwallowWhileDragging(
                ticketTopY: slitCenterY + 120,
                slitCenterY: slitCenterY,
                upwardDistance: 23.5,
                upwardVelocity: 1500
            )
        )

        // 指を離した瞬間に 900pt/s 超なら吸い込む
        #expect(
            ReservationGestureRules.shouldSwallowOnRelease(
                ticketTopY: slitCenterY + 120,
                slitCenterY: slitCenterY,
                upwardVelocity: 901
            )
        )
        #expect(
            !ReservationGestureRules.shouldSwallowOnRelease(
                ticketTopY: slitCenterY + 120,
                slitCenterY: slitCenterY,
                upwardVelocity: 899
            )
        )
    }

    // MARK: - Inertia Snap & Rubberband

    @Test func inertiaSnap_roundsProjectedIndexAndClampsEdges() {
        let step: CGFloat = 137

        // 速度 0 で四捨五入
        #expect(
            ReservationGestureRules.snapTargetIndex(
                position: 1.49,
                velocityX: 0,
                itemCount: 5,
                step: step
            ) == 1
        )
        #expect(
            ReservationGestureRules.snapTargetIndex(
                position: 1.51,
                velocityX: 0,
                itemCount: 5,
                step: step
            ) == 2
        )

        // 左への速い払い（vx = -685 → -(−5) × 0.22 = +1.1 → 1.0 + 1.1 = 2.1 → 2）
        #expect(
            ReservationGestureRules.snapTargetIndex(
                position: 1.0,
                velocityX: -685,
                itemCount: 5,
                step: step
            ) == 2
        )

        // 右端・左端で頭打ち
        #expect(
            ReservationGestureRules.snapTargetIndex(
                position: 0.0,
                velocityX: 2000,
                itemCount: 5,
                step: step
            ) == 0
        )
        #expect(
            ReservationGestureRules.snapTargetIndex(
                position: 4.0,
                velocityX: -2000,
                itemCount: 5,
                step: step
            ) == 4
        )
    }

    @Test func scrollPosition_tracks1To1AndResistsPastEdges() {
        let step = ReservationFlowLayout.firstStep
        let moved = ReservationGestureRules.scrollPosition(
            startPosition: 1,
            translationX: -step,
            itemCount: 4,
            step: step
        )
        #expect(abs(moved - 2) < 0.0001)

        let pastStart = ReservationGestureRules.scrollPosition(
            startPosition: 0,
            translationX: step,
            itemCount: 4,
            step: step
        )
        #expect(pastStart < 0)
        #expect(pastStart > -0.3)

        let pastEnd = ReservationGestureRules.scrollPosition(
            startPosition: 3,
            translationX: -step,
            itemCount: 4,
            step: step
        )
        #expect(pastEnd > 3)
        #expect(pastEnd < 3.3)
    }

    // MARK: - Full Queue Resistance

    @Test func fullResistance_matchesFormulaAndBoundsLift() {
        #expect(ReservationGestureRules.fullResistance(overshoot: 0) == 0)
        #expect(ReservationGestureRules.fullResistance(overshoot: -10) == 0)
        #expect(abs(ReservationGestureRules.fullResistance(overshoot: 50) - 4.5) < 0.0001)
        #expect(abs(ReservationGestureRules.fullResistance(overshoot: 100) - 6.0) < 0.0001)

        // スリット縁が -140pt のとき、-190pt（o = 50）まで引くと -144.5pt に抑えられる
        let offset = ReservationGestureRules.liftOffsetY(
            translationY: -190,
            slitStopOffsetY: -140,
            isFull: true
        )
        #expect(abs(offset - (-144.5)) < 0.0001)

        // 下向きドラッグは 0 で止まる
        #expect(
            ReservationGestureRules.liftOffsetY(
                translationY: 40,
                slitStopOffsetY: -140,
                isFull: false
            ) == 0
        )
    }

    // MARK: - Side Card Tap & 90ms Velocity Tracker

    @Test func tappedSideIndex_selectsNeighborCardsAndIgnoresCenter() {
        let centerX: CGFloat = 200
        let centerY: CGFloat = 560

        #expect(
            ReservationGestureRules.tappedSideIndex(
                at: CGPoint(x: centerX, y: centerY),
                currentPosition: 2,
                itemCount: 5,
                centerX: centerX,
                centerY: centerY
            ) == nil
        )

        let rightFirstX = centerX + ReservationFlowLayout.cardPose(distance: 1).offsetX
        #expect(
            ReservationGestureRules.tappedSideIndex(
                at: CGPoint(x: rightFirstX, y: centerY),
                currentPosition: 2,
                itemCount: 5,
                centerX: centerX,
                centerY: centerY
            ) == 3
        )

        let leftSecondX = centerX + ReservationFlowLayout.cardPose(distance: -2).offsetX - 25
        #expect(
            ReservationGestureRules.tappedSideIndex(
                at: CGPoint(x: leftSecondX, y: centerY),
                currentPosition: 2,
                itemCount: 5,
                centerX: centerX,
                centerY: centerY
            ) == 0
        )
    }

    @Test func velocityTracker_measuresRecent90msWindow() {
        var tracker = ReservationVelocityTracker()
        tracker.add(point: CGPoint(x: 0, y: 500), at: 1.000)
        tracker.add(point: CGPoint(x: 0, y: 495), at: 1.050)
        tracker.add(point: CGPoint(x: 0, y: 450), at: 1.150)
        tracker.add(point: CGPoint(x: 0, y: 400), at: 1.200)

        let velocity = tracker.velocity(at: 1.200)
        // 1.150 → 1.200 の 50ms で -50pt = -1000pt/s（1.000 / 1.050 は 90ms より古い）
        #expect(abs(velocity.dy - (-1000)) < 1)

        // 90ms 以上静止してから離すと速度 0
        let stale = tracker.velocity(at: 1.350)
        #expect(stale == .zero)
    }

    @Test func stackTickets_excludesReservedPausedAndRidingKeepingOrder() {
        let a = Ticket(title: "A", estimatedSeconds: 600, sortOrder: 0)
        let b = Ticket(title: "B", estimatedSeconds: 600, sortOrder: 1)
        let c = Ticket(title: "C", estimatedSeconds: 600, sortOrder: 2)
        let d = Ticket(title: "D", estimatedSeconds: 600, sortOrder: 3)
        let e = Ticket(title: "E", estimatedSeconds: 600, sortOrder: 4)

        let visible = ReservationFlowLayout.stackTickets(
            openTickets: [a, b, c, d, e],
            pausedTicketIDs: [b.id],
            reservedTicketIDs: [c.id],
            ridingTicketID: d.id
        )
        #expect(visible.map(\.id) == [a.id, e.id])
    }
}
