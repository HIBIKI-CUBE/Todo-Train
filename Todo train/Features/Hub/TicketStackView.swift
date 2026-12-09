//
//  TicketStackView.swift
//  Todo train
//
//  Wallet peek deck: full Mars faces stacked (front = bottom = fully visible).
//  Width comes from TicketDeckLayout's proposal this pass — never cached @State.
//  Selection presentation lives on Hub's overlay, not in this stack.
//

import SwiftUI
import SwiftData
import UIKit

enum HubTicketCanvas {
    static let spaceName = "hubTicketCanvas"
}

struct TicketStackView: View {
    let tickets: [Ticket]
    let canBoard: Bool
    let boardDisabledReason: String?
    @Binding var focusedTicketID: UUID?
    /// Real card stays in layout but invisible while the issue overlay is the traveling identity.
    var hiddenTicketID: UUID? = nil
    var isPuttingBack: Bool = false
    var onFocusTicket: (UUID) -> Void
    var onDismissFocus: () -> Void
    let onBoard: (Ticket) -> Void
    let onOpenDetail: (Ticket) -> Void
    let onDelete: (Ticket) -> Void
    var zoomNamespace: Namespace.ID? = nil
    /// 横持ち発車で脇をはけさせる切符。nil のときは今と同じ出力。
    var landscapeDepartID: UUID? = nil
    /// 右スワイプの発車。2 つ目はスワイプ量。nil のときは `onBoard`。
    var onBoardSwiped: ((Ticket, CGFloat) -> Void)? = nil

    @Environment(SessionManager.self) private var sessionManager
    @State private var occupancyMarks: [TimetableOccupancyMark] = []

    private var orderedIDs: [UUID] {
        tickets.map(\.id)
    }

    var body: some View {
        deck(occupancyMarks: occupancyMarks)
            .onChange(of: orderedIDs) { _, ids in
                if let focusedTicketID, !ids.contains(focusedTicketID) {
                    self.focusedTicketID = nil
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

    private func deck(occupancyMarks: [TimetableOccupancyMark]) -> some View {
        let visibleTickets = tickets
        let anyFocused = focusedTicketID != nil
        let dimPeers = anyFocused && !isPuttingBack

        return TicketDeckLayout() {
            ForEach(Array(visibleTickets.enumerated()), id: \.element.id) { index, ticket in
                let isHidden = ticket.id == hiddenTicketID
                let isFocused = ticket.id == focusedTicketID
                let peerFocused = dimPeers && !isFocused && !isHidden
                let tilt = TicketStackLayout.tiltDegrees(index: index, count: visibleTickets.count)

                ticketCard(
                    ticket: ticket,
                    isHidden: isHidden,
                    isFocused: isFocused,
                    peerFocused: peerFocused,
                    blockPeerHits: anyFocused,
                    tilt: tilt,
                    occupancyMarks: occupancyMarks,
                    landscapeDepartID: landscapeDepartID
                )
            }
        }
        .background {
            GeometryReader { geo in
                Color.clear
                    .preference(
                        key: TicketDeckFrameKey.self,
                        value: geo.frame(in: .named(HubTicketCanvas.spaceName))
                    )
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private func ticketCard(
        ticket: Ticket,
        isHidden: Bool,
        isFocused: Bool,
        peerFocused: Bool,
        blockPeerHits: Bool,
        tilt: Double,
        occupancyMarks: [TimetableOccupancyMark],
        landscapeDepartID: UUID?
    ) -> some View {
        let sideLeaving = landscapeDepartID != nil && ticket.id != landscapeDepartID
        let sideOrder = sideLeaveOrder(of: ticket.id)
        HubMarsTicketCard(
            ticket: ticket,
            isLifted: false,
            canBoard: canBoard,
            disabledReason: boardDisabledReason,
            restOffset: .zero,
            allowsDeckSwipe: !isHidden && !isFocused && !blockPeerHits,
            occupancyMarks: occupancyMarks,
            onSelect: { onFocusTicket(ticket.id) },
            onDismissLift: onDismissFocus,
            onDeckSwipeEnded: { action, translationX in
                switch action {
                case .board:
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    if let onBoardSwiped {
                        onBoardSwiped(ticket, translationX)
                    } else {
                        onBoard(ticket)
                    }
                case .delete:
                    onDelete(ticket)
                case .snap:
                    break
                }
            }
        )
        .rotation3DEffect(
            .degrees(tilt),
            axis: (x: 1, y: 0, z: 0),
            anchor: .center,
            perspective: 0.65
        )
        .offset(x: sideLeaving ? HubLandscapeDepartTimeline.sideLeaveShift : 0)
        .opacity(
            sideLeaving
                ? 0
                : (isHidden || isFocused ? 0 : (peerFocused ? MarsTicketSpec.HubStack.focusPeerOpacity : 1))
        )
        .animation(
            .easeIn(duration: HubLandscapeDepartTimeline.sideLeaveDuration)
                .delay(sideLeaving ? Double(sideOrder) * HubLandscapeDepartTimeline.sideLeaveStagger : 0),
            value: landscapeDepartID
        )
        .allowsHitTesting(!isHidden && !isFocused && !blockPeerHits)
        .accessibilityHidden(isHidden || isFocused)
        .accessibilityAction(named: "詳細") { onOpenDetail(ticket) }
        .accessibilityAction(named: "削除") { onDelete(ticket) }
        .modifier(DeckBoardAccessibilityAction(enabled: canBoard, onBoard: { onBoard(ticket) }))
        .modifier(
            DeckMatchedTransitionSource(
                ticketID: ticket.id,
                namespace: zoomNamespace,
                enabled: !isHidden && !isFocused
            )
        )
        .contextMenu {
            Button("詳細") { onOpenDetail(ticket) }
            if canBoard {
                Button("発車") { onBoard(ticket) }
            }
            Button("削除", role: .destructive) { onDelete(ticket) }
        }
    }

    /// 選んだ切符を除いた並びの番号。0 始まり。
    private func sideLeaveOrder(of ticketID: UUID) -> Int {
        guard let landscapeDepartID, ticketID != landscapeDepartID else { return 0 }
        var order = 0
        for ticket in tickets {
            if ticket.id == landscapeDepartID { continue }
            if ticket.id == ticketID { return order }
            order += 1
        }
        return 0
    }
}

#Preview {
    struct PreviewHost: View {
        @State private var focused: UUID?
        private let tickets = [
            Ticket(title: "メモ", estimatedSeconds: 900, sortOrder: 0),
            Ticket(title: "週次レビューの下書き", estimatedSeconds: 1_500, sortOrder: 1),
            Ticket(title: "買い物", estimatedSeconds: 600, sortOrder: 2)
        ]

        var body: some View {
            let (container, manager) = HubPreviewSeed.make(scenario: .inService)
            ScrollView {
                TicketStackView(
                    tickets: tickets,
                    canBoard: true,
                    boardDisabledReason: nil,
                    focusedTicketID: $focused,
                    onFocusTicket: { id in
                        withAnimation(MarsTicketSpec.HubStack.focus) {
                            focused = id
                        }
                    },
                    onDismissFocus: {
                        withAnimation(MarsTicketSpec.HubStack.focus) {
                            focused = nil
                        }
                    },
                    onBoard: { _ in },
                    onOpenDetail: { _ in },
                    onDelete: { _ in }
                )
                .padding(.vertical)
            }
            .coordinateSpace(.named(HubTicketCanvas.spaceName))
            .background(Color(uiColor: .systemGroupedBackground))
            .environment(manager)
            .modelContainer(container)
        }
    }
    return PreviewHost()
}

private struct DeckMatchedTransitionSource: ViewModifier {
    let ticketID: UUID
    let namespace: Namespace.ID?
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled, let namespace {
            content.matchedTransitionSource(id: ticketID, in: namespace)
        } else {
            content
        }
    }
}

private struct DeckBoardAccessibilityAction: ViewModifier {
    let enabled: Bool
    let onBoard: () -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.accessibilityAction(named: "発車") { onBoard() }
        } else {
            content
        }
    }
}
