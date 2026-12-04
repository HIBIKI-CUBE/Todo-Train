//
//  TicketStampBundleDeckView.swift
//  Todo train
//
//  たたんだ扇は帯の隅。触れた瞬間に弧へ開き、指を離すと畳む。
//

import SwiftUI
import UIKit
import TodoTrainTicketUI

enum TicketStampBundleDeckStyle {
    /// 運行終了。たたんだ帯はタイムラインの下。開くと前面に重なる。
    case shutdown
    /// 履歴 1 日。触れると原寸の扇に開き、弧をなぞってめくり、離すと畳む。
    case historyStrip
}

struct TicketStampBundleSpreadPreference: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct TicketStampBundleDeckView: View {
    var stamps: [TicketStampBundleAssembly.Stamp]
    @Binding var focusIndex: Int
    var style: TicketStampBundleDeckStyle
    var dayBoundaries: Set<Int> = []
    /// 指が乗っているあいだ true。履歴の日送りを止める。
    var bundleTouching: Binding<Bool> = .constant(false)
    /// スクショ用。指定した spread で止める。
    var pinnedSpread: CGFloat? = nil
    /// スクショ用。0 が最古、1 が最新。
    var pinnedFocusUnit: CGFloat? = nil
    /// スクショ用。開いた扇の指の縦位置。0 が上端、1 が下端。
    var pinnedFingerS: CGFloat? = nil
    /// 開閉の録画用。開いて、最古までなぞって、最新側へなぞって、畳む。
    var playsSpreadDemo: Bool = false
    /// 画面内の上見出し。ナビゲーションバーは安全領域の上端に含める。
    var topObstacle: CGFloat = 0
    /// 画面内の下ボタン。タブバーは安全領域の下端に含める。
    var bottomObstacle: CGFloat = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var spread: CGFloat = 0
    /// 開閉の目標。途中の位置は `FanCardMotionEffect` が補間する。body では読まない。
    @State private var isFanOpen = false
    @State private var spreadDrive: SpreadDrive = .uniform
    @State private var motionGeneration = 0
    @State private var focusPosition: CGFloat = 0
    @State private var liftedFocus: CGFloat = 0
    @State private var fanSession = TicketStampBundleFanSession.closed
    @State private var selectionPulse = 0
    @State private var boundaryPulse = 0
    @State private var fanOpenPulse = 0
    @State private var fanRotationOffset: Double = 0
    @State private var touch = TouchTracking()
    /// `ignoresSafeArea` の GeometryReader は下端を 0 にする。UIKit の値を使う。
    @State private var safeInsets = EdgeInsets()
    @State private var didMeasureSafeArea = false
    /// 開いた配置とたたんだ配置。容器の大きさと枚数が同じあいだは再利用する。
    @State private var endpointCache = FanEndpointCache()
    @GestureState private var isTouching = false

    private static let fanCoordinateSpace = "ticketStampBundleFan"

    private var renderedSpread: CGFloat {
        if playsSpreadDemo { return spread }
        if let pinnedSpread {
            return min(1, max(0, pinnedSpread))
        }
        return spread
    }

    private var gesturesEnabled: Bool {
        pinnedSpread == nil && pinnedFocusUnit == nil && !playsSpreadDemo
    }

    var body: some View {
        GeometryReader { geo in
            let screen = makeScreen(geo)
            fanStack(screen: screen)
                .background {
                    TicketStampBundleSafeAreaProbe { insets in
                        if insets != safeInsets {
                            safeInsets = insets
                        }
                        if !didMeasureSafeArea {
                            didMeasureSafeArea = true
                        }
                    }
                }
        }
        .onAppear(perform: alignFocus)
        .onChange(of: stampIDs) { _, _ in
            focusIndex = min(focusIndex, max(0, stamps.count - 1))
            endSession(.bundleChanged, animated: false)
        }
        .onChange(of: focusIndex) { _, newValue in
            guard !touch.active, pinnedFocusUnit == nil else { return }
            let target = CGFloat(newValue)
            guard abs(focusPosition - target) > 1.2 else { return }
            let animation: Animation = reduceMotion
                ? .easeInOut(duration: 0.15)
                : .interactiveSpring(
                    response: TicketStampBundleLayout.liftSpringResponse,
                    dampingFraction: TicketStampBundleLayout.liftSpringDamping
                )
            withAnimation(animation) {
                focusPosition = target
                liftedFocus = target
            }
        }
        .onChange(of: isTouching) { _, touching in
            bundleTouching.wrappedValue = touching
            guard !touching else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(50))
                guard touch.active else { return }
                if touch.pendingRelease != nil {
                    commitRelease()
                } else {
                    touch.active = false
                    endSession(.cancelled, animated: true)
                }
            }
        }
        .onDisappear {
            bundleTouching.wrappedValue = false
            endSession(.disappeared, animated: false)
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase != .active else { return }
            bundleTouching.wrappedValue = false
            endSession(.sceneInactive, animated: false)
        }
        .task {
            await playSpreadDemoIfNeeded()
        }
        .sensoryFeedback(.selection, trigger: selectionPulse)
        .sensoryFeedback(.impact(weight: .medium, intensity: 0.9), trigger: boundaryPulse)
        .sensoryFeedback(.impact(weight: .light, intensity: 1), trigger: fanOpenPulse)
        .accessibilityElement(children: .contain)
        .accessibilityValue(stamps.isEmpty ? "" : "\(focusIndex + 1)枚目、全\(stamps.count)枚")
        .modifier(DeckSwipeHint(enabled: style != .historyStrip))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                stepFocus(by: 1, haptic: true)
            case .decrement:
                stepFocus(by: -1, haptic: true)
            default:
                break
            }
        }
        .preference(key: TicketStampBundleSpreadPreference.self, value: renderedSpread)
        .accessibilityIdentifier(renderedSpread > 0.85 ? "ticket-stamp-bundle-open" : "ticket-stamp-bundle")
    }

    private var stampIDs: [UUID] {
        stamps.map(\.sessionID)
    }

    private func makeScreen(_ geo: GeometryProxy) -> TicketStampBundleLayout.Screen {
        TicketStampBundleLayout.Screen(
            width: geo.size.width,
            height: geo.size.height,
            safeTop: safeInsets.top,
            safeLeading: safeInsets.leading,
            safeTrailing: safeInsets.trailing,
            safeBottom: safeInsets.bottom,
            topObstacle: topObstacle,
            bottomObstacle: bottomObstacle,
            hubColumnWidth: TicketStampBundleLayout.hubColumnWidth(
                containerWidth: geo.size.width,
                compactHeight: verticalSizeClass == .compact
            )
        )
    }

    private func fanStack(screen: TicketStampBundleLayout.Screen) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .allowsHitTesting(false)
            interactiveFan(screen: screen)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .coordinateSpace(name: Self.fanCoordinateSpace)
        .opacity(didMeasureSafeArea ? 1 : 0)
    }

    @ViewBuilder
    private func interactiveFan(screen: TicketStampBundleLayout.Screen) -> some View {
        if gesturesEnabled {
            fanBody(screen: screen)
                .simultaneousGesture(fanGesture(screen: screen))
        } else {
            fanBody(screen: screen)
        }
    }

    @ViewBuilder
    private func fanBody(screen: TicketStampBundleLayout.Screen) -> some View {
        if reduceMotion, pinnedSpread == nil, !playsSpreadDemo {
            ZStack {
                fanLayer(spread: 0, screen: screen, live: false)
                    .opacity(isFanOpen ? 0 : 1)
                fanLayer(spread: 1, screen: screen, live: false)
                    .opacity(isFanOpen ? 1 : 0)
            }
            .animation(.easeInOut(duration: 0.15), value: isFanOpen)
        } else {
            fanLayer(
                spread: renderedSpread,
                screen: screen,
                live: gesturesEnabled && !reduceMotion
            )
        }
    }

    private func fanLayer(
        spread: CGFloat,
        screen: TicketStampBundleLayout.Screen,
        live: Bool
    ) -> some View {
        let count = max(stamps.count, 1)
        let ends = endpointCache.endpoints(count: count, screen: screen)
        let placement = TicketStampBundleLayout.interpolatedPlacement(
            spread: spread,
            from: ends.closed,
            to: ends.opened
        )
        let rotationOffset = live
            ? fanRotationOffset
            : effectiveFanRotationOffset(spread: spread, screen: screen, count: count, open: ends.opened)
        let focus = shownFocus
        let cullWithOpenPose = live
            ? (isFanOpen || spreadDrive != .uniform)
            : spread > 0.001
        let visibilityPlacement = cullWithOpenPose ? ends.opened : placement
        let visibilityRotation = cullWithOpenPose ? fanRotationOffset : rotationOffset
        let openTicket = ends.opened.ticket
        let rasterScale = openTicket.width / TicketStampBundleLayout.baseWidth
        return ZStack(alignment: .topLeading) {
            ForEach(Array(stamps.enumerated()), id: \.element.id) { index, stamp in
                let isDrawn = !cullWithOpenPose
                    || TicketStampBundleLayout.isDrawnOnPhysicalScreen(
                        index: index,
                        count: count,
                        focus: focus,
                        placement: visibilityPlacement,
                        screen: screen,
                        rotationOffsetDegrees: visibilityRotation
                    )
                let lift = TicketStampBundleLayout.lift(index: index, focus: focus)
                let inFront = TicketStampBundleLayout.liftsToFront(
                    index: index,
                    focus: focus,
                    count: count
                )
                let ticketFace = StampedMarsTicketFace(
                    stamp: stamp,
                    scale: rasterScale,
                    showsLogLines: style == .historyStrip && inFront
                )
                let face = ticketFace
                    .frame(width: openTicket.width, height: openTicket.height, alignment: .bottom)
                    .drawingGroup()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(ticketFace.accessibilityLabelText)
                if live, isDrawn {
                    // 影は平坦化した券面の外。変形の前に一度だけかけ、静止時の見た目が元の半径になるよう目標の縮尺で割る。
                    let targetWidth = isFanOpen ? ends.opened.ticket.width : ends.closed.ticket.width
                    let targetScale = max(targetWidth / max(openTicket.width, 1), 0.05)
                    let focusScale = TicketStampBundleLayout.liftFocusScale(for: lift)
                    let shadowScale = targetScale * max(focusScale, 0.05)
                    face
                        .shadow(
                            color: .black.opacity(0.10 + 0.14 * lift),
                            radius: (2 + 6 * lift) / shadowScale,
                            y: (1 + 3 * lift) / shadowScale
                        )
                        .modifier(
                            FanCardMotionEffect(
                                progress: isFanOpen ? 1 : 0,
                                rotation: rotationOffset,
                                lift: lift,
                                index: index,
                                count: count,
                                closed: ends.closed,
                                opened: ends.opened
                            )
                        )
                        .animation(cardOpenAnimation(index: index, count: count), value: isFanOpen)
                        .accessibilityAddTraits(inFront ? .isSelected : [])
                        .zIndex(
                            (inFront ? 1_000 : 0) + TicketStampBundleLayout.stackRank(index: index)
                        )
                } else if isDrawn {
                    let ticket = placement.ticket
                    let sizeScale = ticket.width / max(openTicket.width, 1)
                    let pull = TicketStampBundleLayout.liftOffset(
                        index: index,
                        focus: focus,
                        count: count,
                        placement: placement,
                        safeRect: screen.safeRect,
                        rotationOffsetDegrees: rotationOffset
                    )
                    let angle = TicketStampBundleLayout.angle(
                        index: index,
                        count: count,
                        step: placement.step
                    ) - rotationOffset
                    face
                        .scaleEffect(sizeScale, anchor: .bottom)
                        .frame(width: ticket.width, height: ticket.height, alignment: .bottom)
                        .rotationEffect(
                            .degrees(angle),
                            anchor: UnitPoint(
                                x: placement.pivot.x / max(ticket.width, 1),
                                y: placement.pivot.y / max(ticket.height, 1)
                            )
                        )
                        .offset(x: pull.width, y: pull.height)
                        .scaleEffect(TicketStampBundleLayout.liftFocusScale(for: lift))
                        .shadow(
                            color: .black.opacity(0.10 + 0.14 * lift),
                            radius: 2 + 6 * lift,
                            y: 1 + 3 * lift
                        )
                        .accessibilityAddTraits(inFront ? .isSelected : [])
                        .offset(x: placement.frontOrigin.x, y: placement.frontOrigin.y)
                        .zIndex(
                            (inFront ? 1_000 : 0) + TicketStampBundleLayout.stackRank(index: index)
                        )
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func cardOpenAnimation(index: Int, count: Int) -> Animation? {
        switch spreadDrive {
        case .opening:
            let delay = TicketStampBundleLayout.openStaggerDelay(index: index, count: count)
            return .timingCurve(
                0.42,
                0,
                0.58,
                1,
                duration: TicketStampBundleLayout.openStaggerMotionDuration
            )
            .delay(delay)
        case .closing:
            return .spring(
                response: TicketStampBundleLayout.closeSpringResponse,
                dampingFraction: TicketStampBundleLayout.closeSpringDamping
            )
        case .settling:
            return .spring(
                response: TicketStampBundleLayout.openSpringResponse,
                dampingFraction: TicketStampBundleLayout.openSpringDamping
            )
        case .uniform:
            return nil
        }
    }

    private var shownFocus: CGFloat {
        guard !stamps.isEmpty else { return 0 }
        if let pinnedFocusUnit {
            let newest = CGFloat(stamps.count - 1)
            return min(1, max(0, pinnedFocusUnit)) * newest
        }
        return liftedFocus
    }

    private func effectiveFanRotationOffset(
        spread: CGFloat,
        screen: TicketStampBundleLayout.Screen,
        count: Int,
        open: TicketStampBundleLayout.Placement
    ) -> Double {
        guard spread > 0.001 else { return 0 }
        if let pinnedFingerS {
            let overflow = TicketStampBundleLayout.overflowAngle(
                count: count,
                placement: open,
                safeRect: screen.safeRect
            )
            let s = min(1, max(0, pinnedFingerS))
            return overflow * (1 - Double(s))
        }
        return fanRotationOffset * Double(TicketStampBundleLayout.unit(spread))
    }

    private func fanGesture(screen: TicketStampBundleLayout.Screen) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.fanCoordinateSpace))
            .updating($isTouching) { _, state, _ in
                state = true
            }
            .onChanged { value in
                handleTouchChange(value, screen: screen)
            }
            .onEnded { value in
                touch.pendingRelease = ReleaseSample(
                    translation: value.translation,
                    duration: Date().timeIntervalSince(touch.startedAt)
                )
                if !isTouching {
                    commitRelease()
                }
            }
    }

    private func handleTouchChange(
        _ value: DragGesture.Value,
        screen: TicketStampBundleLayout.Screen
    ) {
        let beginning = !touch.active
        if beginning {
            touch.active = true
            touch.startedAt = Date()
            touch.startFocus = focusPosition
            touch.axis = nil
            touch.pendingRelease = nil
            touch.didOpenHaptic = false
            touch.didAnimateOpen = false
            touch.deferFirstSample = true
            bundleTouching.wrappedValue = true
            fanSession = TicketStampBundleFanSession.reduce(fanSession, .touchBegan)
            // 指の位置は次のターンで渡す。同じ更新に入れると開くアニメーションが打ち消される。
            openFan()
        } else {
            fanSession = TicketStampBundleFanSession.reduce(fanSession, .moved)
        }

        let count = max(stamps.count, 1)
        let next: CGFloat
        var rotationOffset: Double = 0
        switch style {
        case .historyStrip:
            let openPlacement = endpointCache.endpoints(count: count, screen: screen).opened
            let overflow = TicketStampBundleLayout.overflowAngle(
                count: count,
                placement: openPlacement,
                safeRect: screen.safeRect
            )
            rotationOffset = TicketStampBundleLayout.rotationOffset(
                overflowAngle: overflow,
                fingerY: value.location.y,
                safeRect: screen.safeRect
            )
            next = TicketStampBundleLayout.focus(
                at: value.location,
                placement: openPlacement,
                count: count,
                rotationOffset: rotationOffset
            )
        case .shutdown:
            let dx = value.translation.width
            let dy = value.translation.height
            if touch.axis == nil, hypot(dx, dy) >= TicketStampBundleGesture.axisDecisionDistance {
                touch.axis = abs(dx) >= abs(dy) ? .horizontal : .vertical
            }
            guard touch.axis == .horizontal else { return }
            next = TicketStampBundleLayout.focus(
                start: touch.startFocus,
                translation: dx,
                travelPerCard: TicketStampBundleLayout.travelPerCard(
                    viewportWidth: screen.width,
                    count: stamps.count
                ),
                count: stamps.count
            )
        }

        let previous = focusPosition
        let applyFinger = {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                if self.style == .historyStrip {
                    self.fanRotationOffset = rotationOffset
                }
                self.focusPosition = next
                self.focusIndex = Int(next.rounded())
            }
            if self.reduceMotion {
                self.liftedFocus = next
            } else {
                withAnimation(
                    .interactiveSpring(
                        response: TicketStampBundleLayout.liftSpringResponse,
                        dampingFraction: TicketStampBundleLayout.liftSpringDamping
                    )
                ) {
                    self.liftedFocus = next
                }
            }
            self.pulseCrossings(from: previous, to: next)
        }
        if beginning {
            Task { @MainActor in
                guard touch.deferFirstSample, touch.active else { return }
                touch.deferFirstSample = false
                applyFinger()
            }
        } else {
            touch.deferFirstSample = false
            applyFinger()
        }
    }

    private func commitRelease() {
        guard touch.active else { return }
        touch.active = false
        let sample = touch.pendingRelease
        touch.pendingRelease = nil
        let axis = sessionAxis(for: sample)
        fanSession = TicketStampBundleFanSession.reduce(fanSession, .ended(axis))
        collapseFan(animated: true)
    }

    private func sessionAxis(for sample: ReleaseSample?) -> TicketStampBundleFanSession.Axis {
        guard let sample else { return .undecided }
        switch TicketStampBundleGesture.classify(
            dx: Double(sample.translation.width),
            dy: Double(sample.translation.height),
            duration: sample.duration
        ) {
        case .horizontal:
            return .horizontal
        case .vertical:
            return .vertical
        case .tap, .pending:
            return .undecided
        }
    }

    private func endSession(_ event: TicketStampBundleFanSession.Event, animated: Bool) {
        touch.active = false
        touch.pendingRelease = nil
        fanSession = TicketStampBundleFanSession.reduce(fanSession, event)
        collapseFan(animated: animated)
    }

    private func alignFocus() {
        guard !stamps.isEmpty else { return }
        let newest = stamps.count - 1
        let initial: CGFloat
        if let pinnedFocusUnit {
            initial = min(1, max(0, pinnedFocusUnit)) * CGFloat(newest)
        } else {
            initial = CGFloat(min(max(0, focusIndex), newest))
        }
        focusIndex = Int(initial.rounded())
        focusPosition = initial
        liftedFocus = initial
    }

    private func openFan() {
        guard pinnedSpread == nil, !playsSpreadDemo else { return }
        if !touch.didOpenHaptic {
            touch.didOpenHaptic = true
            fanOpenPulse += 1
        }
        guard !touch.didAnimateOpen else { return }
        guard !isFanOpen || spreadDrive == .closing || spreadDrive == .settling else { return }
        touch.didAnimateOpen = true

        if reduceMotion {
            motionGeneration += 1
            spreadDrive = .uniform
            withAnimation(.easeInOut(duration: 0.15)) {
                isFanOpen = true
                spread = 1
            }
            return
        }

        let count = max(stamps.count, 1)
        // 閉じきっているときだけ手前から時差で開く。途中で触り直したときは一括で開く。
        let stagger = spreadDrive == .uniform && !isFanOpen
        motionGeneration += 1
        let generation = motionGeneration
        spreadDrive = stagger ? .opening : .settling
        isFanOpen = true
        spread = 1
        let finish = stagger
            ? TicketStampBundleLayout.openStaggerFinish(count: count) + 0.05
            : 0.5
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(finish + 0.05))
            guard motionGeneration == generation else { return }
            guard isFanOpen else { return }
            guard spreadDrive == .opening || spreadDrive == .settling else { return }
            spreadDrive = .uniform
        }
    }

    private func collapseFan(animated: Bool) {
        guard pinnedSpread == nil, !playsSpreadDemo else { return }
        let newest = max(0, stamps.count - 1)
        let alreadyClosed = !isFanOpen
            && spread <= 0.001
            && spreadDrive == .uniform
            && focusIndex == newest
            && abs(focusPosition - CGFloat(newest)) < 0.001
            && abs(liftedFocus - CGFloat(newest)) < 0.001
        fanSession = .closed
        guard !alreadyClosed else { return }
        motionGeneration += 1
        let generation = motionGeneration
        if reduceMotion {
            spreadDrive = .uniform
            if animated {
                withAnimation(.easeInOut(duration: 0.15)) {
                    isFanOpen = false
                    spread = 0
                    fanRotationOffset = 0
                } completion: {
                    guard motionGeneration == generation, !touch.active else { return }
                    snapFocusToNewest(newest)
                }
            } else {
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    isFanOpen = false
                    spread = 0
                    fanRotationOffset = 0
                    snapFocusToNewest(newest)
                }
            }
            return
        }
        if animated {
            spreadDrive = .closing
            isFanOpen = false
            spread = 0
            Task { @MainActor in
                try? await Task.sleep(
                    for: .seconds(TicketStampBundleLayout.closeSpringResponse + 0.2)
                )
                guard motionGeneration == generation else { return }
                guard !isFanOpen, !touch.active else { return }
                guard spreadDrive == .closing else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    spreadDrive = .uniform
                    fanRotationOffset = 0
                    snapFocusToNewest(newest)
                }
            }
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                spreadDrive = .uniform
                isFanOpen = false
                spread = 0
                fanRotationOffset = 0
                snapFocusToNewest(newest)
            }
        }
    }

    private func snapFocusToNewest(_ newest: Int) {
        focusIndex = newest
        focusPosition = CGFloat(newest)
        liftedFocus = CGFloat(newest)
    }

    private func playSpreadDemoIfNeeded() async {
        guard playsSpreadDemo, !stamps.isEmpty else { return }
        let newest = CGFloat(stamps.count - 1)
        focusPosition = newest
        liftedFocus = newest
        focusIndex = Int(newest.rounded())
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled, scenePhase == .active else { return }
        withAnimation(
            .spring(
                response: TicketStampBundleLayout.openSpringResponse,
                dampingFraction: TicketStampBundleLayout.openSpringDamping
            )
        ) {
            spread = 1
        }
        try? await Task.sleep(for: .milliseconds(700))
        guard !Task.isCancelled, scenePhase == .active else { return }
        withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) {
            focusPosition = 0
            liftedFocus = 0
            focusIndex = 0
        }
        try? await Task.sleep(for: .milliseconds(900))
        guard !Task.isCancelled, scenePhase == .active else { return }
        withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) {
            focusPosition = newest
            liftedFocus = newest
            focusIndex = Int(newest.rounded())
        }
        try? await Task.sleep(for: .milliseconds(800))
        guard !Task.isCancelled, scenePhase == .active else { return }
        withAnimation(
            .spring(
                response: TicketStampBundleLayout.closeSpringResponse,
                dampingFraction: TicketStampBundleLayout.closeSpringDamping
            )
        ) {
            spread = 0
        }
    }

    private func stepFocus(by delta: Int, haptic: Bool) {
        let next = min(max(0, focusIndex + delta), max(0, stamps.count - 1))
        guard next != focusIndex else { return }
        let previous = focusPosition
        let crossed = dayBoundaries.contains(next)
        focusIndex = next
        let animation: Animation = reduceMotion
            ? .easeInOut(duration: 0.15)
            : .interactiveSpring(
                response: TicketStampBundleLayout.liftSpringResponse,
                dampingFraction: TicketStampBundleLayout.liftSpringDamping
            )
        withAnimation(animation) {
            focusPosition = CGFloat(next)
            liftedFocus = CGFloat(next)
        }
        guard haptic else { return }
        if crossed {
            boundaryPulse += 1
            touch.lastHaptic = Date()
        } else if previous != CGFloat(next) {
            selectionPulse += 1
            touch.lastHaptic = Date()
        }
    }

    private func pulseCrossings(from start: CGFloat, to end: CGFloat) {
        for mark in TicketStampBundleGesture.crossings(from: Double(start), to: Double(end)) {
            pulseBoundaryOrSelection(mark)
        }
    }

    private func pulseBoundaryOrSelection(_ mark: Int) {
        if dayBoundaries.contains(mark) {
            boundaryPulse += 1
            touch.lastHaptic = Date()
            return
        }
        let now = Date()
        guard now.timeIntervalSince(touch.lastHaptic) >= TicketStampBundleGesture.hapticMinInterval else {
            return
        }
        selectionPulse += 1
        touch.lastHaptic = now
    }
}

private enum SpreadDrive: Equatable {
    case uniform
    case opening
    case closing
    case settling
}

/// 開閉の progress だけを補間する。指の回転や持ち上げは、進行中の時差を止めない。
private struct FanCardMotionEffect: GeometryEffect {
    var progress: CGFloat
    var rotation: Double
    var lift: CGFloat
    var index: Int
    var count: Int
    var closed: TicketStampBundleLayout.Placement
    var opened: TicketStampBundleLayout.Placement

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(
            TicketStampBundleLayout.fanCardAffine(
                progress: progress,
                rotation: rotation,
                lift: lift,
                index: index,
                count: count,
                closed: closed,
                opened: opened
            )
        )
    }
}

/// 容器の大きさと枚数が変わるまで、たたんだ配置と開いた配置を保持する。
private final class FanEndpointCache {
    private var count: Int?
    private var screen: TicketStampBundleLayout.Screen?
    private var closed: TicketStampBundleLayout.Placement?
    private var opened: TicketStampBundleLayout.Placement?

    func endpoints(
        count: Int,
        screen: TicketStampBundleLayout.Screen
    ) -> (closed: TicketStampBundleLayout.Placement, opened: TicketStampBundleLayout.Placement) {
        if count == self.count, screen == self.screen, let closed, let opened {
            return (closed, opened)
        }
        let closed = TicketStampBundleLayout.placement(spread: 0, count: count, screen: screen)
        let opened = TicketStampBundleLayout.placement(spread: 1, count: count, screen: screen)
        self.count = count
        self.screen = screen
        self.closed = closed
        self.opened = opened
        return (closed, opened)
    }
}

private struct TouchTracking {
    var active = false
    var startedAt = Date()
    var startFocus: CGFloat = 0
    var axis: TicketStampBundleFanSession.Axis?
    var pendingRelease: ReleaseSample?
    var didOpenHaptic = false
    var didAnimateOpen = false
    /// 開き始めの指位置。次の移動が先に来たら捨てる。
    var deferFirstSample = false
    var lastHaptic = Date.distantPast
}

private struct ReleaseSample {
    var translation: CGSize
    var duration: TimeInterval
}

/// 全面に広げた扇でも、タブバーやホームインジケータの内側を知る。
private struct TicketStampBundleSafeAreaProbe: UIViewRepresentable {
    var onChange: (EdgeInsets) -> Void

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.onChange = onChange
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.onChange = onChange
        uiView.report()
    }

    final class ProbeView: UIView {
        var onChange: (EdgeInsets) -> Void = { _ in }
        private var last = EdgeInsets()

        func report() {
            let next = EdgeInsets(
                top: safeAreaInsets.top,
                leading: safeAreaInsets.left,
                bottom: safeAreaInsets.bottom,
                trailing: safeAreaInsets.right
            )
            guard next != last else { return }
            last = next
            let deliver = onChange
            DispatchQueue.main.async {
                deliver(next)
            }
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            report()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }
    }
}

private struct DeckSwipeHint: ViewModifier {
    var enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.accessibilityHint(
                "右になぞると古い切符、左になぞると新しい切符です。増やすと新しい切符、減らすと古い切符です。"
            )
        } else {
            content
        }
    }
}
