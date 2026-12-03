//
//  HubDepartureBoard.swift
//  Todo train
//

import SwiftUI

struct HubDepartureBoard: View {
    let reservations: [Ticket]
    var isReserving: Bool = false
    var flattensBottomCorners: Bool = false
    let onRemoveReservation: (Ticket) -> Void
    let onReserve: () -> Void

    @State private var armedTicketID: UUID?
    @State private var disarmTask: Task<Void, Never>?

    private enum Palette {
        static let boardBackground = Color(red: 0x14 / 255.0, green: 0x17 / 255.0, blue: 0x1E / 255.0)
        static let headerTitle = Color.white.opacity(0.40)
        static let reserveButtonFill = Color.white.opacity(0.12)
        static let doneButtonFill = Color(red: 0xF4 / 255.0, green: 0xC4 / 255.0, blue: 0x30 / 255.0)
        static let doneButtonInk = Color(red: 0x2B / 255.0, green: 0x2A / 255.0, blue: 0x26 / 255.0)
        static let rowSeparator = Color.white.opacity(0.06)
        static let roleActive = Color(red: 1.0, green: 0x9A / 255.0, blue: 0x2E / 255.0)
        static let headTitle = Color(red: 1.0, green: 0xC6 / 255.0, blue: 0x3D / 255.0)
        static let followingTitle = Color(red: 0xE9 / 255.0, green: 0xB8 / 255.0, blue: 0x4A / 255.0)
        static let estimate = Color(red: 0xA6 / 255.0, green: 0xE0 / 255.0, blue: 0x5C / 255.0)
        static let emptyInk = Color(red: 1.0, green: 0xC6 / 255.0, blue: 0x3D / 255.0).opacity(0.18)
        static let removeButtonFill = Color(red: 0x2A / 255.0, green: 0x30 / 255.0, blue: 0x3C / 255.0)
        static let buttonInk = Color.white
    }

    private enum Layout {
        static let rowCount = 3
        static let cornerRadius: CGFloat = 10
        static let innerInsets = EdgeInsets(top: 8, leading: 12, bottom: 6, trailing: 12)
        static let headerMinHeight: CGFloat = 34
        static let reserveButtonHeight: CGFloat = 30
        static let reserveButtonRadius: CGFloat = 15
        static let rowHeight: CGFloat = 42
        static let rowHorizontalPadding: CGFloat = 4
        static let roleWidth: CGFloat = 46
        static let removeButtonHeight: CGFloat = 28
        static let removeButtonRadius: CGFloat = 14
        static let disarmDelay: Duration = .milliseconds(2400)
    }

    static let roleNames = ["先発", "次発", "次々発"]

    private var visibleReservations: [Ticket] {
        Array(reservations.prefix(Layout.rowCount))
    }

    private var visibleTicketIDs: [UUID] {
        visibleReservations.map(\.id)
    }

    var body: some View {
        let bottomRadius = flattensBottomCorners ? 0 : Layout.cornerRadius
        VStack(alignment: .leading, spacing: 0) {
            headerRow
            rowsBoard
        }
        .padding(Layout.innerInsets)
        .background(
            Palette.boardBackground,
            in: UnevenRoundedRectangle(
                topLeadingRadius: Layout.cornerRadius,
                bottomLeadingRadius: bottomRadius,
                bottomTrailingRadius: bottomRadius,
                topTrailingRadius: Layout.cornerRadius,
                style: .continuous
            )
        )
        .onChange(of: visibleTicketIDs) { _, ids in
            if let armedTicketID, !ids.contains(armedTicketID) {
                disarm(animated: false)
            }
        }
        .onDisappear {
            disarmTask?.cancel()
            disarmTask = nil
        }
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            Text("DEPARTURES")
                .font(.system(size: 10, weight: .bold))
                .tracking(1.6)
                .foregroundStyle(Palette.headerTitle)

            Spacer(minLength: 8)

            Button(action: onReserve) {
                // 2 つの表示を常に重ねて不透明度だけで切り替える。幅が変わらないので掲示板の中で寸法が跳ばない。
                ZStack {
                    HStack(spacing: 5) {
                        Image(systemName: "bookmark")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 11, height: 13)
                            .accessibilityHidden(true)
                        Text(Self.reserveButtonTitle(count: reservations.count))
                            .font(.system(size: 14, weight: .semibold))
                            .monospacedDigit()
                    }
                    .foregroundStyle(Palette.buttonInk)
                    .opacity(isReserving ? 0 : 1)

                    Text("完了")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.doneButtonInk)
                        .opacity(isReserving ? 1 : 0)
                }
                .padding(.horizontal, 12)
                .frame(height: Layout.reserveButtonHeight)
                .background(
                    isReserving ? Palette.doneButtonFill : Palette.reserveButtonFill,
                    in: RoundedRectangle(cornerRadius: Layout.reserveButtonRadius, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isReserving ? "完了" : Self.reserveButtonTitle(count: reservations.count))
            .accessibilityHint(isReserving ? "予約モードを閉じます。" : "予約を置く画面を開きます。")
        }
        .frame(minHeight: Layout.headerMinHeight)
    }

    private var rowsBoard: some View {
        VStack(spacing: 0) {
            ForEach(0..<Layout.rowCount, id: \.self) { index in
                slotBackgroundRow(index: index)
                if index < Layout.rowCount - 1 {
                    Rectangle()
                        .fill(Palette.rowSeparator)
                        .frame(height: 1)
                }
            }
        }
        .overlay(alignment: .top) {
            VStack(spacing: 1) {
                ForEach(Array(visibleReservations.enumerated()), id: \.element.id) { index, ticket in
                    occupiedOverlayRow(index: index, ticket: ticket)
                        .transition(.opacity)
                }
            }
            .animation(TrainTheme.Motion.spring, value: visibleTicketIDs)
        }
        .animation(TrainTheme.Motion.spring, value: visibleTicketIDs)
    }

    private func slotBackgroundRow(index: Int) -> some View {
        let isOccupied = index < visibleReservations.count
        let roleName = Self.roleNames[index]
        return HStack(spacing: 0) {
            Text(roleName)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(isOccupied ? Palette.roleActive : Palette.emptyInk)
                .frame(width: Layout.roleWidth, alignment: .leading)

            if isOccupied {
                Spacer(minLength: 0)
            } else {
                Text("—")
                    .font(.system(size: 18, weight: .bold))
                    .tracking(0.72)
                    .foregroundStyle(Palette.emptyInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, Layout.rowHorizontalPadding)
        .frame(height: Layout.rowHeight)
        .accessibilityElement(children: .combine)
        .accessibilityHidden(isOccupied)
    }

    private func occupiedOverlayRow(index: Int, ticket: Ticket) -> some View {
        let roleName = Self.roleNames[index]
        let minutes = Self.estimateMinutes(for: ticket.estimatedSeconds)
        let isArmed = armedTicketID == ticket.id

        return HStack(spacing: 0) {
            Button {
                tapOccupiedRow(ticket)
            } label: {
                HStack(spacing: 0) {
                    Color.clear
                        .frame(width: Layout.roleWidth)

                    Text(ticket.title)
                        .font(.system(size: 18, weight: .bold))
                        .tracking(0.72)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundStyle(index == 0 ? Palette.headTitle : Palette.followingTitle)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if !isArmed {
                        Spacer(minLength: 8)
                        Text("\(minutes)分")
                            .font(.system(size: 15, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Palette.estimate)
                    }
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Self.rowAccessibilityLabel(role: roleName, title: ticket.title, minutes: minutes))
            .accessibilityAction(named: "外す") {
                remove(ticket)
            }

            if isArmed {
                Spacer(minLength: 8)
                Button("外す") {
                    remove(ticket)
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.buttonInk)
                .padding(.horizontal, 12)
                .frame(height: Layout.removeButtonHeight)
                .background(
                    Palette.removeButtonFill,
                    in: RoundedRectangle(cornerRadius: Layout.removeButtonRadius, style: .continuous)
                )
                .buttonStyle(.plain)
                .accessibilityHint("予約を外します。乗車は始まりません。")
            }
        }
        .padding(.horizontal, Layout.rowHorizontalPadding)
        .frame(height: Layout.rowHeight)
    }

    private func tapOccupiedRow(_ ticket: Ticket) {
        if armedTicketID == ticket.id {
            disarm(animated: true)
            return
        }
        disarmTask?.cancel()
        withAnimation(TrainTheme.Motion.soft) {
            armedTicketID = ticket.id
        }
        let targetID = ticket.id
        disarmTask = Task {
            try? await Task.sleep(for: Layout.disarmDelay)
            guard !Task.isCancelled else { return }
            withAnimation(TrainTheme.Motion.soft) {
                if armedTicketID == targetID {
                    armedTicketID = nil
                }
            }
        }
    }

    private func remove(_ ticket: Ticket) {
        disarm(animated: false)
        onRemoveReservation(ticket)
    }

    private func disarm(animated: Bool) {
        disarmTask?.cancel()
        disarmTask = nil
        if animated {
            withAnimation(TrainTheme.Motion.soft) {
                armedTicketID = nil
            }
        } else {
            armedTicketID = nil
        }
    }

    static func estimateMinutes(for estimatedSeconds: Int) -> Int {
        max(1, Int((Double(estimatedSeconds) / 60.0).rounded()))
    }

    static func reserveButtonTitle(count: Int) -> String {
        let clamped = min(max(count, 0), Layout.rowCount)
        return clamped == 0 ? "予約" : "予約 \(clamped)/3"
    }

    static func rowAccessibilityLabel(role: String, title: String, minutes: Int) -> String {
        "\(role) \(title) \(minutes)分"
    }
}

#Preview("予約あり") {
    let first = Ticket(title: "議事録まとめ", estimatedSeconds: 15 * 60, sortOrder: 0)
    let second = Ticket(title: "コード確認", estimatedSeconds: 25 * 60, sortOrder: 1)
    return HubDepartureBoard(
        reservations: [first, second],
        onRemoveReservation: { _ in },
        onReserve: {}
    )
    .padding(.horizontal, TrainTheme.Space.md)
    .padding(.vertical, TrainTheme.Space.lg)
    .background(TrainTheme.platform)
}

#Preview("空き") {
    HubDepartureBoard(
        reservations: [],
        onRemoveReservation: { _ in },
        onReserve: {}
    )
    .padding(.horizontal, TrainTheme.Space.md)
    .padding(.vertical, TrainTheme.Space.lg)
    .background(TrainTheme.platform)
}
