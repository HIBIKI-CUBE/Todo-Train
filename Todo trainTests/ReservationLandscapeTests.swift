//
//  ReservationLandscapeTests.swift
//  Todo trainTests
//

import CoreGraphics
import Foundation
import Testing
@testable import Todo_train

struct ReservationLandscapeTests {
    private let tolerance: CGFloat = 0.01

    // MARK: - Placement

    @Test func slotAndFlowPlacementMatchSpec() {
        let layout = ReservationFlowLayout.Landscape.self
        #expect(layout.slotPlateWidth == 46)
        #expect(layout.slitLeadingOffset == 19)

        let boardTrailingX: CGFloat = 386
        #expect(layout.slitCenterX(boardTrailingX: boardTrailingX) == 408)
        #expect(layout.slitTrailingX(boardTrailingX: boardTrailingX) == 411)
        #expect(layout.slotTrailingX(boardTrailingX: boardTrailingX) == 432)

        #expect(layout.flowCenterX(columnsLeft: 430, columnsRight: 402) == 631)
        #expect(layout.flowCenterX(columnsLeft: 348, columnsRight: 402) == 549)
        #expect(layout.hintTopY(boardBottomY: 230) == 238)
        #expect(abs(layout.slitTop(plateHeight: 230) - 30.18) < tolerance)
    }

    @Test func centeredBoardTop_verticallyCentersReserveBoard() {
        let layout = ReservationFlowLayout.Landscape.self
        let overlayHeight: CGFloat = 430
        let boardHeight: CGFloat = 230
        let boardTopY = layout.centeredBoardTop(
            overlayHeight: overlayHeight,
            boardHeight: boardHeight
        )
        #expect(boardTopY == 100)
        #expect(boardTopY + boardHeight / 2 == 215)
    }

    // MARK: - Tilt

    @Test func tiltDegrees_followsSignedDistanceAndClamps() {
        #expect(ReservationFlowLayout.Landscape.tiltDegrees(distance: 0) == 0)
        #expect(ReservationFlowLayout.Landscape.tiltDegrees(distance: 1) == 48)
        #expect(ReservationFlowLayout.Landscape.tiltDegrees(distance: -1) == -48)
        #expect(ReservationFlowLayout.Landscape.tiltDegrees(distance: 0.5) == 24)
        #expect(ReservationFlowLayout.Landscape.tiltDegrees(distance: -0.25) == -12)
        #expect(ReservationFlowLayout.Landscape.tiltDegrees(distance: 2) == 48)
        #expect(ReservationFlowLayout.Landscape.tiltDegrees(distance: -3) == -48)
    }

    // MARK: - Card Pose

    @Test func cardPose_matchesPortraitOffsetOnTheVerticalAxis() {
        let distances: [CGFloat] = [0, 1, 2, -1, 0.5, -2.5, 1.5, -0.25, 3]
        for distance in distances {
            let landscape = ReservationFlowLayout.Landscape.cardPose(distance: distance)
            let portrait = ReservationFlowLayout.cardPose(distance: distance)
            #expect(landscape.offsetY == portrait.offsetX)
            #expect(landscape.scaleFactor == portrait.scaleFactor)
            #expect(landscape.zIndex == portrait.zIndex)
        }

        let center = ReservationFlowLayout.Landscape.cardPose(distance: 0)
        #expect(center.offsetY == 0)
        #expect(center.scaleFactor == 1)
        #expect(center.tiltDegrees == 0)

        let first = ReservationFlowLayout.Landscape.cardPose(distance: 1)
        #expect(abs(first.offsetY - 137.296) < tolerance)
        #expect(abs(first.scaleFactor - 0.86) < tolerance)
        #expect(first.tiltDegrees == 48)

        let second = ReservationFlowLayout.Landscape.cardPose(distance: 2)
        #expect(abs(second.offsetY - 191.576) < tolerance)
        #expect(abs(second.scaleFactor - 0.86) < tolerance)
        #expect(second.tiltDegrees == 48)

        let above = ReservationFlowLayout.Landscape.cardPose(distance: -1)
        #expect(abs(above.offsetY - (-137.296)) < tolerance)
        #expect(abs(above.scaleFactor - 0.86) < tolerance)
        #expect(above.tiltDegrees == -48)

        let half = ReservationFlowLayout.Landscape.cardPose(distance: 0.5)
        #expect(abs(half.offsetY - 68.648) < tolerance)
        #expect(abs(half.scaleFactor - 0.93) < tolerance)
        #expect(half.tiltDegrees == 24)

        let farAbove = ReservationFlowLayout.Landscape.cardPose(distance: -2.5)
        #expect(abs(farAbove.offsetY - (-218.716)) < tolerance)
        #expect(abs(farAbove.scaleFactor - 0.86) < tolerance)
        #expect(farAbove.tiltDegrees == -48)

        let centerZ = ReservationFlowLayout.Landscape.cardPose(distance: 0).zIndex
        let firstZ = ReservationFlowLayout.Landscape.cardPose(distance: 1).zIndex
        let secondZ = ReservationFlowLayout.Landscape.cardPose(distance: 2).zIndex
        #expect(centerZ > firstZ)
        #expect(firstZ > secondZ)
    }

    // MARK: - Rects And Canonical Swap

    @Test func cardRectsAndCanonicalSwapMatchPortrait() {
        let center = ReservationFlowLayout.Landscape.centerCardRect(centerX: 631, centerY: 115)
        #expect(abs(center.minX - 513) < tolerance)
        #expect(abs(center.minY - 35.176) < tolerance)
        #expect(abs(center.width - 236) < tolerance)
        #expect(abs(center.height - 159.647) < tolerance)

        let projected = ReservationFlowLayout.Landscape.projectedCardRect(
            distance: 1,
            centerX: 631,
            centerY: 115
        )
        #expect(abs(projected.minX - 529.52) < tolerance)
        #expect(abs(projected.minY - 206.36) < tolerance)
        #expect(abs(projected.width - 202.96) < tolerance)
        #expect(abs(projected.height - 91.87) < tolerance)

        let swapped = ReservationFlowLayout.Landscape.canonical(center)
        let portrait = ReservationFlowLayout.centerCardRect(centerX: 115, centerY: 631)
        #expect(swapped == portrait)
    }

    @Test func canonicalSwapsAxes() {
        #expect(
            ReservationFlowLayout.Landscape.canonical(CGPoint(x: 10, y: 20))
                == CGPoint(x: 20, y: 10)
        )
        #expect(
            ReservationFlowLayout.Landscape.canonical(CGSize(width: 3, height: 4))
                == CGSize(width: 4, height: 3)
        )
        #expect(
            ReservationFlowLayout.Landscape.canonical(CGRect(x: 1, y: 2, width: 3, height: 4))
                == CGRect(x: 2, y: 1, width: 4, height: 3)
        )
    }

    // MARK: - Physics Through The Swap

    @Test func directionLock_readsSwappedScreenMovement() {
        let centerRect = ReservationFlowLayout.centerCardRect(centerX: 115, centerY: 631)
        let start = ReservationFlowLayout.Landscape.canonical(CGPoint(x: 631, y: 115))

        #expect(
            ReservationGestureRules.resolveDirection(
                startPoint: start,
                translation: ReservationFlowLayout.Landscape.canonical(CGSize(width: -10, height: 0)),
                centerCardRect: centerRect
            ) == .lift
        )
        #expect(
            ReservationGestureRules.resolveDirection(
                startPoint: start,
                translation: ReservationFlowLayout.Landscape.canonical(CGSize(width: 0, height: 10)),
                centerCardRect: centerRect
            ) == .scroll
        )
        #expect(
            ReservationGestureRules.resolveDirection(
                startPoint: start,
                translation: ReservationFlowLayout.Landscape.canonical(CGSize(width: 10, height: 0)),
                centerCardRect: centerRect
            ) == .ignore
        )
        #expect(
            ReservationGestureRules.resolveDirection(
                startPoint: start,
                translation: ReservationFlowLayout.Landscape.canonical(CGSize(width: -5, height: -5)),
                centerCardRect: centerRect
            ) == .undecided
        )

        #expect(
            ReservationGestureRules.resolveDirection(
                startPoint: ReservationFlowLayout.Landscape.canonical(CGPoint(x: 500, y: 115)),
                translation: ReservationFlowLayout.Landscape.canonical(CGSize(width: -20, height: 0)),
                centerCardRect: centerRect
            ) == .ignore
        )
    }

    @Test func scrollAndSnap_useScreenYAsTheFeedAxis() {
        let moved = ReservationGestureRules.scrollPosition(
            startPosition: 0,
            translationX: -137.296,
            itemCount: 5
        )
        #expect(abs(moved - 1) < tolerance)

        let resisted = ReservationGestureRules.scrollPosition(
            startPosition: 2,
            translationX: -274.593,
            itemCount: 3
        )
        #expect(abs(resisted - 2.2545) < 0.002)

        #expect(
            ReservationGestureRules.snapTargetIndex(
                position: 1.4,
                velocityX: -1000,
                itemCount: 5
            ) == 3
        )
    }

    @Test func swallow_usesScreenLeftEdgeAgainstTheSlit() {
        let slitCenterX: CGFloat = 408
        #expect(
            ReservationGestureRules.shouldSwallowWhileDragging(
                ticketTopY: 444,
                slitCenterY: slitCenterX,
                upwardDistance: 0,
                upwardVelocity: 0
            )
        )
        #expect(
            !ReservationGestureRules.shouldSwallowWhileDragging(
                ticketTopY: 445,
                slitCenterY: slitCenterX,
                upwardDistance: 0,
                upwardVelocity: 0
            )
        )
        #expect(
            ReservationGestureRules.shouldSwallowWhileDragging(
                ticketTopY: slitCenterX + 120,
                slitCenterY: slitCenterX,
                upwardDistance: 24,
                upwardVelocity: 901
            )
        )
        #expect(
            !ReservationGestureRules.shouldSwallowWhileDragging(
                ticketTopY: slitCenterX + 120,
                slitCenterY: slitCenterX,
                upwardDistance: 23.9,
                upwardVelocity: 901
            )
        )
        #expect(
            !ReservationGestureRules.shouldSwallowWhileDragging(
                ticketTopY: slitCenterX + 120,
                slitCenterY: slitCenterX,
                upwardDistance: 24,
                upwardVelocity: 900
            )
        )

        #expect(
            ReservationGestureRules.shouldSwallowOnRelease(
                ticketTopY: 444,
                slitCenterY: slitCenterX,
                upwardVelocity: 0
            )
        )
        #expect(
            !ReservationGestureRules.shouldSwallowOnRelease(
                ticketTopY: 445,
                slitCenterY: slitCenterX,
                upwardVelocity: 0
            )
        )
        #expect(
            ReservationGestureRules.shouldSwallowOnRelease(
                ticketTopY: slitCenterX + 120,
                slitCenterY: slitCenterX,
                upwardVelocity: 901
            )
        )
        #expect(
            !ReservationGestureRules.shouldSwallowOnRelease(
                ticketTopY: slitCenterX + 120,
                slitCenterY: slitCenterX,
                upwardVelocity: 900
            )
        )
    }

    @Test func liftOffset_stopsAtTheSlitTrailingEdge() {
        let slitStopOffset: CGFloat = -102
        #expect(
            ReservationGestureRules.liftOffsetY(
                translationY: -50,
                slitStopOffsetY: slitStopOffset,
                isFull: false
            ) == -50
        )
        #expect(
            ReservationGestureRules.liftOffsetY(
                translationY: 30,
                slitStopOffsetY: slitStopOffset,
                isFull: false
            ) == 0
        )
        #expect(
            ReservationGestureRules.liftOffsetY(
                translationY: -300,
                slitStopOffsetY: slitStopOffset,
                isFull: false
            ) == -300
        )
        #expect(
            ReservationGestureRules.liftOffsetY(
                translationY: -102,
                slitStopOffsetY: slitStopOffset,
                isFull: true
            ) == -102
        )
        let resisted = ReservationGestureRules.liftOffsetY(
            translationY: -202,
            slitStopOffsetY: slitStopOffset,
            isFull: true
        )
        #expect(abs(resisted - (-108)) < tolerance)
    }

    // MARK: - Deck Stack Slot (Global)

    @Test func isDeckFrameSane_acceptSaneWidthAndRejectsAbnormal() {
        let layout = ReservationFlowLayout.Landscape.self
        let columnsRight: CGFloat = 402
        #expect(layout.isDeckFrameSane(
            deckInGlobal: CGRect(x: 510, y: 90, width: 402, height: 300),
            columnsRight: columnsRight
        ))
        #expect(!layout.isDeckFrameSane(
            deckInGlobal: CGRect(x: 510, y: 90, width: 677, height: 300),
            columnsRight: columnsRight
        ))
        #expect(!layout.isDeckFrameSane(
            deckInGlobal: CGRect(x: 510, y: 90, width: 134, height: 300),
            columnsRight: columnsRight
        ))
        #expect(!layout.isDeckFrameSane(
            deckInGlobal: .null,
            columnsRight: columnsRight
        ))
    }

    @Test func stackSlotCenterLocal_placesFirstCardAtExpectedLocalCenter() {
        let layout = ReservationFlowLayout.Landscape.self
        let overlayInGlobal = CGRect(x: 0, y: 0, width: 956, height: 440)
        let columnsRight: CGFloat = 402
        let flowCenterX: CGFloat = 448 + 62
        let deckInGlobal = CGRect(x: 510, y: 90, width: 402, height: 300)
        let faceHeight: CGFloat = 220
        let peekStep = MarsTicketSpec.HubStack.peekStep
        #expect(peekStep == 104)

        let center0 = layout.stackSlotCenterLocal(
            index: 0,
            deckInGlobal: deckInGlobal,
            overlayInGlobal: overlayInGlobal,
            columnsRight: columnsRight,
            flowCenterX: flowCenterX,
            faceHeight: faceHeight,
            peekStep: peekStep
        )
        #expect(center0 != nil)
        #expect(center0!.x == 510)
        #expect(center0!.y == 200)

        let center2 = layout.stackSlotCenterLocal(
            index: 2,
            deckInGlobal: deckInGlobal,
            overlayInGlobal: overlayInGlobal,
            columnsRight: columnsRight,
            flowCenterX: flowCenterX,
            faceHeight: faceHeight,
            peekStep: peekStep
        )
        #expect(center2 != nil)
        #expect(abs(center2!.y - center0!.y - 208) < tolerance)
    }

    @Test func stackSlotCenterLocal_returnsNilWhenDeckFrameIsInsane() {
        let layout = ReservationFlowLayout.Landscape.self
        let overlayInGlobal = CGRect(x: 0, y: 0, width: 956, height: 440)
        let center = layout.stackSlotCenterLocal(
            index: 0,
            deckInGlobal: CGRect(x: 510, y: 90, width: 677, height: 300),
            overlayInGlobal: overlayInGlobal,
            columnsRight: 402,
            flowCenterX: 510,
            faceHeight: 220,
            peekStep: MarsTicketSpec.HubStack.peekStep
        )
        #expect(center == nil)
    }

    @Test func stackSlotCenterLocal_stableWhenOverlayGlobalInputsMatchDespiteNavCollapse() {
        let layout = ReservationFlowLayout.Landscape.self
        let deckInGlobal = CGRect(x: 510, y: 90, width: 402, height: 300)
        let overlayInGlobal = CGRect(x: 0, y: 0, width: 956, height: 440)
        let args = (
            columnsRight: CGFloat(402),
            flowCenterX: CGFloat(510),
            faceHeight: CGFloat(220),
            peekStep: MarsTicketSpec.HubStack.peekStep
        )
        let beforeNavHidden = layout.stackSlotCenterLocal(
            index: 0,
            deckInGlobal: deckInGlobal,
            overlayInGlobal: overlayInGlobal,
            columnsRight: args.columnsRight,
            flowCenterX: args.flowCenterX,
            faceHeight: args.faceHeight,
            peekStep: args.peekStep
        )
        let afterNavHidden = layout.stackSlotCenterLocal(
            index: 0,
            deckInGlobal: deckInGlobal,
            overlayInGlobal: overlayInGlobal,
            columnsRight: args.columnsRight,
            flowCenterX: args.flowCenterX,
            faceHeight: args.faceHeight,
            peekStep: args.peekStep
        )
        #expect(beforeNavHidden == afterNavHidden)
    }

    // MARK: - Global Canvas Alignment

    @Test func overlayInCanvas_mapsLayerGlobalFrameThroughCanvasOrigin() {
        let layout = ReservationFlowLayout.Landscape.self
        let overlay = layout.overlayInCanvas(
            overlayInGlobal: CGRect(x: 0, y: 0, width: 956, height: 440),
            canvasOriginInGlobal: CGPoint(x: 62, y: 32)
        )
        #expect(overlay.minX == -62)
        #expect(overlay.minY == -32)
    }

    @Test func localRect_boardMatchesHubMeasuredFrameOnScreen() {
        let layout = ReservationFlowLayout.Landscape.self
        let overlayInCanvas = layout.overlayInCanvas(
            overlayInGlobal: CGRect(x: 0, y: 0, width: 956, height: 440),
            canvasOriginInGlobal: CGPoint(x: 62, y: 32)
        )
        let boardFrameInCanvas = CGRect(x: 30, y: 8, width: 378, height: 230)
        let boardStart = layout.localRect(boardFrameInCanvas, overlayInCanvas: overlayInCanvas)
        #expect(boardStart.minX == 92)
        #expect(boardStart.width == 378)
        #expect(boardStart.height == 230)
    }

    @Test func flowCenterLocalX_matchesRightColumnTicketMidX() {
        let layout = ReservationFlowLayout.Landscape.self
        let overlayInCanvas = layout.overlayInCanvas(
            overlayInGlobal: CGRect(x: 0, y: 0, width: 956, height: 440),
            canvasOriginInGlobal: CGPoint(x: 62, y: 32)
        )
        let columns = HubLandscapeLayout.columns(availableWidth: 832, compactHeight: true)
        #expect(columns != nil)
        let left = columns!.left
        let right = columns!.right
        #expect(layout.flowCenterLocalX(
            columnsLeft: left,
            columnsRight: right,
            overlayInCanvas: overlayInCanvas
        ) == 693)

        let ticketID = UUID()
        let deckFrame = CGRect(x: left, y: 0, width: right, height: 400)
        let slotMidXCanvas = TrainLayout.slotFrames(
            deckFrame: deckFrame,
            orderedIDs: [ticketID]
        )[ticketID]!.midX
        #expect(slotMidXCanvas == 631)
        let slotMidXLocal = slotMidXCanvas - overlayInCanvas.minX
        #expect(slotMidXLocal == 693)
    }

    @Test func boardAndSlotRects_mapsHubMeasuredBoardOnIPhone18ProMaxLandscape() {
        let layout = ReservationFlowLayout.Landscape.self
        let overlayInCanvas = layout.overlayInCanvas(
            overlayInGlobal: CGRect(x: 0, y: 0, width: 956, height: 440),
            canvasOriginInGlobal: CGPoint(x: 62, y: 32)
        )
        let boardInCanvas = CGRect(x: 30, y: 8, width: 378, height: 230)
        let rects = layout.boardAndSlotRects(boardInCanvas: boardInCanvas, overlayInCanvas: overlayInCanvas)
        #expect(rects.board.minX == 92)
        #expect(rects.board.width == 378)
        #expect(rects.slot.minX == rects.board.maxX)
        #expect(rects.slot.minX == 470)
        #expect(rects.slot.width == 46)
        #expect(rects.slot.height == rects.board.height)
    }

    @Test func boardLocalRect_mapsGlobalBoardToOverlayLocalAtOrigin() {
        let layout = ReservationFlowLayout.Landscape.self
        let boardInGlobal = CGRect(x: 93, y: 78, width: 378, height: 230)
        let overlayInGlobal = CGRect(x: 0, y: 0, width: 956, height: 440)
        let local = layout.boardLocalRect(boardInGlobal: boardInGlobal, overlayInGlobal: overlayInGlobal)
        #expect(local.minX == 93)
        #expect(local.minY == 78)
        #expect(local.width == 378)
        #expect(local.height == 230)
    }

    @Test func boardLocalRect_shiftsByOverlayGlobalOrigin() {
        let layout = ReservationFlowLayout.Landscape.self
        let boardInGlobal = CGRect(x: 93, y: 78, width: 378, height: 230)
        let overlayInGlobal = CGRect(x: 62, y: 0, width: 956, height: 440)
        let local = layout.boardLocalRect(boardInGlobal: boardInGlobal, overlayInGlobal: overlayInGlobal)
        #expect(local.minX == 31)
    }

    @Test func boardLocalRect_andIsBoardGroupVisible_atHubMeasurements() {
        let layout = ReservationFlowLayout.Landscape.self
        let overlayWidth: CGFloat = 956

        let atOrigin = layout.boardLocalRect(
            boardInGlobal: CGRect(x: 93, y: 78, width: 378, height: 230),
            overlayInGlobal: CGRect(x: 0, y: 0, width: 956, height: 440)
        )
        #expect(layout.isBoardGroupVisible(board: atOrigin, overlayWidth: overlayWidth))

        let shifted = layout.boardLocalRect(
            boardInGlobal: CGRect(x: 93, y: 78, width: 378, height: 230),
            overlayInGlobal: CGRect(x: 62, y: 0, width: 956, height: 440)
        )
        #expect(layout.isBoardGroupVisible(board: shifted, overlayWidth: overlayWidth))

        let escapedLeft = layout.boardLocalRect(
            boardInGlobal: CGRect(x: -405, y: 0, width: 378, height: 230),
            overlayInGlobal: CGRect(x: 0, y: 0, width: 956, height: 440)
        )
        #expect(escapedLeft.minX == -405)
        #expect(!layout.isBoardGroupVisible(board: escapedLeft, overlayWidth: overlayWidth))
    }

    @Test func boardLocalRect_boardMinXStableRegardlessOfOverlayYAndCanvasOrigin() {
        let layout = ReservationFlowLayout.Landscape.self
        let boardInGlobal = CGRect(x: 93, y: 78, width: 378, height: 230)
        let overlayA = CGRect(x: 62, y: 32, width: 956, height: 440)
        let overlayB = CGRect(x: 62, y: 0, width: 956, height: 440)
        let localA = layout.boardLocalRect(boardInGlobal: boardInGlobal, overlayInGlobal: overlayA)
        let localB = layout.boardLocalRect(boardInGlobal: boardInGlobal, overlayInGlobal: overlayB)
        #expect(localA.minX == localB.minX)
        #expect(localA.minX == 31)
    }

    @Test func isBoardGroupVisible_rejectsOffscreenMeasuredBoard() {
        let layout = ReservationFlowLayout.Landscape.self
        let overlayWidth: CGFloat = 956
        let escapedLeft = CGRect(x: -405, y: 0, width: 378, height: 230)
        #expect(!layout.isBoardGroupVisible(board: escapedLeft, overlayWidth: overlayWidth))
        let valid = CGRect(x: 92, y: 0, width: 378, height: 230)
        #expect(layout.isBoardGroupVisible(board: valid, overlayWidth: overlayWidth))
        let escapedRight = CGRect(x: 600, y: 0, width: 378, height: 230)
        #expect(!layout.isBoardGroupVisible(board: escapedRight, overlayWidth: overlayWidth))
    }

    @Test func boardAndSlotRects_holdWithZeroSafeAreaInset() {
        let layout = ReservationFlowLayout.Landscape.self
        let overlayInCanvas = layout.overlayInCanvas(
            overlayInGlobal: CGRect(x: 0, y: 0, width: 956, height: 440),
            canvasOriginInGlobal: CGPoint(x: 0, y: 32)
        )
        let boardInCanvas = CGRect(x: 8, y: 8, width: 378, height: 230)
        let rects = layout.boardAndSlotRects(boardInCanvas: boardInCanvas, overlayInCanvas: overlayInCanvas)
        #expect(rects.board.minX == 8)
        #expect(rects.board.width == 378)
        #expect(rects.slot.minX == rects.board.maxX)
        #expect(rects.slot.width == 46)
    }

    @Test func localRect_boardAndFlowCenter_holdWithZeroSafeAreaInset() {
        let layout = ReservationFlowLayout.Landscape.self
        let overlayInCanvas = layout.overlayInCanvas(
            overlayInGlobal: CGRect(x: 0, y: 0, width: 956, height: 440),
            canvasOriginInGlobal: CGPoint(x: 0, y: 32)
        )
        let boardFrameInCanvas = CGRect(x: 30, y: 8, width: 378, height: 230)
        let boardStart = layout.localRect(boardFrameInCanvas, overlayInCanvas: overlayInCanvas)
        #expect(boardStart.minX == 30)
        #expect(boardStart.width == 378)
        #expect(boardStart.height == 230)

        let columnsLeft: CGFloat = 348
        let columnsRight: CGFloat = 402
        let flowLocal = layout.flowCenterLocalX(
            columnsLeft: columnsLeft,
            columnsRight: columnsRight,
            overlayInCanvas: overlayInCanvas
        )
        let ticketID = UUID()
        let deckFrame = CGRect(x: columnsLeft, y: 0, width: columnsRight, height: 400)
        let slotMidXCanvas = TrainLayout.slotFrames(
            deckFrame: deckFrame,
            orderedIDs: [ticketID]
        )[ticketID]!.midX
        #expect(slotMidXCanvas - overlayInCanvas.minX == flowLocal)
    }

    @Test func tappedSideIndex_usesCanonicalScreenPoints() {
        #expect(
            ReservationGestureRules.tappedSideIndex(
                at: ReservationFlowLayout.Landscape.canonical(CGPoint(x: 631, y: 252)),
                currentPosition: 1,
                itemCount: 4,
                centerX: 115,
                centerY: 631
            ) == 2
        )
        #expect(
            ReservationGestureRules.tappedSideIndex(
                at: ReservationFlowLayout.Landscape.canonical(CGPoint(x: 631, y: 115)),
                currentPosition: 1,
                itemCount: 4,
                centerX: 115,
                centerY: 631
            ) == nil
        )
        #expect(
            ReservationGestureRules.tappedSideIndex(
                at: ReservationFlowLayout.Landscape.canonical(CGPoint(x: 631, y: 330)),
                currentPosition: 1,
                itemCount: 4,
                centerX: 115,
                centerY: 631
            ) == 3
        )
    }
}
