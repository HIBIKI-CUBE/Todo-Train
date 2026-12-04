//
//  HubDepartTicketFly.swift
//  Todo train
//
//  発車を押したあと、先発の切符が掲示板から出てきて右へ飛ぶ。
//  飛び方は Mac のいまやる発車（ImaYaruFlight.exit）と同じで、高さを変えず勢いをつけて画面の外まで進む。
//  飛び始めた切符は乗車の画面が開くまで残し、ズームの起点にする。
//

import SwiftUI
import TodoTrainTicketUI

struct HubDepartTicketFly: View {
    let ticket: Ticket
    let departure: HubDeparture
    /// 掲示板の枠（HubTicketCanvas の座標）。
    let boardFrame: CGRect
    let zoomNamespace: Namespace.ID

    static let cardWidth: CGFloat = 361

    var body: some View {
        let cardSize = CGSize(
            width: Self.cardWidth,
            height: MarsTicketSpec.height(forWidth: Self.cardWidth)
        )
        GeometryReader { geo in
            TimelineView(.animation) { context in
                let pose = HubDepartTimeline.ticketPose(
                    at: departure.elapsed(at: context.date),
                    boardFrame: boardFrame,
                    canvasWidth: geo.size.width,
                    headRowY: HubDepartureBoard.Layout.headRowCenterY,
                    windowCenterY: HubDepartureBoard.Layout.windowCenterY,
                    cardWidth: cardSize.width
                )
                MarsTicketView(content: MarsTicketContent(ticket: ticket), density: .hub)
                    .equatable()
                    .frame(width: cardSize.width, height: cardSize.height)
                    .matchedTransitionSource(id: ticket.id, in: zoomNamespace)
                    .shadow(color: .black.opacity(0.28), radius: 16, y: 8)
                    .scaleEffect(pose?.scale ?? 0.2)
                    .rotationEffect(.degrees(pose?.rotationDegrees ?? 0))
                    .opacity(pose?.opacity ?? 0)
                    .position(
                        x: pose?.center.x ?? boardFrame.midX,
                        y: pose?.center.y ?? (boardFrame.minY + HubDepartureBoard.Layout.headRowCenterY)
                    )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
