//
//  HubLandscapeLayoutTests.swift
//  Todo trainTests
//

import CoreGraphics
import Testing
@testable import Todo_train

struct HubLandscapeLayoutTests {
    @Test func columns_requiresCompactHeight() {
        #expect(HubLandscapeLayout.columns(availableWidth: 0, compactHeight: false) == nil)
        #expect(HubLandscapeLayout.columns(availableWidth: 832, compactHeight: false) == nil)
        #expect(HubLandscapeLayout.columns(availableWidth: 1000, compactHeight: false) == nil)
    }

    @Test func columns_widePhone_keepsTicketColumnAndCapsBoard() {
        let columns = HubLandscapeLayout.columns(availableWidth: 832, compactHeight: true)
        #expect(columns?.left == 430)
        #expect(columns?.right == 402)
        #expect(columns?.boardWidth == 378)

        let face = TrainLayout.ticketFaceSize(containerWidth: 402)
        #expect(face.width == 370)
        #expect(face.height == MarsTicketSpec.height(forWidth: 370))
        #expect(abs(face.height - 250.3) < 0.05)
    }

    @Test func columns_narrowerLeft_shrinksBoardAndKeepsTicketColumn() {
        let columns = HubLandscapeLayout.columns(availableWidth: 750, compactHeight: true)
        #expect(columns?.left == 348)
        #expect(columns?.right == 402)
        #expect(columns?.boardWidth == 332)
    }

    @Test func columns_minimumLeftAndUnmeasuredWidth() {
        #expect(HubLandscapeLayout.columns(availableWidth: 741, compactHeight: true) == nil)
        let minimum = HubLandscapeLayout.columns(availableWidth: 742, compactHeight: true)
        #expect(minimum != nil)
        #expect(minimum?.left == 340)
        #expect(minimum?.right == 402)

        let measured = HubLandscapeLayout.columns(availableWidth: 832, compactHeight: true)
        #expect(HubLandscapeLayout.columns(availableWidth: 0, compactHeight: true) == measured)
        #expect(HubLandscapeLayout.columns(availableWidth: 1, compactHeight: true) == measured)
    }

    @Test func presentPlacement_centersTicketOnRightAndPairOnBoard() throws {
        let columns = try #require(HubLandscapeLayout.columns(availableWidth: 832, compactHeight: true))
        let placement = HubLandscapeLayout.presentPlacement(
            overlaySize: CGSize(width: 832, height: 339),
            columns: columns,
            ticketSize: CGSize(width: 370, height: 250.3),
            signHeight: 110.1,
            plateHeight: 110.1
        )
        #expect(abs(placement.ticketCenter.x - 631) < 0.001)
        #expect(abs(placement.ticketCenter.y - 169.5) < 0.001)

        #expect(abs(placement.signFrame.midX - 197) < 0.001)
        #expect(abs(placement.signFrame.width - 370) < 0.001)
        let plate = try #require(placement.plateFrame)
        #expect(abs(plate.midX - 197) < 0.001)
        #expect(abs(plate.width - 370) < 0.001)
        #expect(abs(plate.minY - placement.signFrame.maxY - 10) < 0.001)
        let pairMidY = (placement.signFrame.minY + plate.maxY) / 2
        #expect(abs(pairMidY - 169.5) < 0.001)
    }

    @Test func presentPlacement_dropsPlateWhenThePairDoesNotFit() throws {
        let columns = try #require(HubLandscapeLayout.columns(availableWidth: 832, compactHeight: true))
        let placement = HubLandscapeLayout.presentPlacement(
            overlaySize: CGSize(width: 832, height: 240),
            columns: columns,
            ticketSize: CGSize(width: 370, height: 250.3),
            signHeight: 110.1,
            plateHeight: 110.1
        )
        #expect(placement.plateFrame == nil)
        #expect(abs(placement.signFrame.midY - 120) < 0.001)
        #expect(abs(placement.signFrame.midX - 197) < 0.001)
    }

    @Test func liftedChromeShift_is28() {
        #expect(HubLandscapeLayout.liftedChromeShift == 28)
    }
}
