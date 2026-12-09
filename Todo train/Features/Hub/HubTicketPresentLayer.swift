//
//  HubTicketPresentLayer.swift
//  Todo train
//

import SwiftUI
import SwiftData

/// Cover card cloned onto the present overlay so a returning ticket tucks under Wallet peeks.
struct HubPresentCover: Identifiable {
    let ticket: Ticket
    let tilt: Double
    let slotLocal: CGRect
    var id: UUID { ticket.id }
}

/// Centered ticket + LED + 予定/予測案内板. Tilt/shadow start as the deck card so the hero does not pop.
struct HubTicketPresentLayer: View {
    let ticket: Ticket
    let size: CGSize
    let overlaySize: CGSize
    /// Wide landscape columns. Nil keeps the ticket, sign, and plate on the portrait center line.
    var landscape: HubLandscapeLayout.Columns? = nil
    let slotLocal: CGRect
    let sourceTilt: Double
    var isPuttingBack: Bool
    var covers: [HubPresentCover]
    let canBoard: Bool
    let disabledReason: String?
    var zoomNamespace: Namespace.ID
    let onDismiss: () -> Void
    var onHoldDragEnded: (DragGesture.Value) -> TicketStackLayout.HoldRelease
    let onOpenDetail: () -> Void
    let onBoard: () -> Void
    let onDelete: () -> Void
    /// Hub の長押しメニュー。到着の発車層では投げと案内板だけにする。
    var showsEditingMenu: Bool = true
    /// 横持ち 2 カラムの発車中。既定の偽では今と同じ出力。
    var isLandscapeDeparting: Bool = false

    @Environment(SessionManager.self) private var sessionManager
    @State private var settled = false
    @State private var pose: CGSize?
    @State private var occupancyMarks: [TimetableOccupancyMark] = []

    private var looksSettled: Bool {
        settled && !isPuttingBack
    }

    /// Peek covers stay in the overlay while the hero is in the stack's z-order.
    /// Hidden once seated so they do not clip the centered ticket. Instant; no fade.
    private var coverOpacity: Double {
        if looksSettled { return 0 }
        if isPuttingBack { return 1 }
        return MarsTicketSpec.HubStack.focusPeerOpacity
    }

    private var overlayCenter: CGPoint {
        CGPoint(x: overlaySize.width / 2, y: overlaySize.height / 2)
    }

    /// Portrait rest is the overlay center. Landscape rest is the right column's center.
    private var restCenter: CGPoint {
        landscapePlacement?.ticketCenter ?? overlayCenter
    }

    /// The ticket and covers are still framed on the overlay center, then shifted to `restCenter`.
    private var restShift: CGSize {
        CGSize(
            width: restCenter.x - overlayCenter.x,
            height: restCenter.y - overlayCenter.y
        )
    }

    private var landscapePlacement: HubLandscapeLayout.PresentPlacement? {
        guard let landscape else { return nil }
        return HubLandscapeLayout.presentPlacement(
            overlaySize: overlaySize,
            columns: landscape,
            ticketSize: size,
            signHeight: signHeight,
            plateHeight: plateHeight
        )
    }

    private var slotPose: CGSize {
        CGSize(
            width: slotLocal.midX - restCenter.x,
            height: slotLocal.midY - restCenter.y
        )
    }

    /// One vector for select, drag, and put-back. Nil before launch = still in the slot.
    private var displayedPose: CGSize {
        if isPuttingBack { return slotPose }
        return pose ?? slotPose
    }

    private var signHeight: CGFloat {
        size.height * MarsTicketSpec.HubStack.departSignHeightRatio
    }

    private var plateHeight: CGFloat {
        MarsTicketSpec.HubStack.timetablePlateHeight(ticketHeight: size.height)
    }

    private var showsBoardingForecastPlate: Bool {
        TrainLayout.shouldShowTimetablePlate(
            overlayHeight: overlaySize.height,
            ticketHeight: size.height,
            plateHeight: plateHeight
        )
    }

    var body: some View {
        ZStack {
            Color.black.opacity(
                looksSettled && !isLandscapeDeparting ? MarsTicketSpec.HubStack.focusDimOpacity : 0
            )
                .ignoresSafeArea()
                .animation(.easeInOut(duration: HubLandscapeDepartTimeline.dimFadeDuration), value: isLandscapeDeparting)
                .contentShape(Rectangle())
                .onTapGesture(perform: onDismiss)
                .allowsHitTesting(!isPuttingBack && !isLandscapeDeparting)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("選択をやめる")

            if !isLandscapeDeparting {
                flyingTicket(occupancyMarks: occupancyMarks)
            }

            ForEach(covers) { cover in
                coverClone(cover, occupancyMarks: occupancyMarks)
            }

            if let placement = landscapePlacement {
                HubDepartLEDSign(
                    canBoard: canBoard,
                    ticketWidth: placement.signFrame.width,
                    ticketHeight: size.height
                )
                .position(x: placement.signFrame.midX, y: placement.signFrame.midY)
                .landscapeReveal(settled: looksSettled)
                .allowsHitTesting(false)

                if let plateFrame = placement.plateFrame {
                    HubBoardingForecastPlate(
                        ticket: ticket,
                        ticketWidth: plateFrame.width,
                        plateHeight: plateHeight,
                        playReveal: looksSettled
                    )
                    .id(ticket.id)
                    .position(x: plateFrame.midX, y: plateFrame.midY)
                    .landscapeReveal(settled: looksSettled && !isLandscapeDeparting)
                    .allowsHitTesting(looksSettled && !isLandscapeDeparting)
                }
            } else {
                HubDepartLEDSign(
                    canBoard: canBoard,
                    ticketWidth: size.width,
                    ticketHeight: size.height
                )
                .offset(
                    y: -(size.height / 2 + MarsTicketSpec.HubStack.departSignGap + signHeight / 2)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .opacity(looksSettled ? 1 : 0)
                .allowsHitTesting(false)

                if showsBoardingForecastPlate {
                    HubBoardingForecastPlate(
                        ticket: ticket,
                        ticketWidth: size.width,
                        plateHeight: plateHeight,
                        playReveal: looksSettled
                    )
                    .id(ticket.id)
                    .offset(
                        y: size.height / 2 + MarsTicketSpec.HubStack.departSignGap + plateHeight / 2
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .opacity(looksSettled ? 1 : 0)
                    .allowsHitTesting(looksSettled)
                }
            }
        }
        .onAppear {
            var parked = Transaction()
            parked.animation = nil
            withTransaction(parked) {
                pose = slotPose
            }
            withAnimation(MarsTicketSpec.HubStack.focus) {
                pose = .zero
                settled = true
            }
        }
        .onChange(of: overlaySize) { _, _ in
            if looksSettled {
                pose = .zero
            }
        }
        .task {
            refreshOccupancyMarks()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled else { return }
                refreshOccupancyMarks()
            }
        }
    }

    private func refreshOccupancyMarks() {
        let now = Date()
        occupancyMarks = TimetableFit.occupancyMarks(
            fit: sessionManager.timetableFit(at: now),
            now: now
        )
    }

    private func flyingTicket(occupancyMarks: [TimetableOccupancyMark]) -> some View {
        HubMarsTicketCard(
            ticket: ticket,
            isLifted: looksSettled,
            isHeldVisually: looksSettled,
            canBoard: canBoard,
            disabledReason: disabledReason,
            restOffset: .zero,
            followsFinger: false,
            occupancyMarks: occupancyMarks,
            onSelect: {},
            onDismissLift: onDismiss,
            onHoldDragEnded: onHoldDragEnded
        )
        .frame(width: size.width, height: size.height)
        .rotation3DEffect(
            .degrees(looksSettled ? 0 : sourceTilt),
            axis: (x: 1, y: 0, z: 0),
            anchor: .center,
            perspective: 0.65
        )
        .matchedTransitionSource(id: ticket.id, in: zoomNamespace)
        .allowsHitTesting(looksSettled)
        .modifier(
            PresentEditingMenu(
                enabled: showsEditingMenu,
                canBoard: canBoard,
                onOpenDetail: onOpenDetail,
                onBoard: onBoard,
                onDelete: onDelete
            )
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .offset(
            x: displayedPose.width + restShift.width,
            y: displayedPose.height + restShift.height
        )
        .gesture(looksSettled ? holdDrag : nil)
    }

    @ViewBuilder
    private func coverClone(
        _ cover: HubPresentCover,
        occupancyMarks: [TimetableOccupancyMark]
    ) -> some View {
        let coverWidth = size.width
        let coverHeight = size.height
        HubMarsTicketCard(
            ticket: cover.ticket,
            isLifted: false,
            isHeldVisually: false,
            canBoard: canBoard,
            disabledReason: disabledReason,
            restOffset: .zero,
            followsFinger: false,
            occupancyMarks: occupancyMarks,
            onSelect: {},
            onDismissLift: {}
        )
        .frame(width: coverWidth, height: coverHeight)
        .rotation3DEffect(
            .degrees(cover.tilt),
            axis: (x: 1, y: 0, z: 0),
            anchor: .center,
            perspective: 0.65
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .offset(
            x: cover.slotLocal.midX - restCenter.x + restShift.width,
            y: cover.slotLocal.midY - restCenter.y + restShift.height
        )
        .opacity(coverOpacity)
        .transaction { $0.animation = nil }
    }

    private var holdDrag: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                var transaction = Transaction()
                transaction.animation = nil
                withTransaction(transaction) {
                    pose = TicketStackLayout.holdOffset(
                        rest: .zero,
                        translation: value.translation
                    )
                }
            }
            .onEnded { value in
                let action = onHoldDragEnded(value)
                if action == .board {
                    var transaction = Transaction()
                    transaction.animation = nil
                    withTransaction(transaction) {
                        pose = TicketStackLayout.holdOffset(
                            rest: .zero,
                            translation: value.translation
                        )
                    }
                }
            }
    }
}

private extension View {
    /// Sign and plate slide in from the left after the ticket settles, and leave on the same curves.
    func landscapeReveal(settled: Bool) -> some View {
        opacity(settled ? 1 : 0)
            .animation(
                settled
                    ? .easeOut(duration: 0.2).delay(0.06)
                    : .easeInOut(duration: 0.18),
                value: settled
            )
            .offset(x: settled ? 0 : -14)
            .animation(
                settled
                    ? .timingCurve(0.2, 0.9, 0.3, 1, duration: 0.22).delay(0.06)
                    : .timingCurve(0.4, 0, 0.6, 1, duration: 0.2),
                value: settled
            )
    }
}

private struct PresentEditingMenu: ViewModifier {
    var enabled: Bool
    var canBoard: Bool
    var onOpenDetail: () -> Void
    var onBoard: () -> Void
    var onDelete: () -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.contextMenu {
                Button("詳細", action: onOpenDetail)
                if canBoard {
                    Button("発車", action: onBoard)
                }
                Button("削除", role: .destructive, action: onDelete)
            }
        } else {
            content
        }
    }
}
