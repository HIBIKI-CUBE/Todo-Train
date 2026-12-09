//
//  HubLandscapeLayout.swift
//  Todo train
//
//  Landscape Hub with a fixed ticket column. Portrait and the narrow split
//  stay on TrainLayout.shouldSplitHub.
//

import CoreGraphics
import TodoTrainTicketUI

nonisolated enum HubLandscapeLayout {
    /// Ticket face 370 plus the deck's horizontal inset on both sides.
    static let ticketColumnWidth: CGFloat = 402
    static let boardMaxWidth: CGFloat = 378
    static let boardLeading: CGFloat = 8
    static let boardTrailingMargin: CGFloat = 8
    static let minimumLeftWidth: CGFloat = 340
    /// Unmeasured compact width. Same stand-in the split uses so landscape does not flash portrait.
    static let unmeasuredWidth: CGFloat = 832
    static let liftedChromeShift: CGFloat = 28
    static let signPlateGap: CGFloat = MarsTicketSpec.HubStack.departSignGap
    static let plateBottomMargin: CGFloat = MarsTicketSpec.HubStack.timetablePlateBottomMargin

    struct Columns: Equatable, Sendable {
        var left: CGFloat
        var right: CGFloat
    }

    struct PresentPlacement: Equatable, Sendable {
        var ticketCenter: CGPoint
        var signFrame: CGRect
        var plateFrame: CGRect?
    }

    /// Nil keeps the caller on the existing split or the portrait stack.
    /// Compact height is required. An unmeasured width is treated as 832.
    static func columns(availableWidth: CGFloat, compactHeight: Bool) -> Columns? {
        guard compactHeight else { return nil }
        let width = availableWidth <= 1 ? unmeasuredWidth : availableWidth
        let right = ticketColumnWidth
        let left = width - right
        guard left >= minimumLeftWidth else { return nil }
        return Columns(left: left, right: right)
    }

    /// Ticket rests in the right column. Sign and plate share the board's center.
    /// The plate is omitted when the pair plus the top and bottom margins do not fit.
    static func presentPlacement(
        overlaySize: CGSize,
        columns: Columns,
        ticketSize: CGSize,
        signHeight: CGFloat,
        plateHeight: CGFloat
    ) -> PresentPlacement {
        let ticketCenter = CGPoint(
            x: columns.left + ticketColumnWidth / 2,
            y: overlaySize.height / 2
        )
        let width = min(ticketSize.width, columns.boardWidth)
        let centerX = boardLeading + columns.boardWidth / 2
        let originX = centerX - width / 2
        let groupHeight = signHeight + signPlateGap + plateHeight
        let midY = overlaySize.height / 2
        guard overlaySize.height >= groupHeight + plateBottomMargin * 2 else {
            return PresentPlacement(
                ticketCenter: ticketCenter,
                signFrame: CGRect(
                    x: originX,
                    y: midY - signHeight / 2,
                    width: width,
                    height: signHeight
                ),
                plateFrame: nil
            )
        }
        let groupTop = midY - groupHeight / 2
        return PresentPlacement(
            ticketCenter: ticketCenter,
            signFrame: CGRect(x: originX, y: groupTop, width: width, height: signHeight),
            plateFrame: CGRect(
                x: originX,
                y: groupTop + signHeight + signPlateGap,
                width: width,
                height: plateHeight
            )
        )
    }
}

nonisolated extension HubLandscapeLayout.Columns {
    var boardWidth: CGFloat {
        min(
            HubLandscapeLayout.boardMaxWidth,
            left - HubLandscapeLayout.boardLeading - HubLandscapeLayout.boardTrailingMargin
        )
    }
}
