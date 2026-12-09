//
//  HubLandscapeDepartChoreography.swift
//  Todo train
//
//  横持ち 2 カラムの発車。脇の切符がはけ、看板が出て、選んだ切符が右へ飛ぶ。
//  縦持ちと、2 カラムに落ちない横持ちはここを通らない。
//

import SwiftUI
import TodoTrainTicketUI

struct HubLandscapeDeparture: Equatable {
    enum Source: Equatable {
        /// 持ち上げた切符。休み位置からの手の位置。
        case held(offset: CGSize)
        /// 積んだ切符。中心は HubTicketCanvas の座標（スワイプ量を含む）。
        case deck(center: CGPoint, tiltDegrees: Double)
        /// 掲示板の押し棒。
        case board
    }

    var ticketID: UUID
    var source: Source
    var startedAt: Date
}

/// 横持ち発車の時刻。秒と pt。`elapsed` は `startedAt` から。
enum HubLandscapeDepartTimeline {
    static let sideLeaveDuration: TimeInterval = 0.22
    static let sideLeaveShift: CGFloat = 90
    static let sideLeaveStagger: TimeInterval = 0.014
    static let settleDuration: TimeInterval = 0.26
    static let infoLeaveDelay: TimeInterval = 0.06
    static let infoLeaveDuration: TimeInterval = 0.26
    static let infoLeaveShift: CGFloat = 520
    static let signEnterDelay: TimeInterval = 0.18
    static let signEnterDuration: TimeInterval = 0.26
    static let signEnterShift: CGFloat = 480
    static let flyWait: TimeInterval = 0.76
    static let flyDuration: TimeInterval = HubDepartTimeline.flyDuration
    static let flyPower: Double = HubDepartTimeline.flyPower
    static let flyEdge: CGFloat = 20
    static let dimFadeDuration: TimeInterval = 0.42

    /// CSS `cubic-bezier(.2,.9,.3,1)`。A と B が休み位置へ収まる。
    static let settleCurve = UnitCurve.bezier(
        startControlPoint: UnitPoint(x: 0.2, y: 0.9),
        endControlPoint: UnitPoint(x: 0.3, y: 1)
    )
    /// 看板が左から入る。`cubic-bezier(.12,.9,.2,1)`。
    static let signEnterCurve = UnitCurve.bezier(
        startControlPoint: UnitPoint(x: 0.12, y: 0.9),
        endControlPoint: UnitPoint(x: 0.2, y: 1)
    )

    /// 押し棒だけ、切符が出終わるまで共通の段取りを遅らせる。
    static func lead(for source: HubLandscapeDeparture.Source) -> TimeInterval {
        switch source {
        case .board:
            return HubDepartTimeline.fly
        case .held, .deck:
            return 0
        }
    }

    /// `t0` から飛び始めまで。看板がもう出ている A は 1.02、B と C は 1.20。
    static func flyStart(signAlreadyShown: Bool) -> TimeInterval {
        let signReady = signAlreadyShown ? signEnterDelay : signEnterDelay + signEnterDuration
        return max(signReady, settleDuration) + flyWait
    }

    struct FlightPose: Equatable {
        var center: CGPoint
        var scale: CGFloat
        var tiltDegrees: Double
        var opacity: Double
    }

    /// 描く View の局所座標。`boardFrame` は押し棒のときだけ使う。
    static func flightPose(
        elapsed: TimeInterval,
        source: HubLandscapeDeparture.Source,
        restCenter: CGPoint,
        boardFrame: CGRect,
        destinationCenterX: CGFloat
    ) -> FlightPose? {
        let pose: FlightPose
        switch source {
        case .held(let offset):
            pose = settledPose(
                elapsed: elapsed,
                start: CGPoint(x: restCenter.x + offset.width, y: restCenter.y + offset.height),
                tilt: 0,
                restCenter: restCenter
            )
        case .deck(let center, let tilt):
            pose = settledPose(
                elapsed: elapsed,
                start: center,
                tilt: tilt,
                restCenter: restCenter
            )
        case .board:
            guard let emerged = boardPose(
                elapsed: elapsed,
                restCenter: restCenter,
                boardFrame: boardFrame
            ) else { return nil }
            pose = emerged
        }
        return flown(
            pose,
            elapsed: elapsed,
            source: source,
            restCenter: restCenter,
            destinationCenterX: destinationCenterX
        )
    }

    /// B と C の看板。持ち上げ中は `nil`（すでに出ている看板を動かさない）。
    static func signPose(
        elapsed: TimeInterval,
        source: HubLandscapeDeparture.Source
    ) -> (offsetX: CGFloat, opacity: Double)? {
        if case .held = source { return nil }
        let e0 = elapsed - lead(for: source)
        guard e0 >= signEnterDelay else { return nil }
        let u = min(max((e0 - signEnterDelay) / signEnterDuration, 0), 1)
        let p = signEnterCurve.value(at: u)
        return (offsetX: -signEnterShift * CGFloat(1 - p), opacity: 1)
    }

    private static func settledPose(
        elapsed: TimeInterval,
        start: CGPoint,
        tilt: Double,
        restCenter: CGPoint
    ) -> FlightPose {
        let u = min(max(elapsed / settleDuration, 0), 1)
        let p = settleCurve.value(at: u)
        return FlightPose(
            center: CGPoint(
                x: start.x + (restCenter.x - start.x) * CGFloat(p),
                y: start.y + (restCenter.y - start.y) * CGFloat(p)
            ),
            scale: 1,
            tiltDegrees: tilt * (1 - p),
            opacity: 1
        )
    }

    private static func boardPose(
        elapsed: TimeInterval,
        restCenter: CGPoint,
        boardFrame: CGRect
    ) -> FlightPose? {
        guard elapsed >= HubDepartTimeline.emerge else { return nil }
        if elapsed >= HubDepartTimeline.fly {
            return FlightPose(center: restCenter, scale: 1, tiltDegrees: 0, opacity: 1)
        }
        let u = (elapsed - HubDepartTimeline.emerge) / HubDepartTimeline.emergeDuration
        let eased = 1 - pow(1 - u, 3)
        let start = CGPoint(
            x: boardFrame.midX,
            y: boardFrame.minY + HubDepartureBoard.Layout.headRowCenterY
        )
        return FlightPose(
            center: CGPoint(
                x: start.x + (restCenter.x - start.x) * CGFloat(eased),
                y: start.y + (restCenter.y - start.y) * CGFloat(eased)
            ),
            scale: 0.2 + 0.8 * CGFloat(eased),
            tiltDegrees: 0,
            opacity: min(1, u * 3.2)
        )
    }

    private static func flown(
        _ pose: FlightPose,
        elapsed: TimeInterval,
        source: HubLandscapeDeparture.Source,
        restCenter: CGPoint,
        destinationCenterX: CGFloat
    ) -> FlightPose {
        var pose = pose
        let signAlreadyShown: Bool
        if case .held = source {
            signAlreadyShown = true
        } else {
            signAlreadyShown = false
        }
        let ef = elapsed - lead(for: source) - flyStart(signAlreadyShown: signAlreadyShown)
        guard ef > 0 else { return pose }
        let f = min(ef / flyDuration, 1)
        pose.center.x = restCenter.x + CGFloat(pow(f, flyPower)) * (destinationCenterX - restCenter.x)
        return pose
    }
}

/// 飛ぶ切符と、B と C の看板。`hubPresentOverlay` の手前に、同じ寸法で重ねる。
struct HubLandscapeDepartLayer: View {
    let ticket: Ticket
    let departure: HubLandscapeDeparture
    let columns: HubLandscapeLayout.Columns
    /// HubTicketCanvas の座標。押し棒のときだけ使う。
    let boardFrame: CGRect
    let zoomNamespace: Namespace.ID
    let canBoard: Bool

    @State private var screenMaxX: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let overlaySize = geo.size
            let overlayFrame = geo.frame(in: .named(HubTicketCanvas.spaceName))
            let size = TrainLayout.presentedCardSize(overlayWidth: columns.right)
            let signHeight = size.height * MarsTicketSpec.HubStack.departSignHeightRatio
            let plateHeight = MarsTicketSpec.HubStack.timetablePlateHeight(ticketHeight: size.height)
            let placement = HubLandscapeLayout.presentPlacement(
                overlaySize: overlaySize,
                columns: columns,
                ticketSize: size,
                signHeight: signHeight,
                plateHeight: plateHeight
            )
            let localRight = screenMaxX > 1
                ? screenMaxX - overlayFrame.minX
                : overlaySize.width + 62
            let destinationCenterX = localRight + HubLandscapeDepartTimeline.flyEdge + size.width / 2
            let source = localized(departure.source, overlayFrame: overlayFrame)
            let localBoard = CGRect(
                x: boardFrame.minX - overlayFrame.minX,
                y: boardFrame.minY - overlayFrame.minY,
                width: boardFrame.width,
                height: boardFrame.height
            )
            TimelineView(.animation) { context in
                let elapsed = context.date.timeIntervalSince(departure.startedAt)
                ZStack(alignment: .topLeading) {
                    if let pose = HubLandscapeDepartTimeline.flightPose(
                        elapsed: elapsed,
                        source: source,
                        restCenter: placement.ticketCenter,
                        boardFrame: localBoard,
                        destinationCenterX: destinationCenterX
                    ) {
                        MarsTicketView(content: MarsTicketContent(ticket: ticket), density: .hub)
                            .equatable()
                            .frame(width: size.width, height: size.height)
                            .matchedTransitionSource(id: ticket.id, in: zoomNamespace)
                            .shadow(color: .black.opacity(0.28), radius: 16, y: 8)
                            .scaleEffect(pose.scale)
                            .rotation3DEffect(
                                .degrees(pose.tiltDegrees),
                                axis: (x: 1, y: 0, z: 0),
                                anchor: .center,
                                perspective: 0.65
                            )
                            .opacity(pose.opacity)
                            .position(pose.center)
                    }
                    if isDepartSignSource(source),
                       let sign = HubLandscapeDepartTimeline.signPose(
                        elapsed: elapsed,
                        source: source
                       ) {
                        HubDepartLEDSign(
                            canBoard: canBoard,
                            ticketWidth: placement.signFrame.width,
                            ticketHeight: size.height
                        )
                        .position(
                            x: placement.signFrame.midX + sign.offsetX,
                            y: placement.signFrame.midY
                        )
                        .opacity(sign.opacity)
                    }
                }
                .frame(width: overlaySize.width, height: overlaySize.height, alignment: .topLeading)
            }
            .background {
                Color.clear
                    .ignoresSafeArea()
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.frame(in: .named(HubTicketCanvas.spaceName)).maxX
                    } action: { maxX in
                        if abs(screenMaxX - maxX) > 0.5 {
                            screenMaxX = maxX
                        }
                    }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func isDepartSignSource(_ source: HubLandscapeDeparture.Source) -> Bool {
        if case .held = source { return false }
        return true
    }

    /// 積んだ切符の中心はキャンバス座標。描く層の局所座標に直す。
    private func localized(
        _ source: HubLandscapeDeparture.Source,
        overlayFrame: CGRect
    ) -> HubLandscapeDeparture.Source {
        switch source {
        case .deck(let center, let tilt):
            return .deck(
                center: CGPoint(
                    x: center.x - overlayFrame.minX,
                    y: center.y - overlayFrame.minY
                ),
                tiltDegrees: tilt
            )
        case .held, .board:
            return source
        }
    }
}
