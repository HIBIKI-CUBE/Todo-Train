//
//  HubMarsTicketCard.swift
//  Todo train
//
//  Full Mars face. Deck cards select on tap and full-swipe on the list edges
//  (leading = board, trailing = delete). Finger follow for a lifted ticket
//  lives on the Hub present overlay so the deck is not redrawn every sample.
//

import SwiftUI
import SwiftData

struct HubMarsTicketCard: View {
    let ticket: Ticket
    var isLifted: Bool = false
    var isHeldVisually: Bool = false
    var canBoard: Bool = false
    var disabledReason: String?
    var restOffset: CGSize = .zero
    var followsFinger: Bool = true
    var allowsDeckSwipe: Bool = false
    var occupancyMarks: [TimetableOccupancyMark] = []
    let onSelect: () -> Void
    var onDismissLift: () -> Void = {}
    var onHoldDragEnded: ((DragGesture.Value) -> TicketStackLayout.HoldRelease)?
    var onDeckSwipeEnded: (TicketStackLayout.DeckSwipeRelease, CGFloat) -> Void = { _, _ in }

    @Environment(\.layoutDirection) private var layoutDirection
    @State private var dragTranslation: CGSize = .zero
    @State private var deckX: CGFloat = 0

    private var content: MarsTicketContent {
        MarsTicketContent(ticket: ticket)
    }

    private var leadingIsPositiveX: Bool {
        layoutDirection == .leftToRight
    }

    private var liveHold: CGSize {
        TicketStackLayout.holdOffset(rest: restOffset, translation: dragTranslation)
    }

    private var displayedOffset: CGSize {
        if isLifted, followsFinger {
            return liveHold
        }
        if allowsDeckSwipe, !isLifted {
            return CGSize(width: deckX, height: 0)
        }
        return .zero
    }

    private var leadingDrag: CGFloat {
        TicketStackLayout.leadingWidth(
            translationWidth: deckX,
            leadingIsPositiveX: leadingIsPositiveX
        )
    }

    var body: some View {
        ZStack {
            if allowsDeckSwipe, !isLifted {
                deckActionBackdrop
            }
            MarsTicketView(
                content: content,
                density: .hub,
                occupancyMarks: occupancyMarks.map {
                    MarsOccupancyMark(
                        id: $0.id,
                        position: $0.position,
                        span: $0.span,
                        isCurrent: $0.isCurrent,
                        isAdopted: $0.isAdopted
                    )
                }
            )
            .equatable()
            .contentShape(Rectangle())
            .onTapGesture(perform: handleTap)
            .gesture(isLifted && followsFinger ? holdDrag : nil)
            .gesture(
                DeckHorizontalPanGesture(
                    isEnabled: allowsDeckSwipe && !isLifted,
                    onChanged: { x in
                        deckX = x
                    },
                    onEnded: finishDeckSwipe
                )
            )
            .offset(displayedOffset)
            .shadow(
                color: .black.opacity(isHeldVisually || isLifted ? 0.28 : 0.18),
                radius: isHeldVisually || isLifted ? 16 : 10,
                y: isHeldVisually || isLifted ? 8 : 5
            )
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(accessibilityHintText)
        .onChange(of: isLifted) { _, lifted in
            if !lifted {
                dragTranslation = .zero
                deckX = 0
            }
        }
    }

    private var accessibilityHintText: String {
        let reason = Self.sentence(disabledReason ?? "今は発車できません")
        if isLifted {
            return canBoard
                ? "右に投げると発車し、左か下に投げるかタップすると戻せます。詳細は長押しメニューから開けます。"
                : "\(reason)左か下に投げるかタップすると戻せます。詳細は長押しメニューから開けます。"
        }
        if canBoard {
            return "ダブルタップでつまみます。発車と削除はアクションから、詳細は長押しメニューから選べます。"
        }
        return "\(reason)ダブルタップでつまみます。削除はアクションから、詳細は長押しメニューから選べます。"
    }

    private static func sentence(_ text: String) -> String {
        text.hasSuffix("。") ? text : text + "。"
    }

    @ViewBuilder
    private var deckActionBackdrop: some View {
        let progress = min(1, abs(leadingDrag) / 80)
        let towardLeading = leadingDrag > 8
        let towardTrailing = leadingDrag < -8
        RoundedRectangle(cornerRadius: MarsTicketSpec.cornerRadius, style: .continuous)
            .fill(backdropColor(towardLeading: towardLeading, towardTrailing: towardTrailing))
            .overlay(alignment: towardLeading ? .leading : .trailing) {
                if towardLeading || towardTrailing {
                    backdropLabel(towardLeading: towardLeading)
                        .opacity(progress)
                        .padding(.horizontal, TrainTheme.Space.md)
                }
            }
            .opacity(progress)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func backdropColor(towardLeading: Bool, towardTrailing: Bool) -> Color {
        if towardLeading {
            return canBoard ? TrainTheme.rail : TrainTheme.muted.opacity(0.45)
        }
        if towardTrailing {
            return Color.red
        }
        return .clear
    }

    @ViewBuilder
    private func backdropLabel(towardLeading: Bool) -> some View {
        if towardLeading {
            Label("発車", systemImage: "arrow.forward")
                .labelStyle(.titleAndIcon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .symbolVariant(.fill)
        } else {
            Label("削除", systemImage: "trash")
                .labelStyle(.titleAndIcon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .symbolVariant(.fill)
        }
    }

    private func handleTap() {
        if isLifted {
            onDismissLift()
        } else {
            onSelect()
        }
    }

    private func finishDeckSwipe(translationX: CGFloat, predictedX: CGFloat) {
        let translation = CGSize(width: translationX, height: 0)
        let predicted = CGSize(width: predictedX, height: 0)
        let action = TicketStackLayout.deckSwipeRelease(
            translation: translation,
            predictedEnd: predicted,
            canBoard: canBoard,
            leadingIsPositiveX: leadingIsPositiveX
        )
        onDeckSwipeEnded(action, translationX)
        switch action {
        case .snap:
            withAnimation(MarsTicketSpec.HubStack.putBack) {
                deckX = 0
            }
        case .board, .delete:
            break
        }
    }

    private var holdDrag: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                var transaction = Transaction()
                transaction.animation = nil
                withTransaction(transaction) {
                    dragTranslation = value.translation
                }
            }
            .onEnded { value in
                let action = onHoldDragEnded?(value) ?? .putBack
                if action == .snap {
                    withAnimation(MarsTicketSpec.HubStack.focus) {
                        dragTranslation = .zero
                    }
                }
            }
    }
}

#Preview {
    let (container, manager) = HubPreviewSeed.make(scenario: .inService)
    let ticket = Ticket(title: "週次レビュー", estimatedSeconds: 1_500, sortOrder: 0)
    return HubMarsTicketCard(
        ticket: ticket,
        isLifted: true,
        canBoard: true,
        onSelect: {}
    )
    .padding()
    .background(Color(uiColor: .systemGroupedBackground))
    .environment(manager)
    .modelContainer(container)
}
