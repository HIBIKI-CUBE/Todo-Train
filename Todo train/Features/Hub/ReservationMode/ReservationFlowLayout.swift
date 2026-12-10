//
//  ReservationFlowLayout.swift
//  Todo train
//

import CoreGraphics
import SwiftUI
import TodoTrainTicketUI

enum ReservationMotion {
    /// 予約モードの出入りで動かすものすべてに使う唯一のばね（掲示板・投入口・切符の回転・上のバー・下のタブ）。
    static let toggle = Animation.spring(response: 0.36, dampingFraction: 0.98)
    /// 横のスナップ（k300 c34）
    static let horizontalSnap = Animation.spring(response: 0.36, dampingFraction: 0.98)
    static let horizontalSnapSpring = Spring(response: 0.36, dampingRatio: 0.98)
    /// 持ち上げの影と拡大（k600 c44）
    static let liftEmphasis = Animation.spring(response: 0.26, dampingFraction: 0.90)
    /// 掲示板まわりの出入り（投入口・上のバー・下のタブ、k300 c34）
    static let chrome = toggle
    static let chromeDuration: TimeInterval = 0.36
    static let chromeBounce: CGFloat = 0.02
    /// 持ち上げを離して帰るとき（TrainTheme.Motion.spring 相当、速度引き継ぎ用）
    static let liftReturnSpring = Spring(response: 0.38, dampingRatio: 0.82)
}

enum ReservationFlowLayout {
    static let topBarHeight: CGFloat = 44
    static let boardGapBelowTopBar: CGFloat = 8
    static let slotPlateHeight: CGFloat = 46
    static let slitTopOffset: CGFloat = 19
    static let slitHeight: CGFloat = 6
    static let slitCornerRadius: CGFloat = 3
    static let slitExtraWidth: CGFloat = 10

    /// 回転後の縦サイズ（pt）
    static let rotatedHeight: CGFloat = 236
    /// 回転後の横サイズ（236 × 57.5 ÷ 85 ≒ 160pt）
    static let rotatedWidth: CGFloat =
        rotatedHeight * MarsTicketSpec.aspectHeight / MarsTicketSpec.aspectWidth
    /// 投入口の下端から中央の切符の中心までの距離（118 + 118）
    static let centerGapFromSlotBottom: CGFloat = 118 + 118
    /// 中央の切符の下端からヒントまでの間隔
    static let hintGapBelowCard: CGFloat = 22

    /// 中央から 1 枚目までの横間隔（160 × 0.86 ≒ 137pt）
    static let firstStep: CGFloat = rotatedWidth * 0.86
    /// 2 枚目より外で 1 枚ごとに足す横間隔（160 × 0.34 ≒ 54pt）
    static let outerStep: CGFloat = rotatedWidth * 0.34

    static let sideScaleReduction: CGFloat = 0.14
    static let maxYawDegrees: Double = 48
    static let perspectiveDistance: CGFloat = 1000
    static let liftScaleMultiplier: CGFloat = 1.04
    static let tabBarHideOffsetY: CGFloat = 90

    struct CardPose: Equatable {
        var offsetX: CGFloat
        var scaleFactor: CGFloat
        var yawDegrees: Double
        var zIndex: Double
    }

    static var slitWidth: CGFloat {
        rotatedWidth + slitExtraWidth
    }

    static func baseScale(stackCardWidth: CGFloat) -> CGFloat {
        rotatedHeight / max(1, stackCardWidth)
    }

    static func boardTargetTopY(topBarTopY: CGFloat) -> CGFloat {
        topBarTopY + topBarHeight + boardGapBelowTopBar
    }

    static func slotBottomY(boardBottomY: CGFloat) -> CGFloat {
        boardBottomY + slotPlateHeight
    }

    static func slitCenterY(boardBottomY: CGFloat) -> CGFloat {
        boardBottomY + slitTopOffset + slitHeight / 2
    }

    static func slitBottomY(boardBottomY: CGFloat) -> CGFloat {
        boardBottomY + slitTopOffset + slitHeight
    }

    static func flowCenterY(boardBottomY: CGFloat) -> CGFloat {
        slotBottomY(boardBottomY: boardBottomY) + centerGapFromSlotBottom
    }

    static func hintTopY(boardBottomY: CGFloat) -> CGFloat {
        flowCenterY(boardBottomY: boardBottomY) + rotatedHeight / 2 + hintGapBelowCard
    }

    static func perspective(for stackCardSize: CGSize) -> CGFloat {
        let extent = max(1, max(stackCardSize.width, stackCardSize.height))
        return extent / perspectiveDistance
    }

    /// `distance` = `CGFloat(index) - carouselPosition`
    static func cardPose(distance d: CGFloat) -> CardPose {
        let absD = abs(d)
        let sign: CGFloat = d < 0 ? -1 : (d > 0 ? 1 : 0)
        let x: CGFloat
        if absD <= 1 {
            x = d * firstStep
        } else {
            x = sign * (firstStep + (absD - 1) * outerStep)
        }
        let clampedAbs = min(absD, 1)
        let scaleFactor = 1 - sideScaleReduction * clampedAbs
        let clampedD = min(max(d, -1), 1)
        let yawDegrees = -Double(clampedD) * maxYawDegrees
        let zIndex = 1000 - Double(absD)
        return CardPose(
            offsetX: x,
            scaleFactor: scaleFactor,
            yawDegrees: yawDegrees,
            zIndex: zIndex
        )
    }

    static func centerCardRect(centerX: CGFloat, centerY: CGFloat) -> CGRect {
        CGRect(
            x: centerX - rotatedWidth / 2,
            y: centerY - rotatedHeight / 2,
            width: rotatedWidth,
            height: rotatedHeight
        )
    }

    /// 3D の傾きを反映した見かけの当たり枠。
    static func projectedCardRect(distance d: CGFloat, centerX: CGFloat, centerY: CGFloat) -> CGRect {
        let pose = cardPose(distance: d)
        let yawRadians = abs(pose.yawDegrees) * .pi / 180
        let width = rotatedWidth * pose.scaleFactor * CGFloat(cos(yawRadians))
        let height = rotatedHeight * pose.scaleFactor
        return CGRect(
            x: centerX + pose.offsetX - width / 2,
            y: centerY - height / 2,
            width: width,
            height: height
        )
    }

    /// 積み重ねおよび予約モードの列に出す切符を絞り込む（停車中・予約済み・乗車中を除く）。
    static func stackTickets(
        openTickets: [Ticket],
        pausedTicketIDs: Set<UUID>,
        reservedTicketIDs: Set<UUID>,
        ridingTicketID: UUID?
    ) -> [Ticket] {
        openTickets.filter { ticket in
            !pausedTicketIDs.contains(ticket.id)
                && !reservedTicketIDs.contains(ticket.id)
                && ticket.id != ridingTicketID
        }
    }
}

extension ReservationFlowLayout {
    /// 横持ちの予約。切符は回さない。物理へ渡す前に、画面の x と y を入れ替える。
    enum Landscape {
        static let slotPlateWidth: CGFloat = 46
        static let slitLeadingOffset: CGFloat = 19
        static let hintGapBelowBoard: CGFloat = 8

        static func canonical(_ p: CGPoint) -> CGPoint {
            CGPoint(x: p.y, y: p.x)
        }

        static func canonical(_ s: CGSize) -> CGSize {
            CGSize(width: s.height, height: s.width)
        }

        static func canonical(_ r: CGRect) -> CGRect {
            CGRect(x: r.minY, y: r.minX, width: r.height, height: r.width)
        }

        static func slitCenterX(boardTrailingX: CGFloat) -> CGFloat {
            boardTrailingX + slitLeadingOffset + ReservationFlowLayout.slitHeight / 2
        }

        static func slitTrailingX(boardTrailingX: CGFloat) -> CGFloat {
            boardTrailingX + slitLeadingOffset + ReservationFlowLayout.slitHeight
        }

        static func slotTrailingX(boardTrailingX: CGFloat) -> CGFloat {
            boardTrailingX + slotPlateWidth
        }

        static func flowCenterX(columnsLeft: CGFloat, columnsRight: CGFloat) -> CGFloat {
            columnsLeft + columnsRight / 2
        }

        /// 層の枠（グローバル座標）と、キャンバス原点（グローバル座標）から、層の枠をキャンバス座標で返す。
        static func overlayInCanvas(overlayInGlobal: CGRect, canvasOriginInGlobal: CGPoint) -> CGRect {
            CGRect(
                x: overlayInGlobal.minX - canvasOriginInGlobal.x,
                y: overlayInGlobal.minY - canvasOriginInGlobal.y,
                width: overlayInGlobal.width,
                height: overlayInGlobal.height
            )
        }

        /// キャンバス座標の枠を、層のローカル座標へ移す。大きさは変えない。
        static func localRect(_ canvasRect: CGRect, overlayInCanvas: CGRect) -> CGRect {
            CGRect(
                x: canvasRect.minX - overlayInCanvas.minX,
                y: canvasRect.minY - overlayInCanvas.minY,
                width: canvasRect.width,
                height: canvasRect.height
            )
        }

        /// グローバル座標で測った掲示板の枠を、層のローカル座標へ移す。大きさは変えない。
        static func boardLocalRect(boardInGlobal: CGRect, overlayInGlobal: CGRect) -> CGRect {
            CGRect(
                x: boardInGlobal.minX - overlayInGlobal.minX,
                y: boardInGlobal.minY - overlayInGlobal.minY,
                width: boardInGlobal.width,
                height: boardInGlobal.height
            )
        }

        /// 層のローカル座標での掲示板と、その右端に付くスロット板の枠。
        static func boardAndSlotRects(boardInCanvas: CGRect, overlayInCanvas: CGRect) -> (board: CGRect, slot: CGRect) {
            let board = localRect(boardInCanvas, overlayInCanvas: overlayInCanvas)
            let slot = CGRect(x: board.maxX, y: board.minY, width: slotPlateWidth, height: board.height)
            return (board, slot)
        }

        /// 掲示板とスロット板が、層の幅の内側に収まっているか。外れていたら実測の枠を使わない。
        static func isBoardGroupVisible(board: CGRect, overlayWidth: CGFloat) -> Bool {
            board.minX >= -1 && board.maxX + slotPlateWidth <= overlayWidth + 1
        }

        /// 切符の流れの中心 x（層のローカル座標）。右カラムの切符の中心と同じ位置。
        static func flowCenterLocalX(columnsLeft: CGFloat, columnsRight: CGFloat, overlayInCanvas: CGRect) -> CGFloat {
            flowCenterX(columnsLeft: columnsLeft, columnsRight: columnsRight) - overlayInCanvas.minX
        }

        static func hintTopY(boardBottomY: CGFloat) -> CGFloat {
            boardBottomY + hintGapBelowBoard
        }

        static func centeredBoardTop(overlayHeight: CGFloat, boardHeight: CGFloat) -> CGFloat {
            (overlayHeight - boardHeight) / 2
        }

        static func slitTop(plateHeight: CGFloat) -> CGFloat {
            (plateHeight - ReservationFlowLayout.slitWidth) / 2
        }

        /// 正の角度は上の辺が奥へ行く。中央から離れた側の辺が手前に来る。
        static func tiltDegrees(distance d: CGFloat) -> Double {
            Double(min(max(d, -1), 1)) * ReservationFlowLayout.maxYawDegrees
        }

        struct CardPose: Equatable {
            var offsetY: CGFloat
            var scaleFactor: CGFloat
            var tiltDegrees: Double
            var zIndex: Double
        }

        static func cardPose(distance d: CGFloat) -> CardPose {
            let portrait = ReservationFlowLayout.cardPose(distance: d)
            return CardPose(
                offsetY: portrait.offsetX,
                scaleFactor: portrait.scaleFactor,
                tiltDegrees: tiltDegrees(distance: d),
                zIndex: portrait.zIndex
            )
        }

        static func centerCardRect(centerX: CGFloat, centerY: CGFloat) -> CGRect {
            CGRect(
                x: centerX - ReservationFlowLayout.rotatedHeight / 2,
                y: centerY - ReservationFlowLayout.rotatedWidth / 2,
                width: ReservationFlowLayout.rotatedHeight,
                height: ReservationFlowLayout.rotatedWidth
            )
        }

        static func projectedCardRect(distance d: CGFloat, centerX: CGFloat, centerY: CGFloat) -> CGRect {
            let pose = cardPose(distance: d)
            let tiltRadians = pose.tiltDegrees * .pi / 180
            let width = ReservationFlowLayout.rotatedHeight * pose.scaleFactor
            let height = ReservationFlowLayout.rotatedWidth * pose.scaleFactor * CGFloat(cos(tiltRadians))
            return CGRect(
                x: centerX - width / 2,
                y: centerY + pose.offsetY - height / 2,
                width: width,
                height: height
            )
        }

        /// グローバル座標で測ったデッキの枠が、右カラムの幅として妥当か。
        static func isDeckFrameSane(deckInGlobal: CGRect, columnsRight: CGFloat) -> Bool {
            !deckInGlobal.isNull
                && deckInGlobal.width >= columnsRight - 40
                && deckInGlobal.width <= columnsRight + 2
        }

        /// 積んだ切符の始点（層のローカル座標）。x は右カラムの中心に固定する。
        /// y はグローバル座標のデッキ枠から決める。デッキ枠が妥当でないときは nil。
        static func stackSlotCenterLocal(
            index: Int,
            deckInGlobal: CGRect,
            overlayInGlobal: CGRect,
            columnsRight: CGFloat,
            flowCenterX: CGFloat,
            faceHeight: CGFloat,
            peekStep: CGFloat
        ) -> CGPoint? {
            guard isDeckFrameSane(deckInGlobal: deckInGlobal, columnsRight: columnsRight) else { return nil }
            let topGlobal = deckInGlobal.minY + CGFloat(index) * peekStep
            return CGPoint(x: flowCenterX, y: topGlobal + faceHeight / 2 - overlayInGlobal.minY)
        }
    }
}
