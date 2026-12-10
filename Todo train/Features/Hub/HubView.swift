//
//  HubView.swift
//  Todo train
//

import SwiftUI
import SwiftData
import UIKit
import TodoTrainSync

struct HubView: View {
    @Environment(SessionManager.self) private var sessionManager
    @Environment(\.modelContext) private var modelContext
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(DeletionUndoCenter.self) private var undoCenter

    @Query(sort: \Ticket.sortOrder) private var allTickets: [Ticket]

    @State private var showQuickAdd = false
    @State private var showOpeningPanel = false
    /// 運行中に開いた盤。MASTER で運行を始め直さない。
    @State private var openingPanelReviewsService = false
    @State private var showServiceShutdownCover = false
    @State private var hubDestination: HubDestination?
    @State private var detailTicket: Ticket?
    @State private var errorMessage = ""
    @State private var showError = false
    @State private var showPauseLimitSheet = false
    @State private var pendingBoardTicket: Ticket?
    /// Single-issue celebration playing on Hub (may overlap sheet dismiss).
    @State private var hubIssueEject: TicketIssueEjectEvent?
    @State private var focusedTicketID: UUID?
    @State private var ticketSlotFrames: [UUID: CGRect] = [:]
    @State private var slotFrameCache = HubSlotFrameCache()
    @State private var boardFrameCache = HubRectCache()
    @State private var boardGlobalFrameCache = HubRectCache()
    @State private var deckGlobalFrameCache = HubRectCache()
    @State private var departingTicketID: UUID?
    /// 掲示板の発車を押したあと。切符が飛び終えたら乗車を始める。
    @State private var hubDeparture: HubDeparture?
    @State private var hubDepartureTask: Task<Void, Never>?
    /// 横持ち 2 カラムの発車。nil のあいだは縦持ちと同じ入口。
    @State private var landscapeDeparture: HubLandscapeDeparture?
    /// `t0` 以降。脇・左カラム・暗幕が動き出す。
    @State private var landscapeDepartRunning = false
    @State private var landscapeDepartTask: Task<Void, Never>?
    @State private var isPuttingBack = false
    @State private var isReserving = false
    /// 横持ち 2 カラムの列幅。nil は縦持ちか、2 カラムに落ちない横持ち。
    @State private var reservationLandscapeColumns: HubLandscapeLayout.Columns?
    @State private var isReservationLayerMounted = false
    @State private var reservationExitTask: Task<Void, Never>?
    @State private var reservationEnterTask: Task<Void, Never>?
    @State private var reservationBoardFrame: CGRect = .null
    @State private var reservationBoardGlobalFrame: CGRect = .null
    @State private var reservationDeckGlobalFrame: CGRect = .null
    @State private var reservationDeckWidth: CGFloat = 0
    @State private var topBarTopInWindow: CGFloat = 54
    @State private var reservationOccupancyMarks: [TimetableOccupancyMark] = []
    @State private var reservationCanvasOriginInGlobal: CGPoint?
    /// 予約中も駅名標の段の高さを保つ。0 のままならまだ測っていない。
    @State private var serviceHeaderHeight: CGFloat = 0
    /// MASTER の押し続けで終わった運行日。まとめを閉じたら捨てる。
    @State private var endedServiceDayKey: String?
    @State private var endedServiceStartedAt: Date?
    @State private var lastWarmedBand: WorkHourBand?
    @State private var forecastWarm: Task<Void, Never>?

    @Environment(TicketMotionBridge.self) private var ticketMotion
    @Environment(ArrivalForecastStore.self) private var forecastStore
    @Environment(\.focusZoomNamespace) private var focusZoomNamespace
    @Environment(\.isFocusCoverPresented) private var isFocusCoverPresented
    @Namespace private var previewZoomNamespace

    private enum HubDestination: Hashable, Identifiable {
        case tags
        case reorder

        var id: Self { self }
    }

    private var openTickets: [Ticket] {
        allTickets.filter(\.isOpen)
    }

    private var activeReservedTicketIDs: Set<UUID> {
        _ = allTickets
        _ = sessionManager.companionSyncTick
        return Set(sessionManager.activeNextRideReservations().map(\.id))
    }

    /// Keep the boarding ticket in the deck until Focus zoom has a source view.
    /// 予約済み・停車中・乗車中の切符は積み重ねに出さない。
    private var stackTickets: [Ticket] {
        let pausedIDs = Set(sessionManager.pausedSessions.compactMap { $0.ticket?.id })
        let ridingID = sessionManager.activeSession?.isOpen == true
            ? sessionManager.activeSession?.ticket?.id
            : nil
        var list = ReservationFlowLayout.stackTickets(
            openTickets: openTickets,
            pausedTicketIDs: pausedIDs,
            reservedTicketIDs: activeReservedTicketIDs,
            ridingTicketID: ridingID
        )
        if let departingTicketID,
           let ticket = allTickets.first(where: { $0.id == departingTicketID }),
           !list.contains(where: { $0.id == departingTicketID }) {
            list.append(ticket)
        }
        return list
    }

    private var currentBand: WorkHourBand {
        WorkHourBand.of(hour: Calendar.current.component(.hour, from: .now))
    }

    private func warmForecasts() {
        forecastWarm?.cancel()
        guard !isFocusCoverPresented, !showOpeningPanel else { return }
        lastWarmedBand = currentBand
        let order = stackTickets.map(\.id)
        let context = modelContext
        let store = forecastStore
        forecastWarm = Task { @MainActor in
            guard !Task.isCancelled else { return }
            await ForecastReserveStore.refresh(
                in: context,
                rowOrder: order,
                cut: 0,
                refine: { forecastContext, ticketID in
                    guard !Task.isCancelled, !showOpeningPanel, !isFocusCoverPresented else {
                        return .skipped
                    }
                    let minutes = await store.refinePrepared(
                        ticketID: ticketID,
                        context: forecastContext,
                        priority: .warm
                    )
                    guard !Task.isCancelled, !showOpeningPanel else { return .skipped }
                    return .finished(minutes)
                },
                onPlace: { _, _ in }
            )
        }
    }

    private var zoomNamespace: Namespace.ID {
        focusZoomNamespace ?? previewZoomNamespace
    }

    private var boardingEligibility: BoardingEligibility {
        sessionManager.boardingEligibility
    }

    private var canBoardGenerally: Bool {
        boardingEligibility.allowsInteraction
    }

    private var boardDisabledReason: String {
        boardingEligibility.disabledReason
    }

    private var isCompactHeight: Bool {
        verticalSizeClass == .compact
    }

    /// 予約中は、ナビとツールバーとタブバーを隠す。縦横とも。
    private var reservationHidesChrome: Bool {
        isReserving
    }

    /// Ticket lift does not hide chrome (toolbar(.hidden) mid-flight caused layout がくつき).
    /// Focus cover is the mode cut — no extra black wait on Hub.

    private var departureReservations: [Ticket] {
        _ = allTickets
        _ = sessionManager.companionSyncTick
        return Array(sessionManager.activeNextRideReservations().prefix(SessionManager.nextRideQueueCapacity))
    }

    var body: some View {
        let reservations = departureReservations
        // 予約層を GeometryReader の overlay に直接置くと、層の ignoresSafeArea が
        // 親の安全領域まで広げ、運行段がナビの下へ潜って掲示板の枠が上へ飛ぶ。
        // 層は同じ寸法の ZStack の兄弟にして、ハブ本体の安全領域は動かさない。
        ZStack {
            GeometryReader { geo in
                let columns = HubLandscapeLayout.columns(
                    availableWidth: geo.size.width,
                    compactHeight: isCompactHeight
                )
                let split = TrainLayout.shouldSplitHub(
                    availableWidth: geo.size.width,
                    compactHeight: isCompactHeight
                )
                let pane = TrainLayout.hubServicePaneWidth(for: geo.size.width)
                Group {
                    if let columns {
                        landscapeTwoColumnHub(columns: columns, reservations: reservations)
                    } else if split {
                        landscapeSplitHub(servicePaneWidth: pane, reservations: reservations)
                    } else {
                        portraitHub(reservations: reservations)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                .onChange(of: columns, initial: true) { _, next in
                    reservationLandscapeColumns = next
                }
            }
            .coordinateSpace(.named(HubTicketCanvas.spaceName))
            .onGeometryChange(for: CGPoint.self) { proxy in
                proxy.frame(in: .global).origin
            } action: { origin in
                reservationCanvasOriginInGlobal = origin
            }
            .background {
                ReservationChromeBridge(isReserving: reservationHidesChrome) { topY in
                    topBarTopInWindow = topY
                }
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
            }

            departureFly

            reservationLayer(reservations: reservations)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                HubServicePill {
                    sessionManager.syncServiceDayForBoarding(at: sessionManager.clock.now)
                    openPanelFromHub()
                }
                .opacity(reservationHidesChrome ? 0 : 1)
                .disabled(reservationHidesChrome)
                .animation(ReservationMotion.chrome, value: reservationHidesChrome)
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        hubDestination = .tags
                    } label: {
                        Label("タグ", systemImage: "tag")
                    }
                    Button {
                        hubDestination = .reorder
                    } label: {
                        Label("並べ替え", systemImage: "arrow.up.arrow.down")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("その他")
                .opacity(reservationHidesChrome ? 0 : 1)
                .disabled(reservationHidesChrome)
                .animation(ReservationMotion.chrome, value: reservationHidesChrome)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showQuickAdd = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("切符を追加")
                .opacity(reservationHidesChrome ? 0 : 1)
                .disabled(reservationHidesChrome)
                .animation(ReservationMotion.chrome, value: reservationHidesChrome)
            }
        }
        .navigationTitle("Todo train")
        .navigationBarTitleDisplayMode(
            TrainLayout.navigationBarTitleDisplayMode(verticalSizeClass: verticalSizeClass)
        )
        .navigationDestination(item: $hubDestination) { destination in
            switch destination {
            case .tags:
                TagManagerView()
            case .reorder:
                ReorderView()
            }
        }
        .navigationDestination(isPresented: Binding(
            get: { detailTicket != nil },
            set: { if !$0 { detailTicket = nil } }
        )) {
            if let detailTicket {
                TicketDetailView(ticket: detailTicket)
            }
        }
        .errorAlert(isPresented: $showError, message: errorMessage)
        .task {
            await sessionManager.refreshCalendarBoardIfAuthorized()
        }
        .sheet(isPresented: $showPauseLimitSheet) {
            PauseLimitSheet(
                pendingTicket: pendingBoardTicket,
                onSlotFreedTryBoard: {
                    if let pendingBoardTicket {
                        requestBoard(pendingBoardTicket)
                    }
                }
            )
        }
        .sheet(isPresented: $showQuickAdd) {
            QuickAddSheet { event in
                ticketSlotFrames = slotFrameCache.frames
                hubIssueEject = event
                sessionManager.noteCabinActivity()
                // Stay on the list so the issue celebration can play; do not auto-enter focus.
            }
        }
        .overlay {
            if let hubIssueEject {
                TicketIssueEjectOverlay(
                    event: hubIssueEject,
                    landingRect: ticketSlotFrames[hubIssueEject.ticketID]
                ) {
                    if self.hubIssueEject?.id == hubIssueEject.id {
                        self.hubIssueEject = nil
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $showOpeningPanel) {
            OpeningPanelCover(
                serviceAlreadyRunning: openingPanelReviewsService,
                onServiceDayNeedsEnd: {
                    showOpeningPanel = false
                    showServiceShutdownCover = true
                },
                onServiceEnded: { dayKey, startedAt in
                    endedServiceDayKey = dayKey
                    endedServiceStartedAt = startedAt
                    showOpeningPanel = false
                    showServiceShutdownCover = true
                }
            )
            .environment(sessionManager)
        }
        .fullScreenCover(isPresented: $showServiceShutdownCover) {
            ServiceShutdownCover(
                dayKey: endedServiceDayKey,
                startedAt: endedServiceStartedAt
            ) { message in
                errorMessage = message
                showError = true
            }
            .environment(sessionManager)
        }
        .onAppear {
            presentServiceEndIfNeeded()
            warmForecasts()
            #if DEBUG
            if sessionManager.uiPreviewShowsServiceShutdown {
                showServiceShutdownCover = true
            }
            #endif
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { return }
                if !isFocusCoverPresented, lastWarmedBand != currentBand {
                    warmForecasts()
                }
            }
        }
        .onChange(of: sessionManager.needsServiceDayEndPrompt) { _, needs in
            if needs {
                presentServiceEndIfNeeded()
            }
        }
        .onChange(of: sessionManager.phase) { _, _ in
            presentServiceEndIfNeeded()
        }
        .onChange(of: showOpeningPanel) { _, shown in
            if shown {
                forecastWarm?.cancel()
                dismissReservationModeImmediately()
            }
        }
        .onChange(of: showServiceShutdownCover) { _, shown in
            if shown {
                dismissReservationModeImmediately()
            } else {
                endedServiceDayKey = nil
                endedServiceStartedAt = nil
            }
        }
        .onChange(of: reservationLandscapeColumns != nil) { _, _ in
            dismissReservationModeImmediately()
        }
        .onChange(of: reservationLandscapeColumns != nil) { _, _ in
            guard landscapeDeparture != nil else { return }
            landscapeDepartTask?.cancel()
            landscapeDeparture = nil
            landscapeDepartRunning = false
            // 押し棒は掲示板の演出用に hubDeparture を置く。段取りが途中で
            // 2 カラムから外れたとき、消し忘れると発車表示が残る。
            hubDeparture = nil
        }
        .onChange(of: isFocusCoverPresented) { _, presented in
            if presented {
                dismissReservationModeImmediately()
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    departingTicketID = nil
                    focusedTicketID = nil
                    isPuttingBack = false
                    hubDeparture = nil
                    landscapeDeparture = nil
                    landscapeDepartRunning = false
                    landscapeDepartTask?.cancel()
                }
            } else if lastWarmedBand != currentBand {
                warmForecasts()
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            focusUndoBannerInset
                .opacity(reservationHidesChrome ? 0 : 1)
                .allowsHitTesting(!reservationHidesChrome)
                .animation(ReservationMotion.chrome, value: reservationHidesChrome)
        }
        .animation(TrainTheme.Motion.soft, value: sessionManager.focusUndoOffer?.eventID)
    }

    @ViewBuilder
    private func reservationLayer(reservations: [Ticket]) -> some View {
        if isReservationLayerMounted {
            ReservationModeLayer(
                isReserving: isReserving,
                stackTickets: stackTickets,
                reservations: reservations,
                boardFrameInCanvas: reservationBoardFrame,
                ticketSlotFramesInCanvas: ticketSlotFrames,
                deckContainerWidth: reservationDeckWidth,
                topBarTopInWindow: topBarTopInWindow,
                occupancyMarks: reservationOccupancyMarks,
                canDepart: canBoardGenerally,
                onToggleReserve: {
                    toggleReservationMode()
                },
                onReserveTicket: { ticket, position in
                    reserveTicketFromHub(ticket, at: position)
                },
                onRemoveReservation: { ticket in
                    clearReservation(ticket)
                    return stackTickets
                },
                landscapeColumns: reservationLandscapeColumns,
                canvasOriginInGlobal: reservationCanvasOriginInGlobal,
                boardFrameInGlobal: reservationBoardGlobalFrame,
                deckFrameInGlobal: reservationDeckGlobalFrame
            )
        }
    }

    /// 掲示板の発車で飛ぶ切符。ハブ本体と同じ寸法の兄弟に置き、安全領域は動かさない。
    @ViewBuilder
    private var departureFly: some View {
        if reservationLandscapeColumns == nil,
           let hubDeparture,
           let ticket = allTickets.first(where: { $0.id == hubDeparture.ticketID }),
           !boardFrameCache.rect.isNull {
            HubDepartTicketFly(
                ticket: ticket,
                departure: hubDeparture,
                boardFrame: boardFrameCache.rect,
                zoomNamespace: zoomNamespace
            )
        }
    }

    @ViewBuilder
    private var focusUndoBannerInset: some View {
        if let offer = sessionManager.focusUndoOffer, !isFocusCoverPresented {
            FocusUndoBanner(offer: offer) {
                switch offer.kind {
                case .pause:
                    try? sessionManager.undoPauseFromFocus(pauseID: offer.eventID)
                case .reestimate:
                    try? sessionManager.undoReestimate(eventID: offer.eventID)
                }
                sessionManager.focusUndoOffer = nil
            }
            .padding(.horizontal, TrainTheme.Space.lg)
            .padding(.bottom, TrainTheme.Space.sm)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    // MARK: - Portrait

    private func portraitHub(reservations: [Ticket]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TrainTheme.Space.lg) {
                VStack(alignment: .leading, spacing: TrainTheme.Space.lg) {
                    arrivalGapBanner
                    serviceBlock(reservations: reservations)
                    if !sessionManager.pausedSessions.isEmpty {
                        pausedBlock
                    }
                }
                .overlay { hubChromeDim }

                ticketsBlock
            }
            .padding(.bottom, TrainTheme.Space.xl)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .scrollClipDisabled()
        .scrollDisabled(isPresentingOnDeck || isReservationLayerMounted)
        .overlay { hubPresentOverlay() }
    }

    // MARK: - Landscape split

    private func landscapeSplitHub(servicePaneWidth: CGFloat, reservations: [Ticket]) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: TrainTheme.Space.md) {
                    arrivalGapBanner
                    serviceBlock(reservations: reservations)
                    if !sessionManager.pausedSessions.isEmpty {
                        pausedBlock
                    }
                }
                .padding(.bottom, TrainTheme.Space.lg)
            }
            .scrollDisabled(isPresentingOnDeck || isReservationLayerMounted)
            .overlay { hubChromeDim }
            .frame(width: servicePaneWidth)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(TrainTheme.platform)

            ScrollView {
                ticketsBlock
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(.bottom, TrainTheme.Space.lg)
            }
            .scrollClipDisabled()
            .scrollDisabled(isPresentingOnDeck || isReservationLayerMounted)
            .overlay { hubPresentOverlay() }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// Wide landscape: board column on the left, ticket column fixed at 402.
    /// Narrower compact heights stay on `landscapeSplitHub`.
    private func landscapeTwoColumnHub(
        columns: HubLandscapeLayout.Columns,
        reservations: [Ticket]
    ) -> some View {
        let isLandscapeLifted = focusedTicketID != nil && !isPuttingBack
        let leftShiftX = isLandscapeLifted
            ? -HubLandscapeLayout.liftedChromeShift
            : (landscapeDepartRunning ? -HubLandscapeDepartTimeline.infoLeaveShift : 0)
        return HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: TrainTheme.Space.sm) {
                    arrivalGapBanner
                    departureBoard(
                        reservations: reservations,
                        isLandscapeLifted: isLandscapeLifted || landscapeDeparture != nil,
                        leftColumnShiftX: leftShiftX,
                        onGlobalFrame: { boardGlobalFrameCache.rect = $0 }
                    )
                    .frame(width: columns.boardWidth)
                    .padding(.leading, HubLandscapeLayout.boardLeading)
                    occupancyStationSign
                        .frame(width: columns.boardWidth)
                        .padding(.leading, HubLandscapeLayout.boardLeading)
                    if !sessionManager.pausedSessions.isEmpty {
                        pausedBlock
                    }
                }
                .padding(.bottom, TrainTheme.Space.lg)
            }
            .scrollDisabled(isPresentingOnDeck || isReservationLayerMounted || landscapeDeparture != nil)
            .opacity(isLandscapeLifted ? 0 : 1)
            .animation(.easeInOut(duration: 0.18), value: isLandscapeLifted)
            .offset(x: leftShiftX)
            .animation(
                landscapeDepartRunning && !isLandscapeLifted
                    ? .timingCurve(0.5, 0, 0.8, 0.4, duration: HubLandscapeDepartTimeline.infoLeaveDuration)
                        .delay(HubLandscapeDepartTimeline.infoLeaveDelay)
                    : .timingCurve(0.4, 0, 0.6, 1, duration: 0.2),
                value: leftShiftX
            )
            .allowsHitTesting(!isLandscapeLifted && landscapeDeparture == nil)
            .accessibilityHidden(isLandscapeLifted)
            .frame(width: columns.left)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(TrainTheme.platform)

            ScrollView {
                ticketsBlock
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(.bottom, TrainTheme.Space.lg)
            }
            .scrollClipDisabled()
            .scrollDisabled(isPresentingOnDeck || isReservationLayerMounted || landscapeDeparture != nil)
            .frame(width: columns.right)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .overlay { hubPresentOverlay(landscape: columns) }
        .overlay { landscapeDepartOverlay(columns: columns) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: - Blocks

    @ViewBuilder
    private var arrivalGapBanner: some View {
        if let state = sessionManager.arrivalGapBanner, !isFocusCoverPresented {
            ArrivalGapBanner(state: state) {
                do {
                    try sessionManager.boardReservedFromHub()
                } catch {
                    errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    showError = true
                }
            } onClose: {
                sessionManager.dismissArrivalGap()
            }
            .padding(.horizontal, TrainTheme.Space.lg)
            .opacity(isReserving ? 0 : 1)
            .allowsHitTesting(!isReserving)
            .animation(ReservationMotion.chrome, value: isReserving)
        }
    }

    private func serviceBlock(reservations: [Ticket]) -> some View {
        VStack(alignment: .leading, spacing: TrainTheme.Space.sm) {
            occupancyStationSign
            departureBoard(reservations: reservations)
                .padding(.horizontal, TrainTheme.Space.md)
        }
        .padding(.top, TrainTheme.Space.sm)
    }

    private var occupancyStationSign: some View {
        HubOccupancyStationSign()
            .padding(.horizontal, TrainTheme.Space.md)
            .opacity(isReserving ? 0 : 1)
            .allowsHitTesting(!isReserving)
            .accessibilityHidden(isReserving)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                if !isReserving, height > 1, abs(serviceHeaderHeight - height) > 0.5 {
                    serviceHeaderHeight = height
                }
            }
            .frame(
                height: isReserving && serviceHeaderHeight > 1 ? serviceHeaderHeight : nil,
                alignment: .top
            )
            .animation(ReservationMotion.toggle, value: isReserving)
    }

    private func departureBoard(
        reservations: [Ticket],
        isLandscapeLifted: Bool = false,
        reserveEnabled: Bool = true,
        leftColumnShiftX: CGFloat = 0,
        onGlobalFrame: ((CGRect) -> Void)? = nil
    ) -> some View {
        HubDepartureBoard(
            reservations: reservations,
            departure: hubDeparture,
            canDepart: canBoardGenerally,
            departDisabledReason: boardDisabledReason,
            reserveEnabled: reserveEnabled,
            onDepart: {
                departFromBoard()
            },
            onRemoveReservation: { ticket in
                clearReservation(ticket)
            },
            onReserve: {
                toggleReservationMode()
            }
        )
        .background {
            GeometryReader { geo in
                Color.clear
                    .preference(
                        key: DepartureBoardFrameKey.self,
                        value: geo.frame(in: .named(HubTicketCanvas.spaceName))
                    )
                    .allowsHitTesting(false)
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            if !frame.isNull, frame.width > 1, !isReservationLayerMounted, !isLandscapeLifted, abs(leftColumnShiftX) < 0.5 {
                onGlobalFrame?(frame)
            }
        }
        .onPreferenceChange(DepartureBoardFrameKey.self) { frame in
            // 予約層と、横持ちで持ち上げたあいだは枠を固定する。左へ 28pt ずれた値を書かない。
            if !frame.isNull, !isReservationLayerMounted, !isLandscapeLifted, abs(leftColumnShiftX) < 0.5 {
                boardFrameCache.rect = frame
            }
        }
        .opacity(isReservationLayerMounted ? 0 : 1)
        .allowsHitTesting(!isReservationLayerMounted)
    }

    private var pausedBlock: some View {
        VStack(alignment: .leading, spacing: TrainTheme.Space.sm) {
            Text("停車中")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, TrainTheme.Space.lg)

            if let quiet = sessionManager.presentation.timetableQuietMessage {
                VStack(alignment: .leading, spacing: 4) {
                    Text(quiet)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if sessionManager.timetableFit().currentOccupancy?.isAdopted == true {
                        Button(TimetableCopy.unadoptThisTime) {
                            sessionManager.unadoptCurrentOccurrence()
                        }
                        .font(.footnote.weight(.semibold))
                    }
                }
                .padding(.horizontal, TrainTheme.Space.lg)
            }

            VStack(spacing: TrainTheme.Space.sm) {
                ForEach(sessionManager.pausedSessions, id: \.id) { session in
                    if let ticket = session.ticket {
                        pausedTicketRow(ticket: ticket, session: session)
                            .padding(.horizontal, TrainTheme.Space.md)
                            .contextMenu {
                                Button("削除", role: .destructive) {
                                    deleteTicket(ticket)
                                }
                            }
                    }
                }
            }
        }
        .opacity(isReserving ? 0 : 1)
        .allowsHitTesting(!isReserving)
        .animation(ReservationMotion.chrome, value: isReserving)
    }

    private var ticketsBlock: some View {
        VStack(alignment: .leading, spacing: TrainTheme.Space.sm) {
            Text("切符")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, TrainTheme.Space.lg)
                .opacity(isReserving ? 0 : 1)
                .allowsHitTesting(!isReserving)
                .animation(ReservationMotion.chrome, value: isReserving)

            if openTickets.isEmpty {
                ContentUnavailableView {
                    Label("切符がありません", systemImage: "tram")
                } description: {
                    Text("右上の ＋ から掃き出しましょう。")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, isCompactHeight ? 8 : 24)
                .opacity(isReserving ? 0 : 1)
                .allowsHitTesting(!isReserving)
                .animation(ReservationMotion.chrome, value: isReserving)
            } else if stackTickets.isEmpty {
                Text("未乗車の切符はありません。停車中から再乗車するか、＋ で追加してください。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, TrainTheme.Space.lg)
                    .opacity(isReserving ? 0 : 1)
                    .allowsHitTesting(!isReserving)
                    .animation(ReservationMotion.chrome, value: isReserving)
            } else {
                TicketStackView(
                    tickets: stackTickets,
                    canBoard: canBoardGenerally,
                    boardDisabledReason: boardDisabledReason,
                    focusedTicketID: $focusedTicketID,
                    hiddenTicketID: hubIssueEject?.ticketID ?? landscapeDeckHiddenID,
                    isPuttingBack: isPuttingBack,
                    onFocusTicket: { focusTicket($0) },
                    onDismissFocus: { dismissTicketFocus() },
                    onBoard: { requestBoard($0) },
                    onOpenDetail: { ticket in
                        detailTicket = ticket
                    },
                    onDelete: { deleteTicket($0) },
                    zoomNamespace: zoomNamespace,
                    landscapeDepartID: landscapeDepartRunning ? landscapeDeparture?.ticketID : nil,
                    onBoardSwiped: { ticket, x in
                        requestBoard(ticket, swipeOffsetX: x)
                    }
                )
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    if !frame.isNull, frame.width > 1, !isReservationLayerMounted, focusedTicketID == nil, landscapeDeparture == nil {
                        deckGlobalFrameCache.rect = frame
                    }
                }
                .onPreferenceChange(TicketDeckFrameKey.self) { deckFrame in
                    consumeDeckFrame(deckFrame)
                }
                .opacity(isReservationLayerMounted ? 0 : 1)
                .allowsHitTesting(!isReservationLayerMounted)
            }
        }
        .padding(.top, TrainTheme.Space.sm)
    }

    /// B の積んだ切符。押した直後から隠し、飛ぶ複製が位置を引き取る。
    private var landscapeDeckHiddenID: UUID? {
        guard let landscapeDeparture, case .deck = landscapeDeparture.source else { return nil }
        return landscapeDeparture.ticketID
    }

    @ViewBuilder
    private func landscapeDepartOverlay(columns: HubLandscapeLayout.Columns) -> some View {
        if let departure = landscapeDeparture,
           let ticket = allTickets.first(where: { $0.id == departure.ticketID }) {
            HubLandscapeDepartLayer(
                ticket: ticket,
                departure: departure,
                columns: columns,
                boardFrame: boardFrameCache.rect,
                zoomNamespace: zoomNamespace,
                canBoard: canBoardGenerally
            )
        }
    }

    /// Overlay container stays mounted; this tracks whether a ticket is still the presented identity.
    private var isPresentingOnDeck: Bool {
        focusedTicketID != nil
    }

    /// Dim + tap-to-put-back on 運行 / 停車 only. Present overlay covers the deck.
    private var hubChromeDim: some View {
        Rectangle()
            .fill(
                Color.black.opacity(
                    focusedTicketID == nil || isPuttingBack ? 0 : MarsTicketSpec.HubStack.focusDimOpacity
                )
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var presentedTicket: Ticket? {
        guard let focusedTicketID else { return nil }
        return stackTickets.first(where: { $0.id == focusedTicketID })
            ?? allTickets.first(where: { $0.id == focusedTicketID })
    }

    /// Wallet presentation: ticket flies from its slot; LED stays centered above rest.
    /// GeometryReader stays mounted so safe-area overlay unmount does not shift the scroll view.
    /// `landscape` sizes the ticket to the right column and parks the sign on the board.
    private func hubPresentOverlay(landscape: HubLandscapeLayout.Columns? = nil) -> some View {
        GeometryReader { geo in
            let overlayFrame = geo.frame(in: .named(HubTicketCanvas.spaceName))
            ZStack {
                Color.clear.ignoresSafeArea()
                if let ticket = presentedTicket {
                    let cardWidth = landscape?.right ?? geo.size.width
                    let size = presentedCardSize(overlayWidth: cardWidth, ticketID: ticket.id)
                    let slotLocal = slotRectLocal(
                        ticketID: ticket.id,
                        overlayFrame: overlayFrame,
                        overlaySize: geo.size,
                        fallbackSize: size
                    )
                    HubTicketPresentLayer(
                        ticket: ticket,
                        size: size,
                        overlaySize: geo.size,
                        landscape: landscape,
                        slotLocal: slotLocal,
                        sourceTilt: presentedTilt,
                        isPuttingBack: isPuttingBack,
                        covers: presentCovers(
                            overlayFrame: overlayFrame,
                            overlaySize: geo.size,
                            landscape: landscape
                        ),
                        canBoard: canBoardGenerally,
                        disabledReason: boardDisabledReason,
                        zoomNamespace: zoomNamespace,
                        onDismiss: { dismissTicketFocus() },
                        onHoldDragEnded: { finishPresentDrag($0, ticket: ticket) },
                        onOpenDetail: { detailTicket = ticket },
                        onBoard: { requestBoard(ticket) },
                        onDelete: { deleteTicket(ticket) },
                        isLandscapeDeparting: landscape != nil && landscapeDepartRunning
                    )
                }
            }
        }
        .allowsHitTesting(presentedTicket != nil)
        .transition(.identity)
    }

    private func slotRectLocal(
        ticketID: UUID,
        overlayFrame: CGRect,
        overlaySize: CGSize,
        fallbackSize: CGSize
    ) -> CGRect {
        let slot = ticketSlotFrames[ticketID] ?? CGRect(
            x: overlayFrame.minX + (overlaySize.width - fallbackSize.width) / 2,
            y: overlayFrame.minY + (overlaySize.height - fallbackSize.height) / 2,
            width: fallbackSize.width,
            height: fallbackSize.height
        )
        return CGRect(
            x: slot.minX - overlayFrame.minX,
            y: slot.minY - overlayFrame.minY,
            width: fallbackSize.width,
            height: fallbackSize.height
        )
    }

    /// Tickets in front of the focused one (Wallet: later index = on top).
    /// Used for fly-out and put-back so the moving ticket tucks under peeks.
    private func presentCovers(
        overlayFrame: CGRect,
        overlaySize: CGSize,
        landscape: HubLandscapeLayout.Columns? = nil
    ) -> [HubPresentCover] {
        guard let focusedTicketID,
              let focusedIndex = stackTickets.firstIndex(where: { $0.id == focusedTicketID })
        else { return [] }
        let count = stackTickets.count
        return stackTickets.enumerated().compactMap { index, ticket in
            guard index > focusedIndex else { return nil }
            let size = presentedCardSize(
                overlayWidth: landscape?.right ?? overlaySize.width,
                ticketID: ticket.id
            )
            return HubPresentCover(
                ticket: ticket,
                tilt: TicketStackLayout.tiltDegrees(index: index, count: count),
                slotLocal: slotRectLocal(
                    ticketID: ticket.id,
                    overlayFrame: overlayFrame,
                    overlaySize: overlaySize,
                    fallbackSize: size
                )
            )
        }
    }

    private var presentedTilt: Double {
        guard let focusedTicketID,
              let index = stackTickets.firstIndex(where: { $0.id == focusedTicketID })
        else { return 0 }
        return TicketStackLayout.tiltDegrees(index: index, count: stackTickets.count)
    }

    private func presentedCardSize(overlayWidth: CGFloat, ticketID: UUID) -> CGSize {
        _ = ticketID
        return TrainLayout.presentedCardSize(overlayWidth: overlayWidth)
    }

    private func finishPresentDrag(
        _ value: DragGesture.Value,
        ticket: Ticket
    ) -> TicketStackLayout.HoldRelease {
        let live = TicketStackLayout.holdOffset(rest: .zero, translation: value.translation)
        let action = TicketStackLayout.holdRelease(
            hold: live,
            translation: value.translation,
            predictedEnd: value.predictedEndTranslation,
            canBoard: canBoardGenerally
        )
        switch action {
        case .putBack:
            let flicked = hypot(value.velocity.width, value.velocity.height) > 40
                || hypot(live.width, live.height) > 12
            dismissTicketFocus(
                inertial: flicked
            )
        case .board:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            proceedBoard(ticket, heldOffset: live)
        case .snap:
            break
        }
        return action
    }

    private func consumeDeckFrame(_ deckFrame: CGRect) {
        if !deckFrame.isNull, deckFrame.width > 1 {
            slotFrameCache.deckFrame = deckFrame
        }
        let reported = TrainLayout.slotFrames(
            deckFrame: deckFrame,
            orderedIDs: stackTickets.map(\.id)
        )
        slotFrameCache.frames = reported
        if TrainLayout.shouldPublishSlotFrames(
            needsLiveFrames: focusedTicketID != nil || hubIssueEject != nil || isReservationLayerMounted,
            reported: reported,
            published: ticketSlotFrames
        ) {
            ticketSlotFrames = reported
        }
    }

    private func toggleReservationMode() {
        // 層を置いてから開く合間の押下は無視する。
        guard landscapeDeparture == nil, reservationEnterTask == nil else { return }
        if isReserving {
            exitReservationMode()
        } else {
            enterReservationMode()
        }
    }

    /// 1) 閉じた姿のまま層を置く（本物の掲示板と切符と同じ位置で、見た目は変わらない）。
    /// 2) 1 フレーム描いたあとで `isReserving` を 1 回だけ反転する。反転は 1 つのばねで全要素に伝わる。
    /// 層を置くのと反転を同じ更新に入れると、新しく出た View は変化前の姿を持たないので動かない。
    private func enterReservationMode() {
        reservationExitTask?.cancel()
        reservationExitTask = nil
        if focusedTicketID != nil {
            focusedTicketID = nil
            isPuttingBack = false
        }
        let now = Date()
        reservationOccupancyMarks = TimetableFit.occupancyMarks(
            fit: sessionManager.timetableFit(at: now),
            now: now
        )
        let currentSlots = recomputedSlotFrames()
        var instant = Transaction()
        instant.animation = nil
        withTransaction(instant) {
            ticketSlotFrames = currentSlots
            reservationBoardFrame = boardFrameCache.rect
            reservationBoardGlobalFrame = boardGlobalFrameCache.rect
            reservationDeckGlobalFrame = deckGlobalFrameCache.rect
            reservationDeckWidth = slotFrameCache.deckFrame.width
            isReservationLayerMounted = true
        }
        reservationEnterTask?.cancel()
        reservationEnterTask = Task { @MainActor in
            // 層が最初の 1 フレームを描くまで待つ（60Hz で 2 フレーム強）。
            try? await Task.sleep(for: .milliseconds(40))
            guard !Task.isCancelled else { return }
            reservationEnterTask = nil
            guard isReservationLayerMounted else { return }
            withAnimation(ReservationMotion.toggle) {
                isReserving = true
            }
        }
    }

    private func exitReservationMode() {
        guard isReserving else { return }
        reservationExitTask?.cancel()
        ticketSlotFrames = recomputedSlotFrames()
        reservationBoardFrame = boardFrameCache.rect
        reservationBoardGlobalFrame = boardGlobalFrameCache.rect
        reservationDeckGlobalFrame = deckGlobalFrameCache.rect
        reservationDeckWidth = slotFrameCache.deckFrame.width
        withAnimation(ReservationMotion.toggle) {
            isReserving = false
        }
        reservationExitTask = Task { @MainActor in
            // ばね（response 0.36）が収まってから層を外す。
            try? await Task.sleep(for: .milliseconds(520))
            guard !Task.isCancelled, !isReserving else { return }
            var instant = Transaction()
            instant.animation = nil
            withTransaction(instant) {
                isReservationLayerMounted = false
            }
        }
    }

    private func dismissReservationModeImmediately() {
        guard isReserving || isReservationLayerMounted else { return }
        reservationExitTask?.cancel()
        reservationExitTask = nil
        reservationEnterTask?.cancel()
        reservationEnterTask = nil
        var instant = Transaction()
        instant.animation = nil
        withTransaction(instant) {
            isReserving = false
            isReservationLayerMounted = false
        }
    }

    private func recomputedSlotFrames() -> [UUID: CGRect] {
        if !slotFrameCache.deckFrame.isNull, slotFrameCache.deckFrame.width > 1 {
            let frames = TrainLayout.slotFrames(
                deckFrame: slotFrameCache.deckFrame,
                orderedIDs: stackTickets.map(\.id)
            )
            slotFrameCache.frames = frames
            return frames
        }
        return slotFrameCache.frames
    }

    private func reserveTicketFromHub(_ ticket: Ticket, at position: Int) -> ReservationFlowModel.ReserveAttemptResult {
        do {
            try sessionManager.reserveNextRide(ticket: ticket, via: .hub, at: position)
            return .reserved
        } catch let error as SessionError where error == .nextRideQueueFull {
            return .full
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            showError = true
            return .failed
        }
    }

    private func focusTicket(_ id: UUID) {
        guard landscapeDeparture == nil, focusedTicketID != id, !isPuttingBack else { return }
        var insert = Transaction()
        insert.animation = nil
        withTransaction(insert) {
            isPuttingBack = false
            ticketSlotFrames = slotFrameCache.frames
            focusedTicketID = id
        }
    }

    private func requestBoard(_ ticket: Ticket, swipeOffsetX: CGFloat = 0) {
        guard landscapeDeparture == nil else { return }
        guard canBoardGenerally else { return }
        proceedBoard(ticket, swipeOffsetX: swipeOffsetX)
    }

    /// 掲示板の発車。先発の切符が出てきて右へ飛ぶ。
    /// 飛び始めた時点で乗車を始める（スワイプの proceedBoard と同じ）。
    private func departFromBoard() {
        guard landscapeDeparture == nil,
              hubDeparture == nil,
              canBoardGenerally,
              !isReservationLayerMounted,
              let ticket = sessionManager.reservedNextTicket()
        else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let ticketID = ticket.id
        let startedAt = Date()
        hubDeparture = HubDeparture(ticketID: ticketID, startedAt: startedAt)
        if reservationLandscapeColumns != nil {
            startLandscapeDeparture(ticket: ticket, source: .board, startedAt: startedAt)
            return
        }
        hubDepartureTask?.cancel()
        hubDepartureTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(HubDepartTimeline.fly))
            guard !Task.isCancelled, hubDeparture?.ticketID == ticketID else { return }
            // 現れてから飛ぶまでのあいだに予約が変わったら、乗車は始めない。
            guard let head = sessionManager.reservedNextTicket(), head.id == ticketID else {
                hubDeparture = nil
                return
            }
            // スワイプの proceedBoard と同じく、飛ぶ切符をズームの起点にして乗車を始める。
            ticketMotion.zoomSourceID = head.id
            do {
                try sessionManager.board(ticket: head)
            } catch let error as SessionError where error == .pauseLimitReached {
                ticketMotion.zoomSourceID = nil
                hubDeparture = nil
                pendingBoardTicket = head
                showPauseLimitSheet = true
                return
            } catch {
                ticketMotion.zoomSourceID = nil
                hubDeparture = nil
                errorMessage = error.localizedDescription
                showError = true
                return
            }
            // 乗車の画面が開けば消える。開かないときの後始末。
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, hubDeparture?.ticketID == ticketID else { return }
            hubDeparture = nil
        }
    }

    private func proceedBoard(
        _ ticket: Ticket,
        heldOffset: CGSize = .zero,
        swipeOffsetX: CGFloat = 0
    ) {
        guard landscapeDeparture == nil else { return }
        if reservationLandscapeColumns != nil {
            let source: HubLandscapeDeparture.Source
            if focusedTicketID == ticket.id {
                source = .held(offset: heldOffset)
            } else if let slot = slotFrameCache.frames[ticket.id] ?? ticketSlotFrames[ticket.id] {
                let index = stackTickets.firstIndex(where: { $0.id == ticket.id }) ?? 0
                source = .deck(
                    center: CGPoint(x: slot.midX + swipeOffsetX, y: slot.midY),
                    tiltDegrees: TicketStackLayout.tiltDegrees(
                        index: index,
                        count: stackTickets.count
                    )
                )
            } else {
                source = .held(offset: .zero)
            }
            startLandscapeDeparture(ticket: ticket, source: source)
            return
        }
        ticketMotion.zoomSourceID = ticket.id
        departingTicketID = ticket.id
        board(ticket)
    }

    private func startLandscapeDeparture(
        ticket: Ticket,
        source: HubLandscapeDeparture.Source,
        startedAt: Date = Date()
    ) {
        let departure = HubLandscapeDeparture(
            ticketID: ticket.id,
            source: source,
            startedAt: startedAt
        )
        landscapeDeparture = departure
        let lead = HubLandscapeDepartTimeline.lead(for: source)
        if lead == 0 {
            landscapeDepartRunning = true
        }
        let ticketID = ticket.id
        let signAlreadyShown: Bool
        if case .held = source {
            signAlreadyShown = true
        } else {
            signAlreadyShown = false
        }
        landscapeDepartTask?.cancel()
        landscapeDepartTask = Task { @MainActor in
            if lead > 0 {
                let leadWait = departure.startedAt.addingTimeInterval(lead).timeIntervalSinceNow
                if leadWait > 0 {
                    try? await Task.sleep(for: .seconds(leadWait))
                }
                guard !Task.isCancelled, landscapeDeparture?.ticketID == ticketID else { return }
                landscapeDepartRunning = true
            }
            let flyAt = departure.startedAt.addingTimeInterval(
                lead + HubLandscapeDepartTimeline.flyStart(signAlreadyShown: signAlreadyShown)
            )
            let flyWait = flyAt.timeIntervalSinceNow
            if flyWait > 0 {
                try? await Task.sleep(for: .seconds(flyWait))
            }
            guard !Task.isCancelled, landscapeDeparture?.ticketID == ticketID else { return }
            await commitLandscapeBoard(ticket: ticket, source: source)
        }
    }

    private func commitLandscapeBoard(
        ticket: Ticket,
        source: HubLandscapeDeparture.Source
    ) async {
        switch source {
        case .board:
            await commitLandscapeBoardFromBoard(ticketID: ticket.id)
        case .held, .deck:
            await commitLandscapeBoardFromHand(ticket: ticket)
        }
    }

    /// A と B。飛び始めに乗車を始める。失敗したときは段取りをアニメーションで畳む。
    private func commitLandscapeBoardFromHand(ticket: Ticket) async {
        let ticketID = ticket.id
        ticketMotion.zoomSourceID = ticketID
        departingTicketID = ticketID
        board(ticket)
        guard ticketMotion.zoomSourceID == ticketID else {
            withAnimation {
                landscapeDeparture = nil
                landscapeDepartRunning = false
            }
            return
        }
        try? await Task.sleep(for: .seconds(2))
        guard !Task.isCancelled, landscapeDeparture?.ticketID == ticketID else { return }
        withAnimation {
            landscapeDeparture = nil
            landscapeDepartRunning = false
        }
    }

    /// C。掲示板の押し棒のあと、今の departFromBoard と同じ順で乗車する。
    private func commitLandscapeBoardFromBoard(ticketID: UUID) async {
        guard let head = sessionManager.reservedNextTicket(), head.id == ticketID else {
            hubDeparture = nil
            landscapeDeparture = nil
            landscapeDepartRunning = false
            return
        }
        ticketMotion.zoomSourceID = head.id
        do {
            try sessionManager.board(ticket: head)
        } catch let error as SessionError where error == .pauseLimitReached {
            ticketMotion.zoomSourceID = nil
            hubDeparture = nil
            landscapeDeparture = nil
            landscapeDepartRunning = false
            pendingBoardTicket = head
            showPauseLimitSheet = true
            return
        } catch {
            ticketMotion.zoomSourceID = nil
            hubDeparture = nil
            landscapeDeparture = nil
            landscapeDepartRunning = false
            errorMessage = error.localizedDescription
            showError = true
            return
        }
        try? await Task.sleep(for: .seconds(2))
        guard !Task.isCancelled, landscapeDeparture?.ticketID == ticketID else { return }
        hubDeparture = nil
        landscapeDeparture = nil
        landscapeDepartRunning = false
    }

    private func dismissTicketFocus(inertial: Bool = false) {
        guard landscapeDeparture == nil, focusedTicketID != nil, !isPuttingBack else { return }
        withAnimation(inertial ? MarsTicketSpec.HubStack.putBack : MarsTicketSpec.HubStack.focus) {
            isPuttingBack = true
        } completion: {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                focusedTicketID = nil
                isPuttingBack = false
            }
        }
    }

    /// S-03: after a day change, surface shutdown (once Focus is not blocking).
    private func presentServiceEndIfNeeded() {
        guard sessionManager.needsServiceDayEndPrompt else { return }
        guard sessionManager.phase != .running, sessionManager.phase != .overtime else { return }
        if !showServiceShutdownCover {
            showServiceShutdownCover = true
        }
    }

    private func openPanelFromHub() {
        openingPanelReviewsService = OpeningPanelHubFlow.panelEntry(
            isInService: sessionManager.isInService
        ).serviceAlreadyRunning
        showOpeningPanel = true
    }

    private func clearReservation(_ ticket: Ticket) {
        do {
            try sessionManager.clearNextRideReservation(ticket: ticket)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            showError = true
        }
    }

    @ViewBuilder
    private func pausedTicketRow(ticket: Ticket, session: WorkSession) -> some View {
        HStack(spacing: TrainTheme.Space.md) {
            Button {
                detailTicket = ticket
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(ticket.title)
                        .font(TrainTheme.TypeScale.ticketTitle())
                        .lineLimit(isCompactHeight ? 2 : nil)
                        .foregroundStyle(.primary)
                    Text("残り \(formatRemaining(session))")
                        .font(TrainTheme.TypeScale.meta())
                        .foregroundStyle(TrainTheme.signalAmber)
                        .monospacedDigit()
                    if scenePhase == .active, let pausedAt = session.pausedAt {
                        TimelineView(.periodic(from: WholeSecond.scheduleStart(), by: 1)) { timeline in
                            if let label = PauseInputCopy.gauge(
                                elapsed: timeline.date.timeIntervalSince(WholeSecond.floor(pausedAt))
                            ) {
                                Text(label)
                                    .font(TrainTheme.TypeScale.meta())
                                    .foregroundStyle(TrainTheme.signalAmber)
                                    .monospacedDigit()
                            }
                        }
                    }
                    SignalBadge(kind: .paused)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            Button("再乗車") {
                requestBoard(ticket)
            }
            .buttonStyle(.borderedProminent)
            .tint(TrainTheme.rail)
            .matchedTransitionSource(id: ticket.id, in: zoomNamespace)
            .disabled(!canBoardGenerally)
            .accessibilityHint(canBoardGenerally ? "停車中の切符を再開します" : boardDisabledReason)
        }
        .padding(TrainTheme.Space.md)
        .background(TrainTheme.surface, in: RoundedRectangle(cornerRadius: TrainTheme.Radius.control, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private func board(_ ticket: Ticket) {
        do {
            try sessionManager.board(ticket: ticket)
        } catch let error as SessionError where error == .pauseLimitReached {
            departingTicketID = nil
            ticketMotion.zoomSourceID = nil
            pendingBoardTicket = ticket
            showPauseLimitSheet = true
        } catch {
            departingTicketID = nil
            ticketMotion.zoomSourceID = nil
            errorMessage = error.localizedDescription
            showError = true
        }
    }

    private func deleteTicket(_ ticket: Ticket) {
        let title = ticket.title
        let record = DeletionUndo.captureTicket(ticket)
        do {
            try sessionManager.deleteTicket(ticket)
            undoCenter.offer(message: DeletionUndo.bannerMessage(ticketTitle: title)) {
                withAnimation {
                    do {
                        try sessionManager.restoreDeletedTicket(record)
                    } catch {
                        errorMessage = error.localizedDescription
                        showError = true
                    }
                }
            }
        } catch {
            errorMessage = error.localizedDescription
            showError = true
        }
    }

    private func formatRemaining(_ session: WorkSession) -> String {
        let remaining = WholeSecond.countdownSeconds(session.remainingSeconds(at: .now))
        let prefix = remaining < 0 ? "超過 " : ""
        return prefix + ClockTime.mmss(remaining)
    }
}

#Preview("運行中・未乗車") {
    HubPreviewSeed.hubView(scenario: .inService)
}

#Preview("停車あり") {
    HubPreviewSeed.hubView(scenario: .inServiceWithPause)
}

#Preview("運行前") {
    HubPreviewSeed.hubView(scenario: .backlogIdle)
}

#Preview("空のホーム") {
    HubPreviewSeed.hubView(scenario: .empty)
}
