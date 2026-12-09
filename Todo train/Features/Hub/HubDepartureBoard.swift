//
//  HubDepartureBoard.swift
//  Todo train
//
//  運行の掲示板。16 ドットの窓と、矢羽根と発車の押し棒を並べた 1 列を、1 つの筐体にまとめる（案 8）。
//  先発の札は押し棒の輪と同じ波で明滅する。発車を押すと先発の切符が出てきて右へ飛び、乗車が始まる。
//  予約モードでは、入れる位置を ▶ー の印と行のあいだの隙間で示す。タップでも引いても動く。
//

import SwiftUI

/// 発車を押してからの状態。どの切符か、いつ押したか。
struct HubDeparture: Equatable {
    var ticketID: UUID
    var startedAt: Date

    func elapsed(at date: Date) -> TimeInterval {
        min(max(0, date.timeIntervalSince(startedAt)), HubDepartTimeline.end)
    }
}

struct HubDepartureBoard: View {
    let reservations: [Ticket]
    var isReserving: Bool = false
    var flattensBottomCorners: Bool = false
    var flattensTrailingCorners: Bool = false
    /// 発車を押したあと。nil なら待っている。
    var departure: HubDeparture?
    /// 乗車を始められる状態か（運行中など）。予約が無いときは、これに関わらず押せない。
    var canDepart: Bool = true
    var departDisabledReason: String?
    /// false のとき、予約ボタンを押せなくして不透明度を下げる。
    var reserveEnabled: Bool = true
    /// nil なら押し棒は飾り（予約モードの複製など）。
    var onDepart: (() -> Void)?
    /// 予約モードで、入れる位置（行のあいだの番号。0 が先頭、予約の本数が末尾）。nil なら印も隙間も出さない。
    var insertPosition: Int?
    /// 印を動かす（行のあいだのタップと、上下に引く）。nil なら動かせない。
    var onMoveInsertPosition: ((Int) -> Void)?
    let onRemoveReservation: (Ticket) -> Void
    let onReserve: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    @State private var armedTicketID: UUID?
    @State private var disarmTask: Task<Void, Never>?
    @State private var windowSize: CGSize = .zero
    @State private var clock = Date()
    @State private var marqueeEpoch = Date()
    @State private var renderer = HubDotBoardRenderer()
    /// 隙間の開き具合（0…1）。予約モードの出入りで動く。印を動かすあいだは 1 のまま。
    @State private var gapProgress: Double = 0
    /// 印を閉じるあいだ、隙間を開けていた位置を覚えておく。
    @State private var lastGapIndex = 0

    private enum Palette {
        static let headerTitle = Color(red: 238 / 255, green: 240 / 255, blue: 244 / 255).opacity(0.8)
        static let reserveButtonFill = Color.white.opacity(0.15)
        static let doneButtonFill = Color(red: 0xF4 / 255.0, green: 0xC4 / 255.0, blue: 0x30 / 255.0)
        static let doneButtonInk = Color(red: 0x2B / 255.0, green: 0x2A / 255.0, blue: 0x26 / 255.0)
        static let removeButtonFill = Color(red: 0x2A / 255.0, green: 0x30 / 255.0, blue: 0x3C / 255.0)
        static let buttonInk = Color.white
        static let insertMarker = Color(red: 0xFF / 255.0, green: 0xB0 / 255.0, blue: 0x00 / 255.0)

        static func bezel(_ scheme: ColorScheme) -> [Gradient.Stop] {
            let dark = scheme == .dark
            return [
                .init(color: OpeningPanelTokens.Palette.hex(dark ? 0x6A6E75 : 0x7A7E86), location: 0),
                .init(color: OpeningPanelTokens.Palette.hex(dark ? 0x54575D : 0x5C6067), location: 0.38),
                .init(color: OpeningPanelTokens.Palette.hex(dark ? 0x43464B : 0x4A4D53), location: 1),
            ]
        }
    }

    enum Layout {
        static let rowCount = 3
        static let cornerRadius: CGFloat = 12
        static let bezelInset: CGFloat = 3
        static let headerHeight: CGFloat = 34
        static let windowHeight: CGFloat = HubDotBoardGeometry.windowHeight
        static let departRowHeight: CGFloat = 54
        static let chevronWellHeight: CGFloat = 36
        static let pushBarWidth: CGFloat = 100
        static let reserveButtonHeight: CGFloat = 30
        static let reserveButtonRadius: CGFloat = 15
        static let removeButtonHeight: CGFloat = 28
        static let removeButtonRadius: CGFloat = 14
        static let disarmDelay: Duration = .milliseconds(2400)

        /// 筐体の高さ。予約の数に関わらず変わらない。
        static var boardHeight: CGFloat {
            bezelInset * 2 + headerHeight + windowHeight + departRowHeight
        }

        /// 窓の上端（筐体の左上から）。
        static var windowTop: CGFloat { bezelInset + headerHeight }
        /// 先発の行の中央と、窓の中央。きっぷが出てくる位置。
        static var headRowCenterY: CGFloat { windowTop + windowHeight / 6 }
        static var windowCenterY: CGFloat { windowTop + windowHeight / 2 }
    }

    static let roleNames = HubDotBoardComposer.roleNames

    private var visibleReservations: [Ticket] {
        Array(reservations.prefix(Layout.rowCount))
    }

    private var visibleTicketIDs: [UUID] {
        visibleReservations.map(\.id)
    }

    /// 押し棒が使えるか。予約があり、乗車を始められるとき。
    private var departEnabled: Bool {
        !reservations.isEmpty && canDepart
    }

    /// 窓の中で段取りを進める発車。乗車が始まって先発が入れ替わったら、ふつうの表示に戻る。
    private var windowDeparture: HubDeparture? {
        guard let departure, visibleReservations.first?.id == departure.ticketID else { return nil }
        return departure
    }

    private var geometry: HubDotBoardGeometry? {
        HubDotBoardGeometry(size: windowSize, scale: displayScale)
    }

    var body: some View {
        let bottomRadius = flattensBottomCorners ? 0 : Layout.cornerRadius
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: Layout.cornerRadius,
            bottomLeadingRadius: bottomRadius,
            bottomTrailingRadius: flattensTrailingCorners ? 0 : bottomRadius,
            topTrailingRadius: flattensTrailingCorners ? 0 : Layout.cornerRadius,
            style: .continuous
        )
        VStack(spacing: 0) {
            headerRow
            windowSection
            departRow
        }
        .padding(Layout.bezelInset)
        .frame(height: Layout.boardHeight)
        .background(
            LinearGradient(stops: Palette.bezel(colorScheme), startPoint: .top, endPoint: .bottom),
            in: shape
        )
        .overlay {
            shape
                .strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(0.22), location: 0),
                            .init(color: .clear, location: 0.08),
                            .init(color: .clear, location: 0.94),
                            .init(color: Color.black.opacity(0.35), location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
                .allowsHitTesting(false)
        }
        .onChange(of: visibleTicketIDs) { _, ids in
            marqueeEpoch = Date()
            if let armedTicketID, !ids.contains(armedTicketID) {
                disarm(animated: false)
            }
        }
        .onChange(of: departure) { _, value in
            if value != nil {
                disarm(animated: false)
            }
        }
        .onChange(of: insertPosition) { _, value in
            if let value { lastGapIndex = value }
            let target: Double = value == nil ? 0 : 1
            if gapProgress != target {
                withAnimation(ReservationMotion.toggle) {
                    gapProgress = target
                }
            }
        }
        .onAppear {
            if let insertPosition {
                lastGapIndex = insertPosition
                gapProgress = 1
            }
        }
        .onDisappear {
            disarmTask?.cancel()
            disarmTask = nil
        }
    }

    // MARK: - Header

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
            .disabled(!reserveEnabled)
            .opacity(reserveEnabled ? 1 : 0.4)
            .accessibilityLabel(isReserving ? "完了" : Self.reserveButtonTitle(count: reservations.count))
            .accessibilityHint(isReserving ? "予約モードを閉じます。" : "予約を置く画面を開きます。")
        }
        .padding(.leading, 10)
        .padding(.trailing, 3)
        .frame(height: Layout.headerHeight)
    }

    // MARK: - Window

    private struct ClockKey: Equatable {
        var ids: [UUID]
        var blinking: Bool
        var overflow: Bool
        var geometry: HubDotBoardGeometry?
        var marqueeEpoch: Date
    }

    private var windowSection: some View {
        let geometry = self.geometry
        return HubGapAnimated(openness: gapProgress) { openness in
            windowStack(geometry: geometry, openness: openness)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Layout.windowHeight)
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            if size != windowSize {
                windowSize = size
            }
        }
        .task(id: clockKey(geometry: geometry)) {
            await runClock(geometry: geometry)
        }
        .accessibilityElement(children: .contain)
    }

    /// 隙間を開けている位置。印を閉じるあいだは、最後に開けていた位置。
    private var gapIndex: Int {
        insertPosition ?? lastGapIndex
    }

    private func windowStack(geometry: HubDotBoardGeometry?, openness: Double) -> some View {
        let layout = geometry?.rowLayout(gapIndex: gapIndex, openness: openness)
        return ZStack(alignment: .topLeading) {
            if windowDeparture != nil {
                TimelineView(.animation) { context in
                    HubDotBoardWindow(
                        input: windowInput(at: context.date, openness: openness),
                        renderer: renderer,
                        geometry: geometry
                    )
                }
            } else {
                HubDotBoardWindow(
                    input: windowInput(at: clock, openness: openness),
                    renderer: renderer,
                    geometry: geometry
                )
            }
            if let geometry, let layout {
                rowControls(geometry, layout: layout)
                if openness > 0 {
                    insertMarker(geometry, layout: layout, openness: openness)
                }
                if insertPosition != nil, onMoveInsertPosition != nil {
                    seamControls(geometry, layout: layout)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .simultaneousGesture(
            insertDragGesture(geometry),
            including: (insertPosition != nil && onMoveInsertPosition != nil) ? .all : .subviews
        )
    }

    private var isBlinking: Bool {
        departEnabled && departure == nil
    }

    private func clockKey(geometry: HubDotBoardGeometry?) -> ClockKey {
        ClockKey(
            ids: visibleTicketIDs,
            blinking: isBlinking,
            overflow: hasOverflow(geometry: geometry),
            geometry: geometry,
            marqueeEpoch: marqueeEpoch
        )
    }

    private func hasOverflow(geometry: HubDotBoardGeometry?) -> Bool {
        guard let geometry else { return false }
        return HubDotBoardComposer.hasOverflow(
            input: windowInput(at: clock),
            geometry: geometry,
            cache: renderer.sprites
        )
    }

    private func windowInput(at date: Date, openness: Double = 0) -> HubDotBoardComposer.Input {
        let items = visibleReservations.map { ticket in
            HubDotBoardComposer.Item(
                id: ticket.id,
                title: ticket.title,
                minutes: Self.estimateMinutes(for: ticket.estimatedSeconds)
            )
        }
        var input = HubDotBoardComposer.Input(items: items)
        input.headLevel = isBlinking ? HubHeadBlink.level(at: date, hasHead: !items.isEmpty, departing: false) : 1
        input.marqueeElapsed = max(0, date.timeIntervalSince(marqueeEpoch))
        if let windowDeparture {
            let elapsed = windowDeparture.elapsed(at: date)
            input.taken = HubDepartTimeline.isTaken(at: elapsed)
            input.rollStage = HubDepartTimeline.rollStage(at: elapsed)
        }
        if let armedTicketID {
            input.armedIndex = visibleTicketIDs.firstIndex(of: armedTicketID)
        }
        if openness > 0 {
            input.gapIndex = gapIndex
            input.gapOpenness = openness
        }
        return input
    }

    /// 次に絵が変わる時刻まで寝る。表示リンクには載せない。
    private func runClock(geometry: HubDotBoardGeometry?) async {
        clock = Date()
        let overflow = hasOverflow(geometry: geometry)
        guard isBlinking || overflow else { return }
        let speed = geometry.map { Double(HubDotBoardComposer.marqueeSpeed(geometry: $0)) } ?? 1
        while !Task.isCancelled {
            let now = Date()
            var next = Date.distantFuture
            if isBlinking {
                next = min(next, HubHeadBlink.nextEdge(after: now))
            }
            if overflow {
                next = min(next, Self.nextMarqueeStep(after: now, epoch: marqueeEpoch, speed: speed))
            }
            let delay = max(next.timeIntervalSinceNow, 0.001)
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            clock = Date()
        }
    }

    static func nextMarqueeStep(after date: Date, epoch: Date, speed: Double) -> Date {
        let elapsed = date.timeIntervalSince(epoch)
        let hold = HubDotBoardComposer.marqueeHold
        guard elapsed >= hold else { return epoch.addingTimeInterval(hold + 0.000_2) }
        let steps = ((elapsed - hold) * speed).rounded(.down) + 1
        return epoch.addingTimeInterval(hold + steps / speed + 0.000_2)
    }

    private func rowControls(_ geometry: HubDotBoardGeometry, layout: HubDotBoardRowLayout) -> some View {
        ForEach(0..<Layout.rowCount, id: \.self) { index in
            Group {
                if index < visibleReservations.count {
                    occupiedRow(index: index, ticket: visibleReservations[index])
                } else {
                    Color.clear
                        .accessibilityElement()
                        .accessibilityLabel("\(Self.roleNames[index]) 予約なし")
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: geometry.rowHeight(layout: layout))
            .offset(y: geometry.rowTop(index, layout: layout))
        }
    }

    // MARK: - Insert marker

    /// 行のあいだの高さ（隙間を開ける前）。引いたときの吸い付きは、この高さでいちばん近いあいだを選ぶ。
    private func plainSeamYs(_ geometry: HubDotBoardGeometry) -> [CGFloat] {
        let plain = geometry.rowLayout(gapIndex: nil)
        return (0...visibleReservations.count).map { geometry.y(ofDot: plain.seam($0)) }
    }

    private func insertMarker(
        _ geometry: HubDotBoardGeometry,
        layout: HubDotBoardRowLayout,
        openness: Double
    ) -> some View {
        let height: CGFloat = 16
        let centerY = geometry.y(ofDot: layout.seam(gapIndex))
        let clamped = min(max(centerY, height / 2), Layout.windowHeight - height / 2)
        return HubInsertMarker(color: Palette.insertMarker)
            .frame(height: height)
            .padding(.horizontal, 2)
            .offset(y: clamped - height / 2)
            .opacity(openness)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// 行のあいだに置く当たり。タップで印がそのあいだへ動く。
    private func seamControls(_ geometry: HubDotBoardGeometry, layout: HubDotBoardRowLayout) -> some View {
        let count = visibleReservations.count
        return ForEach(0...count, id: \.self) { index in
            let band = ReservationInsertRules.seamBand(
                centerY: geometry.y(ofDot: layout.seam(index)),
                windowHeight: Layout.windowHeight
            )
            Button {
                moveInsert(to: index)
            } label: {
                Color.clear
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            .frame(height: band.height)
            .offset(y: band.top)
            .accessibilityLabel(
                "入れる位置を\(ReservationInsertRules.label(index: index, reservationCount: count))にする"
            )
            .accessibilityAddTraits(index == insertPosition ? .isSelected : [])
        }
    }

    private func insertDragGesture(_ geometry: HubDotBoardGeometry?) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                guard let geometry, insertPosition != nil else { return }
                let index = ReservationInsertRules.nearestSeam(
                    y: value.location.y,
                    seamYs: plainSeamYs(geometry)
                )
                moveInsert(to: index)
            }
    }

    private func moveInsert(to index: Int) {
        guard let onMoveInsertPosition, index != insertPosition else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        onMoveInsertPosition(index)
    }

    private func occupiedRow(index: Int, ticket: Ticket) -> some View {
        let roleName = Self.roleNames[index]
        let minutes = Self.estimateMinutes(for: ticket.estimatedSeconds)
        let isArmed = armedTicketID == ticket.id

        return ZStack(alignment: .trailing) {
            Button {
                tapOccupiedRow(ticket)
            } label: {
                Color.clear
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Self.rowAccessibilityLabel(role: roleName, title: ticket.title, minutes: minutes))
            .accessibilityAction(named: "外す") {
                remove(ticket)
            }

            if isArmed {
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
                .padding(.trailing, 8)
                .transition(.opacity)
                .accessibilityHint("予約を外します。乗車は始まりません。")
            }
        }
        .allowsHitTesting(departure == nil)
    }

    // MARK: - Depart row

    private var departRow: some View {
        HStack(spacing: 6) {
            chevronWell
                .frame(maxWidth: .infinity)
                .frame(height: Layout.chevronWellHeight)
            pushBar
                .frame(width: Layout.pushBarWidth)
                .frame(maxHeight: .infinity)
        }
        .padding(EdgeInsets(top: 6, leading: 8, bottom: 9, trailing: 8))
        .frame(height: Layout.departRowHeight)
    }

    private var chevronWell: some View {
        ZStack {
            OpeningPanelChevronWell()
            Group {
                if let departure {
                    TimelineView(.animation) { context in
                        DepartChevronCanvas(
                            frame: .fill(HubDepartTimeline.chevronFill(at: departure.elapsed(at: context.date)))
                        )
                    }
                } else if departEnabled {
                    DepartChevronPlayer()
                } else {
                    DepartChevronCanvas(frame: .off)
                }
            }
            .padding(3)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var pushBar: some View {
        if let departure {
            TimelineView(.animation) { context in
                let elapsed = departure.elapsed(at: context.date)
                pushBarButton(
                    stage: HubDepartTimeline.barStage(at: elapsed),
                    markLit: HubDepartTimeline.markLit(at: elapsed),
                    columnLit: HubDepartTimeline.columnLit(at: elapsed)
                )
            }
        } else {
            pushBarButton(stage: nil, markLit: false, columnLit: false)
        }
    }

    private func pushBarButton(stage: Int?, markLit: Bool, columnLit: Bool) -> some View {
        Button {
            onDepart?()
        } label: {
            Color.clear
        }
        .buttonStyle(
            HubDepartBarStyle(
                stage: stage,
                markLit: markLit,
                columnLit: columnLit,
                flowing: departEnabled && departure == nil,
                dimmed: !departEnabled && departure == nil
            )
        )
        .disabled(!departEnabled || departure != nil || onDepart == nil)
        .accessibilityLabel("発車")
        .accessibilityHint(departHint)
    }

    private var departHint: String {
        if reservations.isEmpty {
            return "予約が無いときは押せません。"
        }
        if !canDepart {
            let reason = departDisabledReason ?? "今は発車できません"
            return reason.hasSuffix("。") ? reason : reason + "。"
        }
        return "先発の切符で乗車を始めます。"
    }

    // MARK: - Arm and remove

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

/// 隙間の開き具合を、出入りのあいだ 1 コマごとに渡して中身を作り直す。
private struct HubGapAnimated<Content: View>: View, Animatable {
    var openness: Double
    var content: (Double) -> Content

    var animatableData: Double {
        get { openness }
        set { openness = newValue }
    }

    var body: some View {
        content(openness)
    }
}

/// ▶ー の印。入る場所の隙間に置く。琥珀色の線に、先の三角。
private struct HubInsertMarker: View {
    var color: Color

    var body: some View {
        HStack(spacing: 2) {
            HubInsertTriangle()
                .fill(color)
                .frame(width: 10, height: 12)
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(color)
                .frame(height: 3)
        }
        .shadow(color: color.opacity(0.55), radius: 3)
    }
}

private struct HubInsertTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// 発車の押し棒。指が触れているあいだは 1 段沈む。
private struct HubDepartBarStyle: ButtonStyle {
    var stage: Int?
    var markLit: Bool
    var columnLit: Bool
    var flowing: Bool
    var dimmed: Bool

    func makeBody(configuration: Configuration) -> some View {
        OpeningPanelPushBar(columnLit: columnLit, chevronsFlowing: flowing, legendDimmed: dimmed) {
            OpeningPanelDepartLabel(
                depth: stage ?? (configuration.isPressed && !dimmed ? 1 : 0),
                markLit: markLit,
                title: "発 車",
                fontSize: 13,
                tracking: 6,
                dimmed: dimmed
            )
        }
        .contentShape(Rectangle())
    }
}

#Preview("予約あり") {
    let first = Ticket(title: "議事録まとめ", estimatedSeconds: 15 * 60, sortOrder: 0)
    let second = Ticket(title: "コード確認", estimatedSeconds: 25 * 60, sortOrder: 1)
    return HubDepartureBoard(
        reservations: [first, second],
        onDepart: {},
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
        onDepart: {},
        onRemoveReservation: { _ in },
        onReserve: {}
    )
    .padding(.horizontal, TrainTheme.Space.md)
    .padding(.vertical, TrainTheme.Space.lg)
    .background(TrainTheme.platform)
}
