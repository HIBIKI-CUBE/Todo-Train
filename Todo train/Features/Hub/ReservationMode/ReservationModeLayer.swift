//
//  ReservationModeLayer.swift
//  Todo train
//

import os
import QuartzCore
import SwiftUI
import TodoTrainTicketUI
import UIKit

/// 予約モードの横一列・持ち上げ・吸い込み・排出口の物理状態を持つモデル。
/// 横持ちは画面の座標を入れ替えて渡す。送りの軸は画面の y、持ち上げの軸は画面の x（負が左の投入口）。
/// 点 (x, y) は (y, x)、サイズ (w, h) は (h, w)、矩形 (x, y, w, h) は (y, x, h, w)。
/// centerX は中央の切符の y、flowCenterY は中央の切符の x、slitCenterY はスリット中心の x、slitBottomY はスリットの右の縁の x。liftOffsetY と offsetY は画面の x（左が負）。
@MainActor
@Observable
final class ReservationFlowModel {
    struct SwallowingTicket {
        let ticket: Ticket
        let index: Int
        var offsetY: CGFloat
    }

    var flowTickets: [Ticket] = []
    var carouselPosition: CGFloat = 0
    var liftOffsetY: CGFloat = 0
    var isLifting: Bool = false
    var liftingTicketID: UUID?
    var swallowingTicket: SwallowingTicket?
    var pendingBoardRevealIDs: Set<UUID> = []
    var ejectingTicketID: UUID?
    var ejectingOffsetY: CGFloat = 0
    var showsFullNotice: Bool = false

    @ObservationIgnored private var dragDirection: ReservationGestureRules.DragDirection = .undecided
    @ObservationIgnored private var dragStartPoint: CGPoint = .zero
    @ObservationIgnored private var dragStartCarouselPosition: CGFloat = 0
    @ObservationIgnored private var didNotifyFullThisDrag = false
    @ObservationIgnored private var velocityTracker = ReservationVelocityTracker()

    @ObservationIgnored private var horizontalSpring: HorizontalSpring?
    @ObservationIgnored private var liftReturnSpring: LiftReturnSpring?
    @ObservationIgnored private var swallowClock: CFTimeInterval?
    @ObservationIgnored private var ejectSpring: EjectSpring?

    @ObservationIgnored private var displayLink: CADisplayLink?
    @ObservationIgnored private var displayLinkProxy: DisplayLinkProxy?
    @ObservationIgnored private var fullNoticeTask: Task<Void, Never>?

    @ObservationIgnored private var latestSlitCenterY: CGFloat = 0
    @ObservationIgnored private var latestFlowCenterY: CGFloat = 0

    private struct HorizontalSpring {
        var from: CGFloat
        var to: CGFloat
        var velocity: CGFloat
        var startTime: CFTimeInterval
    }

    private struct LiftReturnSpring {
        var from: CGFloat
        var velocity: CGFloat
        var startTime: CFTimeInterval
    }

    private struct EjectSpring {
        var from: CGFloat
        var startTime: CFTimeInterval
    }

    init(tickets: [Ticket] = []) {
        flowTickets = tickets
    }

    deinit {
        fullNoticeTask?.cancel()
        displayLink?.invalidate()
    }

    func prepareForEntry(tickets: [Ticket]) {
        stopAllAnimations()
        fullNoticeTask?.cancel()
        showsFullNotice = false
        pendingBoardRevealIDs.removeAll()
        swallowingTicket = nil
        ejectingTicketID = nil
        ejectingOffsetY = 0
        liftingTicketID = nil
        isLifting = false
        liftOffsetY = 0
        flowTickets = tickets
        carouselPosition = 0
    }

    func syncExternalTickets(_ tickets: [Ticket]) {
        guard swallowingTicket == nil else { return }
        let currentIDs = flowTickets.map(\.id)
        let incomingIDs = tickets.map(\.id)
        guard currentIDs != incomingIDs else { return }
        flowTickets = tickets
        if flowTickets.isEmpty {
            carouselPosition = 0
        } else {
            carouselPosition = min(max(carouselPosition, 0), CGFloat(flowTickets.count - 1))
        }
    }

    func prepareForExit(latestTickets: [Ticket]) {
        stopAllAnimations()
        fullNoticeTask?.cancel()
        showsFullNotice = false
        pendingBoardRevealIDs.removeAll()
        swallowingTicket = nil
        ejectingTicketID = nil
        ejectingOffsetY = 0
        isLifting = false
        liftOffsetY = 0
        liftingTicketID = nil
        dragDirection = .undecided
        flowTickets = latestTickets
        if flowTickets.isEmpty {
            carouselPosition = 0
        } else {
            carouselPosition = min(max(carouselPosition, 0), CGFloat(flowTickets.count - 1))
        }
    }

    func updateGeometry(slitCenterY: CGFloat, flowCenterY: CGFloat) {
        latestSlitCenterY = slitCenterY
        latestFlowCenterY = flowCenterY
    }

    // MARK: - Touch Handling

    func handleTouchBegan(
        overlayPoint: CGPoint,
        timestamp: TimeInterval,
        centerX: CGFloat,
        flowCenterY: CGFloat
    ) {
        guard swallowingTicket == nil else {
            dragDirection = .ignore
            return
        }
        // 動いている列は指を置いた瞬間に止まる。
        horizontalSpring = nil
        updateDisplayLinkState()

        dragDirection = .undecided
        dragStartPoint = overlayPoint
        dragStartCarouselPosition = carouselPosition
        didNotifyFullThisDrag = false
        velocityTracker.reset()
        velocityTracker.add(point: overlayPoint, at: timestamp)
    }

    func handleTouchMoved(
        overlayPoint: CGPoint,
        timestamp: TimeInterval,
        centerX: CGFloat,
        flowCenterY: CGFloat,
        slitCenterY: CGFloat,
        slitBottomY: CGFloat,
        isFull: Bool,
        onAttemptReserve: (Ticket) -> ReserveAttemptResult
    ) {
        guard dragDirection != .ignore, swallowingTicket == nil else { return }
        velocityTracker.add(point: overlayPoint, at: timestamp)

        let translation = CGSize(
            width: overlayPoint.x - dragStartPoint.x,
            height: overlayPoint.y - dragStartPoint.y
        )

        if dragDirection == .undecided {
            let centerRect = ReservationFlowLayout.centerCardRect(
                centerX: centerX,
                centerY: flowCenterY
            )
            let decided = ReservationGestureRules.resolveDirection(
                startPoint: dragStartPoint,
                translation: translation,
                centerCardRect: centerRect
            )
            guard decided != .undecided else { return }
            dragDirection = decided
            if decided == .ignore { return }

            if decided == .lift {
                guard let centerIndex = currentCenterIndex() else {
                    dragDirection = .ignore
                    return
                }
                let ticket = flowTickets[centerIndex]
                liftReturnSpring = nil
                // 持ち上げ中は X を 0 に固定するため中央位置へ揃える。
                carouselPosition = CGFloat(centerIndex)
                liftingTicketID = ticket.id
                isLifting = true
                if ejectingTicketID == ticket.id {
                    ejectSpring = nil
                    ejectingTicketID = nil
                    ejectingOffsetY = 0
                }
            }
        }

        switch dragDirection {
        case .scroll:
            carouselPosition = ReservationGestureRules.scrollPosition(
                startPosition: dragStartCarouselPosition,
                translationX: translation.width,
                itemCount: flowTickets.count
            )

        case .lift:
            guard let centerIndex = currentCenterIndex(),
                  liftingTicketID == flowTickets[centerIndex].id
            else { return }
            let ticket = flowTickets[centerIndex]
            let restTopY = flowCenterY - ReservationFlowLayout.rotatedHeight / 2
            let slitStopOffsetY = slitBottomY - restTopY

            let nextOffsetY = ReservationGestureRules.liftOffsetY(
                translationY: translation.height,
                slitStopOffsetY: slitStopOffsetY,
                isFull: isFull
            )
            liftOffsetY = nextOffsetY

            let ticketTopY = restTopY + nextOffsetY
            let velocity = velocityTracker.velocity(at: timestamp)
            let upwardDistance = max(0, -translation.height)
            let upwardVelocity = -velocity.dy

            if isFull {
                if translation.height < slitStopOffsetY
                    || ReservationGestureRules.shouldSwallowWhileDragging(
                        ticketTopY: ticketTopY,
                        slitCenterY: slitCenterY,
                        upwardDistance: upwardDistance,
                        upwardVelocity: upwardVelocity
                    ) {
                    if !didNotifyFullThisDrag {
                        didNotifyFullThisDrag = true
                        triggerFullNotice()
                    }
                }
            } else if ReservationGestureRules.shouldSwallowWhileDragging(
                ticketTopY: ticketTopY,
                slitCenterY: slitCenterY,
                upwardDistance: upwardDistance,
                upwardVelocity: upwardVelocity
            ) {
                attemptSwallow(
                    ticket: ticket,
                    index: centerIndex,
                    slitCenterY: slitCenterY,
                    flowCenterY: flowCenterY,
                    onAttemptReserve: onAttemptReserve
                )
            }

        case .undecided, .ignore:
            break
        }
    }

    func handleTouchEnded(
        overlayPoint: CGPoint,
        timestamp: TimeInterval,
        centerX: CGFloat,
        flowCenterY: CGFloat,
        slitCenterY: CGFloat,
        isFull: Bool,
        onAttemptReserve: (Ticket) -> ReserveAttemptResult
    ) {
        let direction = dragDirection
        dragDirection = .undecided
        guard swallowingTicket == nil else { return }

        velocityTracker.add(point: overlayPoint, at: timestamp)
        let velocity = velocityTracker.velocity(at: timestamp)

        switch direction {
        case .undecided:
            if let tappedIndex = ReservationGestureRules.tappedSideIndex(
                at: overlayPoint,
                currentPosition: carouselPosition,
                itemCount: flowTickets.count,
                centerX: centerX,
                centerY: flowCenterY
            ) {
                startHorizontalSpring(to: CGFloat(tappedIndex), initialVelocity: 0)
            } else if !flowTickets.isEmpty {
                let nearest = min(max(Int(carouselPosition.rounded()), 0), flowTickets.count - 1)
                if abs(carouselPosition - CGFloat(nearest)) > 0.001 {
                    startHorizontalSpring(to: CGFloat(nearest), initialVelocity: 0)
                }
            }

        case .scroll:
            guard !flowTickets.isEmpty else { return }
            let target = ReservationGestureRules.snapTargetIndex(
                position: carouselPosition,
                velocityX: velocity.dx,
                itemCount: flowTickets.count
            )
            let indexVelocity = -velocity.dx / max(1, ReservationFlowLayout.firstStep)
            startHorizontalSpring(to: CGFloat(target), initialVelocity: indexVelocity)

        case .lift:
            let restTopY = flowCenterY - ReservationFlowLayout.rotatedHeight / 2
            let ticketTopY = restTopY + liftOffsetY
            let upwardVelocity = -velocity.dy

            if let centerIndex = currentCenterIndex(),
               liftingTicketID == flowTickets[centerIndex].id,
               ReservationGestureRules.shouldSwallowOnRelease(
                   ticketTopY: ticketTopY,
                   slitCenterY: slitCenterY,
                   upwardVelocity: upwardVelocity
               ) {
                if isFull {
                    triggerFullNotice()
                    startLiftReturnSpring(initialVelocityY: velocity.dy)
                } else {
                    attemptSwallow(
                        ticket: flowTickets[centerIndex],
                        index: centerIndex,
                        slitCenterY: slitCenterY,
                        flowCenterY: flowCenterY,
                        onAttemptReserve: onAttemptReserve
                    )
                }
            } else {
                startLiftReturnSpring(initialVelocityY: velocity.dy)
            }

        case .ignore:
            break
        }
    }

    func handleTouchCancelled(velocityY: CGFloat = 0) {
        let direction = dragDirection
        dragDirection = .undecided
        if direction == .scroll, !flowTickets.isEmpty {
            let nearest = min(max(Int(carouselPosition.rounded()), 0), flowTickets.count - 1)
            startHorizontalSpring(to: CGFloat(nearest), initialVelocity: 0)
        } else if direction == .lift, swallowingTicket == nil {
            startLiftReturnSpring(initialVelocityY: velocityY)
        }
    }

    // MARK: - Swallow & Eject

    enum ReserveAttemptResult {
        case reserved
        case full
        case failed
    }

    private func attemptSwallow(
        ticket: Ticket,
        index: Int,
        slitCenterY: CGFloat,
        flowCenterY: CGFloat,
        onAttemptReserve: (Ticket) -> ReserveAttemptResult
    ) {
        switch onAttemptReserve(ticket) {
        case .reserved:
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            pendingBoardRevealIDs.insert(ticket.id)
            swallowingTicket = SwallowingTicket(
                ticket: ticket,
                index: index,
                offsetY: liftOffsetY
            )
            dragDirection = .ignore
            isLifting = false
            liftOffsetY = 0
            liftingTicketID = nil
            liftReturnSpring = nil
            latestSlitCenterY = slitCenterY
            latestFlowCenterY = flowCenterY
            swallowClock = CACurrentMediaTime()
            ensureDisplayLinkRunning()

        case .full:
            triggerFullNotice()
            dragDirection = .ignore
            startLiftReturnSpring(initialVelocityY: 0)

        case .failed:
            dragDirection = .ignore
            startLiftReturnSpring(initialVelocityY: 0)
        }
    }

    /// 掲示板から「外す」を押した切符をスリットから下へ出し、元の順の位置で中央へ置く。
    func ejectTicketFromSlit(
        _ ticket: Ticket,
        refreshedStack: [Ticket],
        slitCenterY: CGFloat,
        flowCenterY: CGFloat
    ) {
        guard let insertedIndex = refreshedStack.firstIndex(where: { $0.id == ticket.id }) else {
            syncExternalTickets(refreshedStack)
            return
        }

        horizontalSpring = nil
        liftReturnSpring = nil
        isLifting = false
        liftOffsetY = 0
        liftingTicketID = nil

        let oldCount = flowTickets.count
        if oldCount > 0, insertedIndex <= Int(carouselPosition.rounded()) {
            carouselPosition += 1
        }
        flowTickets = refreshedStack

        let tuckedOffsetY = slitCenterY - (flowCenterY + ReservationFlowLayout.rotatedHeight / 2)
        ejectingTicketID = ticket.id
        ejectingOffsetY = tuckedOffsetY
        ejectSpring = EjectSpring(from: tuckedOffsetY, startTime: CACurrentMediaTime())
        startHorizontalSpring(to: CGFloat(insertedIndex), initialVelocity: 0)
        ensureDisplayLinkRunning()
    }

    func triggerFullNotice() {
        fullNoticeTask?.cancel()
        withAnimation(TrainTheme.Motion.soft) {
            showsFullNotice = true
        }
        fullNoticeTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Int(ReservationGestureRules.fullNoticeDurationSeconds * 1000)))
            guard !Task.isCancelled else { return }
            withAnimation(TrainTheme.Motion.soft) {
                showsFullNotice = false
            }
        }
    }

    // MARK: - Springs & DisplayLink

    private func currentCenterIndex() -> Int? {
        guard !flowTickets.isEmpty else { return nil }
        return min(max(Int(carouselPosition.rounded()), 0), flowTickets.count - 1)
    }

    private func startHorizontalSpring(to target: CGFloat, initialVelocity: CGFloat) {
        horizontalSpring = HorizontalSpring(
            from: carouselPosition,
            to: target,
            velocity: initialVelocity,
            startTime: CACurrentMediaTime()
        )
        ensureDisplayLinkRunning()
    }

    private func startLiftReturnSpring(initialVelocityY: CGFloat) {
        isLifting = false
        guard abs(liftOffsetY) > 0.25 || abs(initialVelocityY) > 1 else {
            liftOffsetY = 0
            liftingTicketID = nil
            liftReturnSpring = nil
            updateDisplayLinkState()
            return
        }
        liftReturnSpring = LiftReturnSpring(
            from: liftOffsetY,
            velocity: initialVelocityY,
            startTime: CACurrentMediaTime()
        )
        ensureDisplayLinkRunning()
    }

    private func stopAllAnimations() {
        horizontalSpring = nil
        liftReturnSpring = nil
        swallowClock = nil
        ejectSpring = nil
        displayLink?.invalidate()
        displayLink = nil
        displayLinkProxy = nil
    }

    private func ensureDisplayLinkRunning() {
        guard displayLink == nil else { return }
        let proxy = DisplayLinkProxy { [weak self] in
            self?.stepPhysics()
        }
        let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.tick))
        link.add(to: .main, forMode: .common)
        displayLinkProxy = proxy
        displayLink = link
    }

    private func updateDisplayLinkState() {
        let hasWork = horizontalSpring != nil
            || liftReturnSpring != nil
            || swallowingTicket != nil
            || ejectSpring != nil
        if !hasWork {
            displayLink?.invalidate()
            displayLink = nil
            displayLinkProxy = nil
        }
    }

    private func stepPhysics() {
        let now = CACurrentMediaTime()

        if let anim = horizontalSpring {
            let elapsed = max(0, now - anim.startTime)
            let delta = anim.to - anim.from
            let spring = ReservationMotion.horizontalSnapSpring
            let value = anim.from + CGFloat(spring.value(target: Double(delta), initialVelocity: Double(anim.velocity), time: elapsed))
            let velocity = CGFloat(spring.velocity(target: Double(delta), initialVelocity: Double(anim.velocity), time: elapsed))
            if (abs(value - anim.to) < 0.0005 && abs(velocity) < 0.005) || elapsed > 1.5 {
                carouselPosition = anim.to
                horizontalSpring = nil
            } else {
                carouselPosition = value
            }
        }

        if let anim = liftReturnSpring {
            let elapsed = max(0, now - anim.startTime)
            let delta = -anim.from
            let spring = ReservationMotion.liftReturnSpring
            let value = anim.from + CGFloat(spring.value(target: Double(delta), initialVelocity: Double(anim.velocity), time: elapsed))
            let velocity = CGFloat(spring.velocity(target: Double(delta), initialVelocity: Double(anim.velocity), time: elapsed))
            if (abs(value) < 0.25 && abs(velocity) < 1.0) || elapsed > 1.5 {
                liftOffsetY = 0
                liftingTicketID = nil
                liftReturnSpring = nil
            } else {
                liftOffsetY = value
            }
        }

        if var swallowing = swallowingTicket {
            let previous = swallowClock ?? now
            swallowClock = now
            let dt = min(max(now - previous, 0), 0.05)
            swallowing.offsetY -= ReservationGestureRules.swallowSpeed * CGFloat(dt)
            let halfHeight = ReservationFlowLayout.rotatedHeight * ReservationFlowLayout.liftScaleMultiplier / 2
            let ticketBottomY = latestFlowCenterY + swallowing.offsetY + halfHeight
            if ticketBottomY <= latestSlitCenterY {
                finishSwallow(swallowing)
            } else {
                swallowingTicket = swallowing
            }
        }

        if let anim = ejectSpring {
            let elapsed = max(0, now - anim.startTime)
            let delta = -anim.from
            let spring = ReservationMotion.horizontalSnapSpring
            let value = anim.from + CGFloat(spring.value(target: Double(delta), initialVelocity: 0, time: elapsed))
            let velocity = CGFloat(spring.velocity(target: Double(delta), initialVelocity: 0, time: elapsed))
            if (abs(value) < 0.25 && abs(velocity) < 1.0) || elapsed > 1.5 {
                ejectingOffsetY = 0
                ejectingTicketID = nil
                ejectSpring = nil
            } else {
                ejectingOffsetY = value
            }
        }

        updateDisplayLinkState()
    }

    private func finishSwallow(_ swallowing: SwallowingTicket) {
        swallowingTicket = nil
        swallowClock = nil
        let removedID = swallowing.ticket.id
        let removedIndex = flowTickets.firstIndex(where: { $0.id == removedID }) ?? swallowing.index

        withAnimation(ReservationMotion.horizontalSnap) {
            pendingBoardRevealIDs.remove(removedID)
            if removedIndex < flowTickets.count, flowTickets[removedIndex].id == removedID {
                flowTickets.remove(at: removedIndex)
            } else {
                flowTickets.removeAll { $0.id == removedID }
            }
            if flowTickets.isEmpty {
                carouselPosition = 0
            } else {
                carouselPosition = CGFloat(min(removedIndex, flowTickets.count - 1))
            }
        }
    }

    private final class DisplayLinkProxy: NSObject {
        let onTick: () -> Void
        init(onTick: @escaping () -> Void) {
            self.onTick = onTick
        }
        @objc func tick() {
            onTick()
        }
    }
}

/// 切符タブの上に重ねて描く予約モードの層。レイアウトを動かさずに掲示板・投入口・横一列を動かす。
struct ReservationModeLayer: View {
    let isReserving: Bool
    let stackTickets: [Ticket]
    let reservations: [Ticket]
    let boardFrameInCanvas: CGRect
    let ticketSlotFramesInCanvas: [UUID: CGRect]
    let deckContainerWidth: CGFloat
    let topBarTopInWindow: CGFloat
    let occupancyMarks: [TimetableOccupancyMark]
    /// 掲示板の押し棒の見た目をハブ本体とそろえる。複製では押せない。
    let canDepart: Bool
    let onToggleReserve: () -> Void
    /// 入れる位置（予約の何番目か）といっしょに渡す。
    let onReserveTicket: (Ticket, Int) -> ReservationFlowModel.ReserveAttemptResult
    let onRemoveReservation: (Ticket) -> [Ticket]
    let landscapeColumns: HubLandscapeLayout.Columns?
    let canvasOriginInGlobal: CGPoint?
    let boardFrameInGlobal: CGRect
    let deckFrameInGlobal: CGRect

    @State private var model: ReservationFlowModel
    /// 選んだ入れる位置（行のあいだの番号）。nil は末尾。入れたあとと、予約モードを出たときに末尾へ戻る。
    @State private var requestedInsert: Int?
    @State private var measuredBoardHeight: CGFloat

    init(
        isReserving: Bool,
        stackTickets: [Ticket],
        reservations: [Ticket],
        boardFrameInCanvas: CGRect,
        ticketSlotFramesInCanvas: [UUID: CGRect],
        deckContainerWidth: CGFloat,
        topBarTopInWindow: CGFloat,
        occupancyMarks: [TimetableOccupancyMark],
        canDepart: Bool = true,
        onToggleReserve: @escaping () -> Void,
        onReserveTicket: @escaping (Ticket, Int) -> ReservationFlowModel.ReserveAttemptResult,
        onRemoveReservation: @escaping (Ticket) -> [Ticket],
        landscapeColumns: HubLandscapeLayout.Columns? = nil,
        canvasOriginInGlobal: CGPoint? = nil,
        boardFrameInGlobal: CGRect = .null,
        deckFrameInGlobal: CGRect = .null
    ) {
        self.isReserving = isReserving
        self.stackTickets = stackTickets
        self.reservations = reservations
        self.boardFrameInCanvas = boardFrameInCanvas
        self.ticketSlotFramesInCanvas = ticketSlotFramesInCanvas
        self.deckContainerWidth = deckContainerWidth
        self.topBarTopInWindow = topBarTopInWindow
        self.occupancyMarks = occupancyMarks
        self.canDepart = canDepart
        self.onToggleReserve = onToggleReserve
        self.onReserveTicket = onReserveTicket
        self.onRemoveReservation = onRemoveReservation
        self.landscapeColumns = landscapeColumns
        self.canvasOriginInGlobal = canvasOriginInGlobal
        self.boardFrameInGlobal = boardFrameInGlobal
        self.deckFrameInGlobal = deckFrameInGlobal
        // 最初の 1 フレームから切符を並べる。onAppear で後から差すと、初回だけ状態の変化が描画に乗らない。
        _model = State(initialValue: ReservationFlowModel(tickets: stackTickets))
        // 掲示板の高さは本物の掲示板の枠から始める。あとから測り直して投入口の位置が動くのを避ける。
        let startHeight: CGFloat = (!boardFrameInCanvas.isNull && boardFrameInCanvas.height > 1)
            ? boardFrameInCanvas.height
            : 0
        _measuredBoardHeight = State(initialValue: startHeight)
    }

    /// 掲示板・投入口・上のバー・ヒントの出入り。`isReserving` 1 つから導く。
    private var isChromeExpanded: Bool { isReserving }
    /// 切符の回転・横一列・並びの位置。`isReserving` 1 つから導く。
    private var isFlowExpanded: Bool { isReserving }

    private var displayedReservations: [Ticket] {
        reservations.filter { !model.pendingBoardRevealIDs.contains($0.id) }
    }

    /// 印と隙間を出すか。入れるきっぷがあり、列に空きがあるときだけ。満杯なら出さない。
    private var showsInsertMarker: Bool {
        isChromeExpanded && ReservationInsertRules.showsMarker(
            reservationCount: displayedReservations.count,
            hasTicketsToInsert: !model.flowTickets.isEmpty
        )
    }

    /// 印の位置。列の本数に収めた番号。
    private var effectiveInsert: Int {
        ReservationInsertRules.effectiveIndex(
            requested: requestedInsert,
            reservationCount: displayedReservations.count
        )
    }

    /// 印の位置で予約する。
    private var reserveAtMarker: (Ticket) -> ReservationFlowModel.ReserveAttemptResult {
        { ticket in onReserveTicket(ticket, effectiveInsert) }
    }

    private func moveInsertMarker(to seam: Int) {
        // 飲み込みの途中は動かさない。入れる位置は、飲み込みが始まった時点で決まっている。
        guard model.swallowingTicket == nil else { return }
        requestedInsert = ReservationInsertRules.requested(
            forSeam: seam,
            reservationCount: displayedReservations.count
        )
    }

    private var isSlotFull: Bool {
        displayedReservations.count >= SessionManager.nextRideQueueCapacity || model.showsFullNotice
    }

    private var marsOccupancyMarks: [MarsOccupancyMark] {
        occupancyMarks.map {
            MarsOccupancyMark(
                id: $0.id,
                position: $0.position,
                span: $0.span,
                isCurrent: $0.isCurrent,
                isAdopted: $0.isAdopted
            )
        }
    }

    var body: some View {
        Group {
            if let columns = landscapeColumns {
                landscapeBody(columns: columns)
            } else {
                portraitBody
            }
        }
    }

    private var portraitBody: some View {
        GeometryReader { geo in
            let overlaySize = geo.size
            let overlayInCanvas = geo.frame(in: .named(HubTicketCanvas.spaceName))
            let overlayGlobalMinY = geo.frame(in: .global).minY
            let topBarTopY = max(0, topBarTopInWindow - overlayGlobalMinY)
            let boardStartLocal = resolvedBoardStartLocal(
                overlayInCanvas: overlayInCanvas,
                overlaySize: overlaySize,
                topBarTopY: topBarTopY
            )
            let boardTargetTopY = ReservationFlowLayout.boardTargetTopY(topBarTopY: topBarTopY)
            let boardHeight = measuredBoardHeight > 1 ? measuredBoardHeight : max(1, boardStartLocal.height)
            let boardTargetBottomY = boardTargetTopY + boardHeight
            let slotBottomY = ReservationFlowLayout.slotBottomY(boardBottomY: boardTargetBottomY)
            let slitCenterY = ReservationFlowLayout.slitCenterY(boardBottomY: boardTargetBottomY)
            let slitBottomY = ReservationFlowLayout.slitBottomY(boardBottomY: boardTargetBottomY)
            let flowCenterY = ReservationFlowLayout.flowCenterY(boardBottomY: boardTargetBottomY)
            let hintTopY = ReservationFlowLayout.hintTopY(boardBottomY: boardTargetBottomY)
            let stackWidth = deckContainerWidth > 1 ? deckContainerWidth : overlaySize.width
            let stackCardSize = TrainLayout.ticketFaceSize(containerWidth: stackWidth)

            ZStack(alignment: .topLeading) {
                topBar(width: overlaySize.width, topY: topBarTopY)

                boardAndSlot(
                    boardMinX: boardStartLocal.minX,
                    boardWidth: boardStartLocal.width,
                    boardCurrentTopY: isChromeExpanded ? boardTargetTopY : boardStartLocal.minY,
                    slitCenterY: slitCenterY,
                    flowCenterY: flowCenterY
                )

                hintBand(width: overlaySize.width, topY: hintTopY)

                ticketsCanvas(
                    overlaySize: overlaySize,
                    overlayInCanvas: overlayInCanvas,
                    stackCardSize: stackCardSize,
                    flowCenterY: flowCenterY,
                    slitCenterY: slitCenterY
                )

                if isReserving {
                    let surfaceHeight = max(0, overlaySize.height - slotBottomY)
                    ReservationTouchSurface(
                        onTouchBegan: { localPoint, time in
                            let overlayPoint = CGPoint(x: localPoint.x, y: localPoint.y + slotBottomY)
                            model.handleTouchBegan(
                                overlayPoint: overlayPoint,
                                timestamp: time,
                                centerX: overlaySize.width / 2,
                                flowCenterY: flowCenterY
                            )
                        },
                        onTouchMoved: { localPoint, time in
                            let overlayPoint = CGPoint(x: localPoint.x, y: localPoint.y + slotBottomY)
                            model.handleTouchMoved(
                                overlayPoint: overlayPoint,
                                timestamp: time,
                                centerX: overlaySize.width / 2,
                                flowCenterY: flowCenterY,
                                slitCenterY: slitCenterY,
                                slitBottomY: slitBottomY,
                                isFull: displayedReservations.count >= SessionManager.nextRideQueueCapacity,
                                onAttemptReserve: reserveAtMarker
                            )
                        },
                        onTouchEnded: { localPoint, time in
                            let overlayPoint = CGPoint(x: localPoint.x, y: localPoint.y + slotBottomY)
                            model.handleTouchEnded(
                                overlayPoint: overlayPoint,
                                timestamp: time,
                                centerX: overlaySize.width / 2,
                                flowCenterY: flowCenterY,
                                slitCenterY: slitCenterY,
                                isFull: displayedReservations.count >= SessionManager.nextRideQueueCapacity,
                                onAttemptReserve: reserveAtMarker
                            )
                        },
                        onTouchCancelled: { _, _ in
                            model.handleTouchCancelled()
                        }
                    )
                    .frame(width: overlaySize.width, height: surfaceHeight)
                    .offset(y: slotBottomY)
                }
            }
            .frame(width: overlaySize.width, height: overlaySize.height, alignment: .topLeading)
            .animation(ReservationMotion.toggle, value: isReserving)
            .onAppear {
                model.updateGeometry(slitCenterY: slitCenterY, flowCenterY: flowCenterY)
            }
            .onChange(of: slitCenterY) { _, nextSlit in
                model.updateGeometry(slitCenterY: nextSlit, flowCenterY: flowCenterY)
            }
            .onChange(of: flowCenterY) { _, nextCenter in
                model.updateGeometry(slitCenterY: slitCenterY, flowCenterY: nextCenter)
            }
            .onChange(of: isReserving) { _, reserving in
                requestedInsert = nil
                if reserving {
                    model.prepareForEntry(tickets: stackTickets)
                } else {
                    model.prepareForExit(latestTickets: stackTickets)
                }
            }
            .onChange(of: stackTickets.map(\.id)) { _, _ in
                if isReserving {
                    model.syncExternalTickets(stackTickets)
                }
            }
            .onChange(of: displayedReservations.map(\.id)) { _, _ in
                // 入れたあと、外したあと、先発が出たあとは、印を末尾へ置き直す。
                requestedInsert = nil
            }
        }
        .ignoresSafeArea()
    }

    // MARK: - Subviews

    private func topBar(width: CGFloat, topY: CGFloat) -> some View {
        ZStack {
            Text("予約")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)

            HStack {
                Text("\(displayedReservations.count)/\(SessionManager.nextRideQueueCapacity)")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .accessibilityLabel("予約 \(displayedReservations.count)本")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
        }
        .frame(width: width, height: ReservationFlowLayout.topBarHeight)
        .offset(y: topY)
        .opacity(isChromeExpanded ? 1 : 0)
        .allowsHitTesting(false)
    }

    private func boardAndSlot(
        boardMinX: CGFloat,
        boardWidth: CGFloat,
        boardCurrentTopY: CGFloat,
        slitCenterY: CGFloat,
        flowCenterY: CGFloat
    ) -> some View {
        VStack(spacing: 0) {
            HubDepartureBoard(
                reservations: displayedReservations,
                isReserving: isChromeExpanded,
                flattensBottomCorners: isChromeExpanded,
                canDepart: canDepart,
                insertPosition: showsInsertMarker ? effectiveInsert : nil,
                onMoveInsertPosition: { moveInsertMarker(to: $0) },
                onRemoveReservation: { ticket in
                    let refreshed = onRemoveReservation(ticket)
                    if isReserving {
                        model.ejectTicketFromSlit(
                            ticket,
                            refreshedStack: refreshed,
                            slitCenterY: slitCenterY,
                            flowCenterY: flowCenterY
                        )
                    }
                },
                onReserve: onToggleReserve
            )
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                if height > 1, abs(measuredBoardHeight - height) > 0.5 {
                    measuredBoardHeight = height
                }
            }
            .zIndex(1)

            ReservationSlotPlate(isFull: isSlotFull)
                .offset(y: isChromeExpanded ? 0 : -ReservationFlowLayout.slotPlateHeight)
                .frame(height: ReservationFlowLayout.slotPlateHeight)
                .clipped()
                .zIndex(0)
        }
        .frame(width: boardWidth, alignment: .top)
        .offset(x: boardMinX, y: boardCurrentTopY)
    }

    private func hintBand(width: CGFloat, topY: CGFloat) -> some View {
        ZStack {
            if model.showsFullNotice {
                Text("預かれるのは3本までです。先発が出ると空きます。")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .transition(.opacity)
            } else if !model.flowTickets.isEmpty {
                VStack(spacing: 4) {
                    Text("横に送って選ぶ ・ 上へ払うと投入口へ")
                    if showsInsertMarker {
                        Text("印は\(ReservationInsertRules.label(index: effectiveInsert, reservationCount: displayedReservations.count))")
                            .font(.system(size: 12))
                            .opacity(0.85)
                    }
                }
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .opacity(0.9)
                .multilineTextAlignment(.center)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 20)
        .frame(width: width, alignment: .top)
        .offset(y: topY)
        .opacity(isChromeExpanded ? 1 : 0)
        .allowsHitTesting(false)
    }

    private func ticketsCanvas(
        overlaySize: CGSize,
        overlayInCanvas: CGRect,
        stackCardSize: CGSize,
        flowCenterY: CGFloat,
        slitCenterY: CGFloat
    ) -> some View {
        let count = model.flowTickets.count
        let baseScale = ReservationFlowLayout.baseScale(stackCardWidth: stackCardSize.width)
        let perspective = ReservationFlowLayout.perspective(for: stackCardSize)
        let centerX = overlaySize.width / 2

        return ZStack {
            ForEach(Array(model.flowTickets.enumerated()), id: \.element.id) { index, ticket in
                let isSwallowing = model.swallowingTicket?.ticket.id == ticket.id
                let isEjecting = model.ejectingTicketID == ticket.id
                let isLifted = model.liftingTicketID == ticket.id && model.isLifting
                let isReturningLift = model.liftingTicketID == ticket.id && !model.isLifting && model.liftOffsetY != 0
                let shouldClipAtSlit = isFlowExpanded && (isSwallowing || isEjecting || isLifted || isReturningLift)

                let distance = CGFloat(index) - model.carouselPosition
                let pose = ReservationFlowLayout.cardPose(distance: distance)
                let slotCenter = stackSlotCenter(
                    for: ticket.id,
                    index: index,
                    overlayInCanvas: overlayInCanvas,
                    overlaySize: overlaySize,
                    stackCardSize: stackCardSize
                )
                let stackTilt = TicketStackLayout.tiltDegrees(index: index, count: count)

                let targetX: CGFloat = {
                    guard isFlowExpanded else { return slotCenter.x }
                    if isSwallowing || isEjecting || isLifted || isReturningLift {
                        return centerX
                    }
                    return centerX + pose.offsetX
                }()

                let targetY: CGFloat = {
                    guard isFlowExpanded else { return slotCenter.y }
                    if isSwallowing, let swallowing = model.swallowingTicket {
                        return flowCenterY + swallowing.offsetY
                    }
                    if isEjecting {
                        return flowCenterY + model.ejectingOffsetY
                    }
                    if isLifted || isReturningLift {
                        return flowCenterY + model.liftOffsetY
                    }
                    return flowCenterY
                }()

                let isElevated = isLifted || isSwallowing

                let flowScale: CGFloat = {
                    guard isFlowExpanded else { return 1 }
                    if isSwallowing || isEjecting || isLifted || isReturningLift {
                        return baseScale
                    }
                    return baseScale * pose.scaleFactor
                }()

                let yawDegrees: Double = {
                    guard isFlowExpanded else { return 0 }
                    if isSwallowing || isEjecting || isLifted || isReturningLift {
                        return 0
                    }
                    return pose.yawDegrees
                }()

                let zIndex: Double = {
                    guard isFlowExpanded else { return Double(index) }
                    if isSwallowing { return 2100 }
                    if isEjecting { return 2050 }
                    if isLifted || isReturningLift { return 2000 }
                    return pose.zIndex
                }()

                MarsTicketView(
                    content: MarsTicketContent(ticket: ticket),
                    density: .hub,
                    occupancyMarks: marsOccupancyMarks
                )
                .equatable()
                .frame(width: stackCardSize.width, height: stackCardSize.height)
                .scaleEffect(isElevated ? ReservationFlowLayout.liftScaleMultiplier : 1)
                .shadow(
                    color: .black.opacity(isElevated ? 0.28 : 0.18),
                    radius: isElevated ? 18 : 10,
                    y: isElevated ? 12 : 5
                )
                .animation(ReservationMotion.liftEmphasis, value: isElevated)
                .scaleEffect(flowScale)
                .rotationEffect(.degrees(isFlowExpanded ? -90 : 0))
                .rotation3DEffect(
                    .degrees(isFlowExpanded ? 0 : stackTilt),
                    axis: (x: 1, y: 0, z: 0),
                    anchor: .center,
                    perspective: 0.65
                )
                .rotation3DEffect(
                    .degrees(yawDegrees),
                    axis: (x: 0, y: 1, z: 0),
                    anchor: .center,
                    perspective: perspective
                )
                .position(x: targetX, y: targetY)
                .frame(width: overlaySize.width, height: overlaySize.height, alignment: .topLeading)
                .mask(alignment: .top) {
                    Rectangle()
                        .frame(
                            width: overlaySize.width * 3,
                            height: overlaySize.height * 2
                        )
                        .offset(y: shouldClipAtSlit ? max(0, slitCenterY) : -overlaySize.height)
                        .transaction { $0.animation = nil }
                }
                .zIndex(zIndex)
            }
        }
        .frame(width: overlaySize.width, height: overlaySize.height)
        .allowsHitTesting(false)
    }

    // MARK: - Coordinate Conversion

    private func resolvedBoardStartLocal(
        overlayInCanvas: CGRect,
        overlaySize: CGSize,
        topBarTopY: CGFloat
    ) -> CGRect {
        if !boardFrameInCanvas.isNull, boardFrameInCanvas.width > 1, boardFrameInCanvas.height > 1 {
            return CGRect(
                x: boardFrameInCanvas.minX - overlayInCanvas.minX,
                y: boardFrameInCanvas.minY - overlayInCanvas.minY,
                width: boardFrameInCanvas.width,
                height: boardFrameInCanvas.height
            )
        }
        return CGRect(
            x: TrainTheme.Space.md,
            y: ReservationFlowLayout.boardTargetTopY(topBarTopY: topBarTopY) + 120,
            width: max(1, overlaySize.width - TrainTheme.Space.md * 2),
            height: 176
        )
    }

    private func stackSlotCenter(
        for ticketID: UUID,
        index: Int,
        overlayInCanvas: CGRect,
        overlaySize: CGSize,
        stackCardSize: CGSize
    ) -> CGPoint {
        if let rect = ticketSlotFramesInCanvas[ticketID], !rect.isNull, rect.width > 1 {
            return CGPoint(
                x: rect.midX - overlayInCanvas.minX,
                y: rect.midY - overlayInCanvas.minY
            )
        }
        return CGPoint(
            x: overlaySize.width / 2,
            y: overlaySize.height - stackCardSize.height / 2 + CGFloat(index) * MarsTicketSpec.HubStack.peekStep
        )
    }
}

extension ReservationModeLayer {
    private func landscapeBody(columns: HubLandscapeLayout.Columns) -> some View {
        GeometryReader { geo in
            let overlaySize = geo.size
            let overlayInCanvas: CGRect = {
                if let origin = canvasOriginInGlobal {
                    return ReservationFlowLayout.Landscape.overlayInCanvas(
                        overlayInGlobal: geo.frame(in: .global),
                        canvasOriginInGlobal: origin
                    )
                }
                return geo.frame(in: .named(HubTicketCanvas.spaceName))
            }()
            let boardStart: CGRect = {
                let noFrameFallback = CGRect(
                    x: (columns.left - (columns.boardWidth + HubLandscapeLayout.boardLeading)) / 2
                        + HubLandscapeLayout.boardLeading - overlayInCanvas.minX,
                    y: TrainTheme.Space.sm - overlayInCanvas.minY,
                    width: columns.boardWidth,
                    height: HubDepartureBoard.Layout.boardHeight
                )
                if !boardFrameInGlobal.isNull, boardFrameInGlobal.width > 1, boardFrameInGlobal.height > 1 {
                    let measured = ReservationFlowLayout.Landscape.boardLocalRect(
                        boardInGlobal: boardFrameInGlobal,
                        overlayInGlobal: geo.frame(in: .global)
                    )
                    if ReservationFlowLayout.Landscape.isBoardGroupVisible(
                        board: measured,
                        overlayWidth: overlaySize.width
                    ) {
                        return measured
                    }
                }
                return noFrameFallback
            }()
            let boardHeight = measuredBoardHeight > 1 ? measuredBoardHeight : max(1, boardStart.height)
            let boardTopY = isChromeExpanded
                ? ReservationFlowLayout.Landscape.centeredBoardTop(
                    overlayHeight: overlaySize.height,
                    boardHeight: boardHeight
                )
                : boardStart.minY
            let boardTrailingX = boardStart.maxX
            let slitCenterX = ReservationFlowLayout.Landscape.slitCenterX(boardTrailingX: boardTrailingX)
            let slitTrailingX = ReservationFlowLayout.Landscape.slitTrailingX(boardTrailingX: boardTrailingX)
            let slotTrailingX = ReservationFlowLayout.Landscape.slotTrailingX(boardTrailingX: boardTrailingX)
            let flowCenter = CGPoint(
                x: ReservationFlowLayout.Landscape.flowCenterLocalX(
                    columnsLeft: columns.left,
                    columnsRight: columns.right,
                    overlayInCanvas: overlayInCanvas
                ),
                y: boardTopY + boardHeight / 2
            )
            let stackWidth = columns.right
            let stackCardSize = TrainLayout.ticketFaceSize(containerWidth: stackWidth)
            let hintTopY = ReservationFlowLayout.Landscape.hintTopY(
                boardBottomY: boardTopY + boardHeight
            )

            ZStack(alignment: .topLeading) {
                landscapeBoardAndSlot(
                    boardStart: boardStart,
                    boardTopY: boardTopY,
                    boardHeight: boardHeight,
                    slitCenterX: slitCenterX,
                    flowCenterX: flowCenter.x
                )

                landscapeHintBand(boardStart: boardStart, hintTopY: hintTopY)

                landscapeTicketsCanvas(
                    columns: columns,
                    overlaySize: overlaySize,
                    overlayInCanvas: overlayInCanvas,
                    overlayInGlobal: geo.frame(in: .global),
                    stackCardSize: stackCardSize,
                    flowCenter: flowCenter,
                    slitCenterX: slitCenterX
                )

                if isReserving {
                    ReservationTouchSurface(
                        onTouchBegan: { localPoint, time in
                            let overlayPoint = ReservationFlowLayout.Landscape.canonical(
                                CGPoint(x: localPoint.x + slotTrailingX, y: localPoint.y)
                            )
                            model.handleTouchBegan(
                                overlayPoint: overlayPoint,
                                timestamp: time,
                                centerX: flowCenter.y,
                                flowCenterY: flowCenter.x
                            )
                        },
                        onTouchMoved: { localPoint, time in
                            let overlayPoint = ReservationFlowLayout.Landscape.canonical(
                                CGPoint(x: localPoint.x + slotTrailingX, y: localPoint.y)
                            )
                            model.handleTouchMoved(
                                overlayPoint: overlayPoint,
                                timestamp: time,
                                centerX: flowCenter.y,
                                flowCenterY: flowCenter.x,
                                slitCenterY: slitCenterX,
                                slitBottomY: slitTrailingX,
                                isFull: displayedReservations.count >= SessionManager.nextRideQueueCapacity,
                                onAttemptReserve: reserveAtMarker
                            )
                        },
                        onTouchEnded: { localPoint, time in
                            let overlayPoint = ReservationFlowLayout.Landscape.canonical(
                                CGPoint(x: localPoint.x + slotTrailingX, y: localPoint.y)
                            )
                            model.handleTouchEnded(
                                overlayPoint: overlayPoint,
                                timestamp: time,
                                centerX: flowCenter.y,
                                flowCenterY: flowCenter.x,
                                slitCenterY: slitCenterX,
                                isFull: displayedReservations.count >= SessionManager.nextRideQueueCapacity,
                                onAttemptReserve: reserveAtMarker
                            )
                        },
                        onTouchCancelled: { _, _ in
                            model.handleTouchCancelled()
                        }
                    )
                    .frame(width: max(0, overlaySize.width - slotTrailingX), height: overlaySize.height)
                    .offset(x: slotTrailingX)
                }
            }
            #if DEBUG
            .overlay(alignment: .bottomLeading) {
                Text("""
                boardFrameInCanvas \(String(describing: boardFrameInCanvas))
                boardStart \(String(describing: boardStart))
                overlayInCanvas \(String(describing: overlayInCanvas))
                canvasOriginInGlobal \(String(describing: canvasOriginInGlobal))
                slotTrailingX \(slotTrailingX)
                boardFrameInGlobal \(String(describing: boardFrameInGlobal))
                overlayInGlobal \(String(describing: geo.frame(in: .global)))
                deckFrameInGlobal \(String(describing: deckFrameInGlobal))
                stackWidth \(stackWidth)
                startCenter0 \(String(describing: ReservationFlowLayout.Landscape.stackSlotCenterLocal(index: 0, deckInGlobal: deckFrameInGlobal, overlayInGlobal: geo.frame(in: .global), columnsRight: columns.right, flowCenterX: flowCenter.x, faceHeight: stackCardSize.height, peekStep: MarsTicketSpec.HubStack.peekStep)))
                """)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(.white)
                .padding(4)
                .background(Color.black.opacity(0.6))
                .padding(.leading, 80)
                .allowsHitTesting(false)
            }
            #endif
            .frame(width: overlaySize.width, height: overlaySize.height, alignment: .topLeading)
            .animation(ReservationMotion.toggle, value: isReserving)
            .onAppear {
                #if DEBUG
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "TodoTrain", category: "ReservationLandscape")
                    .info("boardFrameInCanvas=\(String(describing: boardFrameInCanvas), privacy: .public) boardStart=\(String(describing: boardStart), privacy: .public) boardTopY=\(boardTopY, privacy: .public) boardHeight=\(boardHeight, privacy: .public) overlayInCanvas=\(String(describing: overlayInCanvas), privacy: .public) overlaySize=\(String(describing: overlaySize), privacy: .public) overlayGlobal=\(String(describing: geo.frame(in: .global)), privacy: .public) canvasOriginInGlobal=\(String(describing: canvasOriginInGlobal), privacy: .public) flowCenter=\(String(describing: flowCenter), privacy: .public) isReserving=\(isReserving, privacy: .public) boardFrameInGlobal=\(String(describing: boardFrameInGlobal), privacy: .public) overlayInGlobal=\(String(describing: geo.frame(in: .global)), privacy: .public) deckFrameInGlobal=\(String(describing: deckFrameInGlobal), privacy: .public) stackWidth=\(stackWidth, privacy: .public) startCenter0=\(String(describing: ReservationFlowLayout.Landscape.stackSlotCenterLocal(index: 0, deckInGlobal: deckFrameInGlobal, overlayInGlobal: geo.frame(in: .global), columnsRight: columns.right, flowCenterX: flowCenter.x, faceHeight: stackCardSize.height, peekStep: MarsTicketSpec.HubStack.peekStep)), privacy: .public)")
                #endif
                model.updateGeometry(slitCenterY: slitCenterX, flowCenterY: flowCenter.x)
            }
            .onChange(of: slitCenterX) { _, nextSlit in
                model.updateGeometry(slitCenterY: nextSlit, flowCenterY: flowCenter.x)
            }
            .onChange(of: flowCenter.x) { _, nextCenter in
                model.updateGeometry(slitCenterY: slitCenterX, flowCenterY: nextCenter)
            }
            .onChange(of: isReserving) { _, reserving in
                #if DEBUG
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "TodoTrain", category: "ReservationLandscape")
                    .info("boardFrameInCanvas=\(String(describing: boardFrameInCanvas), privacy: .public) boardStart=\(String(describing: boardStart), privacy: .public) boardTopY=\(boardTopY, privacy: .public) boardHeight=\(boardHeight, privacy: .public) overlayInCanvas=\(String(describing: overlayInCanvas), privacy: .public) overlaySize=\(String(describing: overlaySize), privacy: .public) overlayGlobal=\(String(describing: geo.frame(in: .global)), privacy: .public) canvasOriginInGlobal=\(String(describing: canvasOriginInGlobal), privacy: .public) flowCenter=\(String(describing: flowCenter), privacy: .public) isReserving=\(isReserving, privacy: .public) boardFrameInGlobal=\(String(describing: boardFrameInGlobal), privacy: .public) overlayInGlobal=\(String(describing: geo.frame(in: .global)), privacy: .public) deckFrameInGlobal=\(String(describing: deckFrameInGlobal), privacy: .public) stackWidth=\(stackWidth, privacy: .public) startCenter0=\(String(describing: ReservationFlowLayout.Landscape.stackSlotCenterLocal(index: 0, deckInGlobal: deckFrameInGlobal, overlayInGlobal: geo.frame(in: .global), columnsRight: columns.right, flowCenterX: flowCenter.x, faceHeight: stackCardSize.height, peekStep: MarsTicketSpec.HubStack.peekStep)), privacy: .public)")
                #endif
                requestedInsert = nil
                if reserving {
                    model.prepareForEntry(tickets: stackTickets)
                } else {
                    model.prepareForExit(latestTickets: stackTickets)
                }
            }
            .onChange(of: stackTickets.map(\.id)) { _, _ in
                if isReserving {
                    model.syncExternalTickets(stackTickets)
                }
            }
            .onChange(of: displayedReservations.map(\.id)) { _, _ in
                // 入れたあと、外したあと、先発が出たあとは、印を末尾へ置き直す。
                requestedInsert = nil
            }
        }
        .ignoresSafeArea()
    }

    private func landscapeBoardAndSlot(
        boardStart: CGRect,
        boardTopY: CGFloat,
        boardHeight: CGFloat,
        slitCenterX: CGFloat,
        flowCenterX: CGFloat
    ) -> some View {
        HStack(alignment: .top, spacing: 0) {
            HubDepartureBoard(
                reservations: displayedReservations,
                isReserving: isChromeExpanded,
                flattensTrailingCorners: isChromeExpanded,
                canDepart: canDepart,
                insertPosition: showsInsertMarker ? effectiveInsert : nil,
                onMoveInsertPosition: { moveInsertMarker(to: $0) },
                onRemoveReservation: { ticket in
                    let refreshed = onRemoveReservation(ticket)
                    if isReserving {
                        model.ejectTicketFromSlit(
                            ticket,
                            refreshedStack: refreshed,
                            slitCenterY: slitCenterX,
                            flowCenterY: flowCenterX
                        )
                    }
                },
                onReserve: onToggleReserve
            )
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                if height > 1, abs(measuredBoardHeight - height) > 0.5 {
                    measuredBoardHeight = height
                }
            }
            .zIndex(1)
            .frame(width: boardStart.width)

            ReservationSlotPlateSide(isFull: isSlotFull)
                .offset(x: isChromeExpanded ? 0 : -ReservationFlowLayout.Landscape.slotPlateWidth)
                .frame(width: ReservationFlowLayout.Landscape.slotPlateWidth, height: boardHeight)
                .clipped()
                .zIndex(0)
        }
        .frame(
            width: boardStart.width + ReservationFlowLayout.Landscape.slotPlateWidth,
            alignment: .leading
        )
        .offset(x: boardStart.minX, y: boardTopY)
    }

    private func landscapeHintBand(boardStart: CGRect, hintTopY: CGFloat) -> some View {
        ZStack {
            if model.showsFullNotice {
                Text("預かれるのは3本までです。先発が出ると空きます。")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .transition(.opacity)
            } else if !model.flowTickets.isEmpty {
                VStack(spacing: 4) {
                    Text("縦に送って選ぶ ・ 左へ払うと投入口へ")
                    if showsInsertMarker {
                        Text("印は\(ReservationInsertRules.label(index: effectiveInsert, reservationCount: displayedReservations.count))")
                            .font(.system(size: 12))
                            .opacity(0.85)
                    }
                }
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .opacity(0.9)
                .multilineTextAlignment(.center)
                .transition(.opacity)
            }
        }
        .frame(width: boardStart.width, alignment: .top)
        .offset(x: boardStart.minX, y: hintTopY)
        .opacity(isChromeExpanded ? 1 : 0)
        .allowsHitTesting(false)
    }

    private func landscapeTicketsCanvas(
        columns: HubLandscapeLayout.Columns,
        overlaySize: CGSize,
        overlayInCanvas: CGRect,
        overlayInGlobal: CGRect,
        stackCardSize: CGSize,
        flowCenter: CGPoint,
        slitCenterX: CGFloat
    ) -> some View {
        let count = model.flowTickets.count
        let baseScale = ReservationFlowLayout.baseScale(stackCardWidth: stackCardSize.width)
        let perspective = ReservationFlowLayout.perspective(for: stackCardSize)

        return ZStack {
            ForEach(Array(model.flowTickets.enumerated()), id: \.element.id) { index, ticket in
                let isSwallowing = model.swallowingTicket?.ticket.id == ticket.id
                let isEjecting = model.ejectingTicketID == ticket.id
                let isLifted = model.liftingTicketID == ticket.id && model.isLifting
                let isReturningLift = model.liftingTicketID == ticket.id && !model.isLifting && model.liftOffsetY != 0
                let shouldClipAtSlit = isFlowExpanded && (isSwallowing || isEjecting || isLifted || isReturningLift)

                let distance = CGFloat(index) - model.carouselPosition
                let pose = ReservationFlowLayout.Landscape.cardPose(distance: distance)
                let slotCenter: CGPoint = {
                    if let center = ReservationFlowLayout.Landscape.stackSlotCenterLocal(
                        index: index,
                        deckInGlobal: deckFrameInGlobal,
                        overlayInGlobal: overlayInGlobal,
                        columnsRight: columns.right,
                        flowCenterX: flowCenter.x,
                        faceHeight: stackCardSize.height,
                        peekStep: MarsTicketSpec.HubStack.peekStep
                    ) {
                        return center
                    }
                    let fallback = stackSlotCenter(
                        for: ticket.id,
                        index: index,
                        overlayInCanvas: overlayInCanvas,
                        overlaySize: overlaySize,
                        stackCardSize: stackCardSize
                    )
                    return CGPoint(x: flowCenter.x, y: fallback.y)
                }()
                let stackTilt = TicketStackLayout.tiltDegrees(index: index, count: count)

                let targetY: CGFloat = {
                    guard isFlowExpanded else { return slotCenter.y }
                    if isSwallowing || isEjecting || isLifted || isReturningLift {
                        return flowCenter.y
                    }
                    return flowCenter.y + pose.offsetY
                }()

                let targetX: CGFloat = {
                    guard isFlowExpanded else { return slotCenter.x }
                    if isSwallowing, let swallowing = model.swallowingTicket {
                        return flowCenter.x + swallowing.offsetY
                    }
                    if isEjecting {
                        return flowCenter.x + model.ejectingOffsetY
                    }
                    if isLifted || isReturningLift {
                        return flowCenter.x + model.liftOffsetY
                    }
                    return flowCenter.x
                }()

                let isElevated = isLifted || isSwallowing

                let flowScale: CGFloat = {
                    guard isFlowExpanded else { return 1 }
                    if isSwallowing || isEjecting || isLifted || isReturningLift {
                        return baseScale
                    }
                    return baseScale * pose.scaleFactor
                }()

                let tilt: Double = {
                    guard isFlowExpanded else { return 0 }
                    if isSwallowing || isEjecting || isLifted || isReturningLift {
                        return 0
                    }
                    return pose.tiltDegrees
                }()

                let zIndex: Double = {
                    guard isFlowExpanded else { return Double(index) }
                    if isSwallowing { return 2100 }
                    if isEjecting { return 2050 }
                    if isLifted || isReturningLift { return 2000 }
                    return pose.zIndex
                }()

                MarsTicketView(
                    content: MarsTicketContent(ticket: ticket),
                    density: .hub,
                    occupancyMarks: marsOccupancyMarks
                )
                .equatable()
                .frame(width: stackCardSize.width, height: stackCardSize.height)
                .scaleEffect(isElevated ? ReservationFlowLayout.liftScaleMultiplier : 1)
                .shadow(
                    color: .black.opacity(isElevated ? 0.28 : 0.18),
                    radius: isElevated ? 18 : 10,
                    y: isElevated ? 12 : 5
                )
                .animation(ReservationMotion.liftEmphasis, value: isElevated)
                .scaleEffect(flowScale)
                .rotation3DEffect(
                    .degrees(isFlowExpanded ? 0 : stackTilt),
                    axis: (x: 1, y: 0, z: 0),
                    anchor: .center,
                    perspective: 0.65
                )
                .rotation3DEffect(
                    .degrees(tilt),
                    axis: (x: 1, y: 0, z: 0),
                    anchor: .center,
                    perspective: perspective
                )
                .position(x: targetX, y: targetY)
                .frame(width: overlaySize.width, height: overlaySize.height, alignment: .topLeading)
                .mask(alignment: .leading) {
                    Rectangle()
                        .frame(
                            width: overlaySize.width * 2,
                            height: overlaySize.height * 3
                        )
                        .offset(x: shouldClipAtSlit ? max(0, slitCenterX) : -overlaySize.width)
                        .transaction { $0.animation = nil }
                }
                .zIndex(zIndex)
            }
        }
        .frame(width: overlaySize.width, height: overlaySize.height)
        .allowsHitTesting(false)
    }
}
