//
//  TicketStampBundleLayoutTests.swift
//  Todo trainTests
//

import CoreGraphics
import Testing
import TodoTrainSync
@testable import Todo_train

@Suite("Ticket stamp bundle layout")
@MainActor
struct TicketStampBundleLayoutTests {
    @Test(.serialized) func ticketStampBundleLayoutSuite() {
        scaleIsCompactWhenFoldedAndFullWhenOpen()
        anglesMatchTheEndsOfTheSpread()
        radiusAndPivotLerpWithoutAJump()
        rearCardClearsTheNameAndTheOnTimeMarkWhenOpen()
        foldedFanStaysWithinTheBand()
        aRearPointMovesSmoothlyAsTheFanOpens()
        rightDragLowersFocusAndStaysInRange()
        liftIsFullOnFocusAndZeroOnNeighbors()
        expandedWidthMatchesHubFaceOnPortraitPhone()
        expandedHeightShrinksOnlyPastTheRatio()
        spreadInterpolatesWidthRadiusPivotAndOriginWithoutAJump()
        openFanBottomStaysAboveTheBottomObstacle()
        collapsedFanRightEdgeSitsOnTheTrailingMargin()
        frontOriginSlidesWithoutAJump()
        expandedRadiusUsesTheRatio()
        stackRankKeepsNewerTicketsAboveOlderOnes()
        angleToFocusMatchesCardsInterpolatesAndClamps()
        fingerLocationAlongArcLiftsCardUnderFinger()
        openFanLayoutSizeRotationAndClearance()
        liftOffsetDoesNotSlideHorizontallyIntoSafeRect()
        openFanMatchesHubWidthAndDrawsIntersectingCards()
        openStaggerStartsAtTheFrontAndCapsTheTotalDelay()
        interpolatedPlacementMatchesPlacementAndFanCardCorners()
    }

    private func sampleExpanded() -> CGSize {
        CGSize(width: 260, height: MarsTicketSpec.height(forWidth: 260))
    }

    func scaleIsCompactWhenFoldedAndFullWhenOpen() {
        let compact = TicketStampBundleLayout.compactTicketSize()
        let expanded = sampleExpanded()
        let folded = TicketStampBundleLayout.visualScale(compact: compact, expanded: expanded, spread: 0)
        let open = TicketStampBundleLayout.visualScale(compact: compact, expanded: expanded, spread: 1)
        let mid = TicketStampBundleLayout.visualScale(compact: compact, expanded: expanded, spread: 0.5)
        #expect(abs(folded - compact.width / expanded.width) < 0.001)
        #expect(abs(open - 1) < 0.001)
        #expect(abs(mid - (folded + open) / 2) < 0.001)
        #expect(folded < 0.55)
    }

    func anglesMatchTheEndsOfTheSpread() {
        let expanded = sampleExpanded()
        let step = TicketStampBundleLayout.expandedStepDegrees(
            ticketWidth: expanded.width,
            ticketHeight: expanded.height
        )
        #expect(step > TicketStampBundleLayout.compactStepDegrees)
        let folded = TicketStampBundleLayout.angleDegrees(depth: 2, spread: 0, expandedStep: step)
        let open = TicketStampBundleLayout.angleDegrees(depth: 2, spread: 1, expandedStep: step)
        #expect(abs(folded - 2 * TicketStampBundleLayout.compactStepDegrees) < 0.001)
        #expect(abs(open - 2 * step) < 0.001)
        #expect(TicketStampBundleLayout.angleDegrees(depth: 0, spread: 1, expandedStep: step) == 0)
        #expect(open > folded)
    }

    func radiusAndPivotLerpWithoutAJump() {
        let compact = TicketStampBundleLayout.compactTicketSize()
        let expanded = sampleExpanded()
        let radius0 = TicketStampBundleLayout.radius(
            compactWidth: compact.width,
            expandedWidth: expanded.width,
            spread: 0
        )
        let radius1 = TicketStampBundleLayout.radius(
            compactWidth: compact.width,
            expandedWidth: expanded.width,
            spread: 1
        )
        let radiusMid = TicketStampBundleLayout.radius(
            compactWidth: compact.width,
            expandedWidth: expanded.width,
            spread: 0.5
        )
        #expect(abs(radiusMid - (radius0 + radius1) / 2) < 0.01)
        #expect(radius1 > radius0 * 2)

        let pivot0 = TicketStampBundleLayout.pivot(compact: compact, expanded: expanded, spread: 0)
        let pivot1 = TicketStampBundleLayout.pivot(compact: compact, expanded: expanded, spread: 1)
        let pivotMid = TicketStampBundleLayout.pivot(compact: compact, expanded: expanded, spread: 0.5)
        #expect(abs(pivotMid.x - (pivot0.x + pivot1.x) / 2) < 0.01)
        #expect(abs(pivotMid.y - (pivot0.y + pivot1.y) / 2) < 0.01)
        #expect(pivot1.x > pivot0.x + 40)

        var previousX = pivot0.x
        var previousRadius = radius0
        for index in 1...20 {
            let spread = CGFloat(index) / 20
            let radius = TicketStampBundleLayout.radius(
                compactWidth: compact.width,
                expandedWidth: expanded.width,
                spread: spread
            )
            let pivot = TicketStampBundleLayout.pivot(compact: compact, expanded: expanded, spread: spread)
            let step = (radius1 - radius0) / 20
            #expect(radius + 0.01 >= previousRadius)
            #expect(pivot.x + 0.01 >= previousX)
            #expect(radius - previousRadius < step + 0.02)
            #expect(pivot.x - previousX < (pivot1.x - pivot0.x) / 20 + 0.02)
            previousRadius = radius
            previousX = pivot.x
        }
    }

    func rearCardClearsTheNameAndTheOnTimeMarkWhenOpen() {
        let expanded = sampleExpanded()
        let step = TicketStampBundleLayout.expandedStepDegrees(
            ticketWidth: expanded.width,
            ticketHeight: expanded.height
        )
        let radius = TicketStampBundleLayout.radius(
            compactWidth: expanded.width,
            expandedWidth: expanded.width,
            spread: 1
        )
        let name = TicketStampBundleLayout.placed(
            TicketStampBundleLayout.titleBottomLeft(ticketWidth: expanded.width),
            depth: 1,
            ticketWidth: expanded.width,
            ticketHeight: expanded.height,
            radius: radius,
            spread: 1,
            expandedStep: step
        )
        let mark = TicketStampBundleLayout.placed(
            TicketStampBundleLayout.onTimeTitleBottomCenter(
                ticketWidth: expanded.width,
                ticketHeight: expanded.height
            ),
            depth: 1,
            ticketWidth: expanded.width,
            ticketHeight: expanded.height,
            radius: radius,
            spread: 1,
            expandedStep: step
        )
        let front = CGRect(x: 0, y: 0, width: expanded.width, height: expanded.height)
        let margin = TicketStampBundleLayout.clearanceMargin(ticketHeight: expanded.height)
        #expect(TicketStampBundleLayout.isPeeking(name, front: front, margin: margin))
        #expect(TicketStampBundleLayout.isPeeking(mark, front: front, margin: margin))
    }

    func foldedFanStaysWithinTheBand() {
        let height = TicketStampBundleLayout.collapsedFanHeight
        #expect(height <= TicketStampBundleLayout.collapsedFanMax)
        #expect(height <= TicketStampBundleLayout.collapsedBandMax)
        let size = TicketStampBundleLayout.compactTicketSize()
        #expect(size.width < 160)
    }

    func aRearPointMovesSmoothlyAsTheFanOpens() {
        let compact = TicketStampBundleLayout.compactTicketSize()
        let expanded = sampleExpanded()
        let step = TicketStampBundleLayout.expandedStepDegrees(
            ticketWidth: expanded.width,
            ticketHeight: expanded.height
        )
        func namePoint(_ spread: CGFloat) -> CGPoint {
            let size = TicketStampBundleLayout.ticketSize(compact: compact, expanded: expanded, spread: spread)
            let radius = TicketStampBundleLayout.radius(
                compactWidth: compact.width,
                expandedWidth: expanded.width,
                spread: spread
            )
            return TicketStampBundleLayout.placed(
                TicketStampBundleLayout.titleBottomLeft(ticketWidth: size.width),
                depth: 1,
                ticketWidth: size.width,
                ticketHeight: size.height,
                radius: radius,
                spread: spread,
                expandedStep: step
            )
        }
        var previous = namePoint(0)
        var lowest = previous.y
        for index in 1...20 {
            let point = namePoint(CGFloat(index) / 20)
            let dx = point.x - previous.x
            let dy = point.y - previous.y
            let distance = (dx * dx + dy * dy).squareRoot()
            #expect(distance < 48)
            lowest = min(lowest, point.y)
            previous = point
        }
        #expect(namePoint(1).y < namePoint(0).y)
        #expect(lowest <= namePoint(1).y + 0.5)
    }

    func rightDragLowersFocusAndStaysInRange() {
        let travel = TicketStampBundleLayout.travelPerCard(viewportWidth: 402, count: 8)
        let older = TicketStampBundleLayout.focus(
            start: 5,
            translation: travel,
            travelPerCard: travel,
            count: 8
        )
        let newer = TicketStampBundleLayout.focus(
            start: 5,
            translation: -travel * 2,
            travelPerCard: travel,
            count: 8
        )
        let clamped = TicketStampBundleLayout.focus(
            start: 1,
            translation: 500,
            travelPerCard: travel,
            count: 8
        )
        #expect(older < 5)
        #expect(abs(older - 4) < 0.001)
        #expect(newer > 5)
        #expect(clamped == 0)
        let high = TicketStampBundleLayout.focus(
            start: 6,
            translation: -500,
            travelPerCard: travel,
            count: 8
        )
        #expect(high == 7)
    }

    func liftIsFullOnFocusAndZeroOnNeighbors() {
        #expect(TicketStampBundleLayout.lift(index: 3, focus: 3) == 1)
        #expect(TicketStampBundleLayout.lift(index: 2, focus: 3) == 0)
        #expect(TicketStampBundleLayout.lift(index: 4, focus: 3) == 0)
        #expect(abs(TicketStampBundleLayout.lift(index: 3, focus: 3.25) - 0.75) < 0.001)
    }

    func expandedWidthMatchesHubFaceOnPortraitPhone() {
        let size = TicketStampBundleLayout.expandedTicketSize(hubColumnWidth: 402, usableHeight: 800)
        let hub = TrainLayout.ticketFaceSize(containerWidth: 402)
        #expect(abs(size.width - hub.width) < 0.01)
        #expect(abs(size.width - 370) < 0.01)
        #expect(abs(size.height - hub.height) < 0.01)
    }

    func expandedHeightShrinksOnlyPastTheRatio() {
        let portrait = TicketStampBundleLayout.expandedTicketSize(hubColumnWidth: 402, usableHeight: 800)
        let natural = TrainLayout.ticketFaceSize(containerWidth: 402)
        #expect(abs(portrait.height - natural.height) < 0.01)

        let column = TicketStampBundleLayout.hubColumnWidth(containerWidth: 874, compactHeight: true)
        let landscapeNatural = TrainLayout.ticketFaceSize(containerWidth: column)
        let usable: CGFloat = 360
        let limit = usable * TicketStampBundleLayout.expandedHeightMaxRatio
        #expect(landscapeNatural.height > limit)
        let fitted = TicketStampBundleLayout.expandedTicketSize(
            hubColumnWidth: column,
            usableHeight: usable
        )
        #expect(fitted.height <= limit + 0.5)
        #expect(fitted.height > limit - 1.5)
        #expect(fitted.width < landscapeNatural.width)
    }

    func spreadInterpolatesWidthRadiusPivotAndOriginWithoutAJump() {
        let screen = portraitScreen()
        let count = 8
        var previous = TicketStampBundleLayout.placement(spread: 0, count: count, screen: screen)
        for index in 1...20 {
            let spread = CGFloat(index) / 20
            let place = TicketStampBundleLayout.placement(spread: spread, count: count, screen: screen)
            let widthStep = (place.ticket.width - previous.ticket.width)
            let radiusStep = place.radius - previous.radius
            let pivotStep = place.pivot.x - previous.pivot.x
            let originStep = hypot(
                place.frontOrigin.x - previous.frontOrigin.x,
                place.frontOrigin.y - previous.frontOrigin.y
            )
            #expect(widthStep >= -0.01)
            #expect(radiusStep >= -0.01)
            #expect(pivotStep >= -0.01)
            let widthSpan = TicketStampBundleLayout.placement(spread: 1, count: count, screen: screen).ticket.width
                - TicketStampBundleLayout.placement(spread: 0, count: count, screen: screen).ticket.width
            #expect(widthStep < widthSpan / 20 * 1.35 + 0.5)
            #expect(originStep < 48)
            previous = place
        }
    }

    func openFanBottomStaysAboveTheBottomObstacle() {
        var screen = portraitScreen()
        screen.bottomObstacle = 72
        screen.safeBottom = 0
        let place = TicketStampBundleLayout.placement(spread: 1, count: 5, screen: screen)
        let front = TicketStampBundleLayout.frontRect(place)
        let obstacleTop = screen.height - screen.bottomObstacle
        #expect(front.maxY <= obstacleTop - TicketStampBundleLayout.bottomClearance + 0.5)
        #expect(front.minY >= screen.safeTop - 0.5)
        #expect(place.ticket.width > 120)
    }

    func collapsedFanRightEdgeSitsOnTheTrailingMargin() {
        var screen = portraitScreen()
        screen.safeTrailing = 0
        screen.safeBottom = 0
        screen.bottomObstacle = 72
        let place = TicketStampBundleLayout.placement(spread: 0, count: 5, screen: screen)
        let bounds = TicketStampBundleLayout.stackBounds(count: 5, placement: place)
        let bottom = screen.height - screen.bottomObstacle - TicketStampBundleLayout.bottomClearance
        #expect(abs(bounds.maxX - (screen.width - TicketStampBundleLayout.safeMargin)) < 0.5)
        #expect(abs(bounds.maxY - bottom) < 0.5)
    }

    func frontOriginSlidesWithoutAJump() {
        let screen = portraitScreen()
        let start = TicketStampBundleLayout.placement(spread: 0, count: 6, screen: screen).frontOrigin
        let middle = TicketStampBundleLayout.placement(spread: 0.5, count: 6, screen: screen).frontOrigin
        let end = TicketStampBundleLayout.placement(spread: 1, count: 6, screen: screen).frontOrigin
        #expect(abs(middle.x - (start.x + end.x) / 2) < 0.05)
        #expect(abs(middle.y - (start.y + end.y) / 2) < 0.05)
        #expect(start.x > end.x)
    }

    func expandedRadiusUsesTheRatio() {
        let place = TicketStampBundleLayout.placement(spread: 1, count: 4, screen: portraitScreen())
        #expect(
            abs(place.radius - place.ticket.width * TicketStampBundleLayout.expandedRadiusRatio) < 0.01
        )
        #expect(place.step <= TicketStampBundleLayout.maxExpandedStepDegrees + 0.01)
    }

    func openFanMatchesHubWidthAndDrawsIntersectingCards() {
        let counts = [1, 3, 8, 20, 60]
        let screens: [TicketStampBundleLayout.Screen] = [
            referenceScreen(width: 375, height: 667),
            referenceScreen(width: 393, height: 852),
            referenceScreen(width: 402, height: 874),
            referenceScreen(width: 440, height: 956, safeTop: 62, safeBottom: 34),
            historyObstaclePortraitScreen(),
            historyHeaderObstaclePortraitScreen(),
        ]
        for screen in screens {
            let hub = TrainLayout.ticketFaceSize(containerWidth: screen.hubColumnWidth)
            let open = TicketStampBundleLayout.openExpandedTicketSize(screen: screen)
            let heightLimited = hub.height > screen.usableHeight * TicketStampBundleLayout.expandedHeightMaxRatio
            if !heightLimited {
                #expect(abs(open.width - hub.width) < 0.01)
            }
            #expect(open.height <= screen.usableHeight * TicketStampBundleLayout.expandedHeightMaxRatio + 0.5)
            let widths = counts.map {
                TicketStampBundleLayout.placement(spread: 1, count: $0, screen: screen).ticket.width
            }
            for width in widths {
                #expect(abs(width - open.width) < 0.01)
            }
            if screen.width == 440 || screen.width == 393 {
                #expect(abs(open.width - (screen.width - 32)) < 0.01)
                #expect(abs(hub.width - (screen.width - 32)) < 0.01)
            }
            for count in counts {
                let place = TicketStampBundleLayout.placement(spread: 1, count: count, screen: screen)
                let overflow = TicketStampBundleLayout.overflowAngle(
                    count: count,
                    placement: place,
                    safeRect: screen.safeRect
                )
                let frontRight = place.frontOrigin.x + place.ticket.width
                #expect(abs(frontRight - (screen.safeRect.maxX - TicketStampBundleLayout.safeMargin)) < 0.5)
                let frontBottom = place.frontOrigin.y + place.ticket.height
                #expect(
                    abs(frontBottom - (screen.safeRect.maxY - TicketStampBundleLayout.bottomClearance)) < 0.5
                )
                #expect(
                    abs(place.radius - place.ticket.width * TicketStampBundleLayout.expandedRadiusRatio) < 0.01
                )
                for rotation in TicketStampBundleLayout.rotationOffsetsToCheck(overflowAngle: overflow) {
                    var sawEdgeClip = false
                    for index in 0..<count {
                        for focus in [CGFloat(0), CGFloat(count - 1)] {
                            let bounds = TicketStampBundleLayout.liftedCardBounds(
                                index: index,
                                focus: focus,
                                count: count,
                                placement: place,
                                rotationOffsetDegrees: rotation
                            )
                            let overlaps = bounds.maxX > 0
                                && bounds.minX < screen.width
                                && bounds.maxY > 0
                                && bounds.minY < screen.height
                            let drawn = TicketStampBundleLayout.isDrawnOnPhysicalScreen(
                                index: index,
                                count: count,
                                focus: focus,
                                placement: place,
                                screen: screen,
                                rotationOffsetDegrees: rotation
                            )
                            #expect(drawn == overlaps)
                            if drawn, bounds.minY < -0.5 || bounds.maxY > screen.height + 0.5
                                || bounds.maxX > screen.width + 0.5 || bounds.minX < -0.5 {
                                sawEdgeClip = true
                            }
                        }
                    }
                    if count >= 60, screen.width == 440 || screen.width == 393 {
                        #expect(sawEdgeClip)
                    }
                }
            }
        }
        let landscape = landscapeScreen()
        let landscapeOpen = TicketStampBundleLayout.openExpandedTicketSize(screen: landscape)
        let landscapeHub = TicketStampBundleLayout.expandedTicketSize(
            hubColumnWidth: landscape.hubColumnWidth,
            usableHeight: landscape.usableHeight
        )
        #expect(abs(landscapeOpen.width - landscapeHub.width) < 0.01)
        #expect(abs(landscapeOpen.height - landscapeHub.height) < 0.01)
        #expect(
            landscapeOpen.height
                <= landscape.usableHeight * TicketStampBundleLayout.expandedHeightMaxRatio + 0.5
        )
    }

    func openStaggerStartsAtTheFrontAndCapsTheTotalDelay() {
        let perCard = TicketStampBundleLayout.openStaggerDelayPerCard
        let motion = TicketStampBundleLayout.openStaggerMotionDuration
        let cap = TicketStampBundleLayout.openStaggerDelayCap
        #expect(abs(perCard - 0.0076) < 1e-12)
        #expect(abs(motion - 0.28) < 1e-12)
        #expect(abs(cap - 0.22) < 1e-12)

        #expect(TicketStampBundleLayout.openStaggerDelay(index: 0, count: 1) == 0)
        #expect(abs(TicketStampBundleLayout.openStaggerFinish(count: 1) - motion) < 1e-12)

        let few = 10
        let fewSlots = Double(few - 1)
        #expect(abs(TicketStampBundleLayout.openStaggerDelay(index: few - 1, count: few)) < 1e-12)
        #expect(
            abs(TicketStampBundleLayout.openStaggerDelay(index: 0, count: few) - fewSlots * perCard) < 1e-12
        )
        #expect(
            abs(TicketStampBundleLayout.openStaggerFinish(count: few) - (fewSlots * perCard + motion)) < 1e-12
        )
        var previousDelay = TicketStampBundleLayout.openStaggerDelay(index: few - 1, count: few)
        for index in stride(from: few - 2, through: 0, by: -1) {
            let delay = TicketStampBundleLayout.openStaggerDelay(index: index, count: few)
            #expect(delay > previousDelay)
            previousDelay = delay
        }

        let many = 60
        #expect(abs(TicketStampBundleLayout.openStaggerDelay(index: many - 1, count: many)) < 1e-12)
        #expect(abs(TicketStampBundleLayout.openStaggerDelay(index: 0, count: many) - cap) < 1e-12)
        #expect(abs(TicketStampBundleLayout.openStaggerFinish(count: many) - (cap + motion)) < 1e-9)
        let middle = TicketStampBundleLayout.openStaggerDelay(index: many / 2, count: many)
        #expect(middle > 0)
        #expect(middle < cap)

        #expect(TicketStampBundleLayout.openStaggerDelay(index: 0, count: many, reduceMotion: true) == 0)
        #expect(TicketStampBundleLayout.openStaggerDelay(index: many - 1, count: many, reduceMotion: true) == 0)
        #expect(TicketStampBundleLayout.staggeredSpread(index: 0, count: many, clock: 0.4, reduceMotion: true) == 0.4)

        let finish = TicketStampBundleLayout.openStaggerFinish(count: few)
        #expect(TicketStampBundleLayout.staggeredSpread(index: few - 1, count: few, clock: 0) == 0)
        #expect(TicketStampBundleLayout.staggeredSpread(index: 0, count: few, clock: 1) == 1)
        let justStarted = 0.004 / finish
        #expect(TicketStampBundleLayout.staggeredSpread(index: few - 1, count: few, clock: justStarted) > 0)
        #expect(TicketStampBundleLayout.staggeredSpread(index: 0, count: few, clock: justStarted) == 0)
        let frontDone = motion / finish
        #expect(
            abs(TicketStampBundleLayout.staggeredSpread(index: few - 1, count: few, clock: frontDone) - 1) < 0.001
        )
        #expect(TicketStampBundleLayout.staggeredSpread(index: 0, count: few, clock: frontDone) < 1)
        let midpoint = TicketStampBundleLayout.staggeredSpread(index: 0, count: 1, clock: 0.5)
        #expect(abs(midpoint - 0.5) < 0.02)
    }

    func liftOffsetDoesNotSlideHorizontallyIntoSafeRect() {
        var historyHeaderPortrait = portraitScreen()
        historyHeaderPortrait.safeTop = 103
        historyHeaderPortrait.topObstacle = 226
        let screens = [portraitScreen(), historyHeaderPortrait, landscapeScreen()]
        for screen in screens {
            for count in [5, 20] {
                let place = TicketStampBundleLayout.placement(spread: 1, count: count, screen: screen)
                let overflow = TicketStampBundleLayout.overflowAngle(
                    count: count,
                    placement: place,
                    safeRect: screen.safeRect
                )
                for rotation in TicketStampBundleLayout.rotationOffsetsToCheck(overflowAngle: overflow) {
                    for index in 0..<count {
                        let focus = CGFloat(index)
                        let offset = TicketStampBundleLayout.liftOffset(
                            index: index,
                            focus: focus,
                            count: count,
                            placement: place,
                            safeRect: screen.safeRect,
                            rotationOffsetDegrees: rotation
                        )
                        let lift = TicketStampBundleLayout.lift(index: index, focus: focus)
                        let radialDistance = place.ticket.width * TicketStampBundleLayout.liftDistanceRatio * lift
                        #expect(hypot(offset.width, offset.height) <= radialDistance + 0.01)
                        if lift > 0.99, index == 0 {
                            #expect(offset.width <= 0.01)
                        }
                    }
                }
            }
        }
    }

    func stackRankKeepsNewerTicketsAboveOlderOnes() {
        let count = 6
        var previous = TicketStampBundleLayout.stackRank(index: 0)
        for index in 1..<count {
            let rank = TicketStampBundleLayout.stackRank(index: index)
            #expect(rank > previous)
            previous = rank
        }
        let newest = TicketStampBundleLayout.stackRank(index: count - 1)
        let oldest = TicketStampBundleLayout.stackRank(index: 0)
        #expect(newest > oldest)
    }

    func angleToFocusMatchesCardsInterpolatesAndClamps() {
        let count = 6
        let step = 4.5
        for index in 0..<count {
            let cardAngle = TicketStampBundleLayout.angle(index: index, count: count, step: step)
            let focus = TicketStampBundleLayout.focus(forAngle: cardAngle, count: count, step: step)
            #expect(abs(focus - CGFloat(index)) < 0.001)
        }
        for index in 0..<(count - 1) {
            let older = TicketStampBundleLayout.angle(index: index, count: count, step: step)
            let newer = TicketStampBundleLayout.angle(index: index + 1, count: count, step: step)
            let mid = TicketStampBundleLayout.focus(forAngle: (older + newer) / 2, count: count, step: step)
            #expect(abs(mid - (CGFloat(index) + 0.5)) < 0.001)
            let quarter = TicketStampBundleLayout.focus(
                forAngle: older * 0.75 + newer * 0.25,
                count: count,
                step: step
            )
            #expect(abs(quarter - (CGFloat(index) + 0.25)) < 0.001)
        }
        let belowNewest = TicketStampBundleLayout.focus(forAngle: -12, count: count, step: step)
        #expect(belowNewest == CGFloat(count - 1))
        let maxAngle = TicketStampBundleLayout.angle(index: 0, count: count, step: step)
        let aboveOldest = TicketStampBundleLayout.focus(forAngle: maxAngle + 15, count: count, step: step)
        #expect(aboveOldest == 0)
        #expect(TicketStampBundleLayout.focus(forAngle: 5, count: 1, step: step) == 0)
    }

    func fingerLocationAlongArcLiftsCardUnderFinger() {
        var screen = portraitScreen()
        screen.safeTop = 103
        screen.topObstacle = 182
        for count in [5, 20] {
            let place = TicketStampBundleLayout.placement(spread: 1, count: count, screen: screen)
            let topMid = CGPoint(x: place.ticket.width / 2, y: 0)
            func screenTopMid(_ index: Int) -> CGPoint {
                let angle = TicketStampBundleLayout.angle(index: index, count: count, step: place.step)
                let rotated = TicketStampBundleLayout.rotate(topMid, around: place.pivot, degrees: angle)
                return CGPoint(
                    x: place.frontOrigin.x + rotated.x,
                    y: place.frontOrigin.y + rotated.y
                )
            }
            for index in 0..<count {
                let finger: CGPoint
                if index < count - 1 {
                    let a = screenTopMid(index)
                    let b = screenTopMid(index + 1)
                    finger = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                } else {
                    finger = CGPoint(
                        x: place.frontOrigin.x + place.ticket.width / 2,
                        y: place.frontOrigin.y + place.ticket.height / 2
                    )
                }
                let focus = TicketStampBundleLayout.focus(at: finger, placement: place, count: count)
                #expect(abs(focus - CGFloat(index)) < 0.05)
                #expect(TicketStampBundleLayout.liftsToFront(index: index, focus: focus, count: count))
            }
            let boundary = screenTopMid(2)
            let boundaryFocus = TicketStampBundleLayout.focus(at: boundary, placement: place, count: count)
            #expect(abs(boundaryFocus - 1.5) < 0.05)

            let topCard = screenTopMid(0)
            let farAbove = CGPoint(x: topCard.x, y: topCard.y - 80)
            #expect(TicketStampBundleLayout.focus(at: farAbove, placement: place, count: count) == 0)
            let farBelow = CGPoint(x: place.frontOrigin.x + place.ticket.width / 2, y: screen.height + 40)
            #expect(TicketStampBundleLayout.focus(at: farBelow, placement: place, count: count) == CGFloat(count - 1))
        }
    }

    func openFanLayoutSizeRotationAndClearance() {
        var historyPortrait = portraitScreen()
        historyPortrait.safeTop = 103
        historyPortrait.topObstacle = 182
        var historyHeaderPortrait = portraitScreen()
        historyHeaderPortrait.safeTop = 103
        historyHeaderPortrait.topObstacle = 226
        var historyLandscape = landscapeScreen()
        historyLandscape.safeTop = 44
        historyLandscape.topObstacle = 138

        let portrait = portraitScreen()
        let five = TicketStampBundleLayout.placement(spread: 1, count: 5, screen: portrait)
        let twenty = TicketStampBundleLayout.placement(spread: 1, count: 20, screen: portrait)
        #expect(abs(five.ticket.width - twenty.ticket.width) < 0.01)
        #expect(abs(five.ticket.height - twenty.ticket.height) < 0.01)
        #expect(abs(five.radius - twenty.radius) < 0.01)
        #expect(abs(five.step - twenty.step) < 0.01)

        let screen = historyHeaderPortrait
        let count = 20
        let place = TicketStampBundleLayout.placement(spread: 1, count: count, screen: screen)
        let overflow = TicketStampBundleLayout.overflowAngle(
            count: count,
            placement: place,
            safeRect: screen.safeRect
        )
        #expect(overflow > 1)
        let pivot = TicketStampBundleLayout.screenPivot(for: place)
        let rotationTop = TicketStampBundleLayout.rotationOffset(
            overflowAngle: overflow,
            fingerY: screen.safeRect.minY,
            safeRect: screen.safeRect
        )
        #expect(abs(rotationTop - overflow) < 0.01)
        let oldestBounds = TicketStampBundleLayout.liftedCardBounds(
            index: 0,
            focus: 0,
            count: count,
            placement: place,
            rotationOffsetDegrees: rotationTop
        )
        #expect(TicketStampBundleLayout.intersectsPhysicalScreen(oldestBounds, screen: screen))
        #expect(
            TicketStampBundleLayout.isDrawnOnPhysicalScreen(
                index: 0,
                count: count,
                focus: 0,
                placement: place,
                screen: screen,
                rotationOffsetDegrees: rotationTop
            )
        )
        let rotationBottom = TicketStampBundleLayout.rotationOffset(
            overflowAngle: overflow,
            fingerY: screen.safeRect.maxY,
            safeRect: screen.safeRect
        )
        #expect(abs(rotationBottom) < 0.01)
        let pivotUnchanged = TicketStampBundleLayout.screenPivot(for: place)
        #expect(abs(pivot.x - pivotUnchanged.x) < 0.001)
        #expect(abs(pivot.y - pivotUnchanged.y) < 0.001)
        _ = TicketStampBundleLayout.rotationOffset(
            overflowAngle: overflow,
            fingerY: screen.safeRect.midY,
            safeRect: screen.safeRect
        )
        #expect(abs(TicketStampBundleLayout.screenPivot(for: place).x - pivot.x) < 0.001)
        #expect(abs(TicketStampBundleLayout.screenPivot(for: place).y - pivot.y) < 0.001)

        let edgeScreens = [portrait, historyPortrait, landscapeScreen(), historyHeaderPortrait, historyLandscape]
        for edgeScreen in edgeScreens {
            for edgeCount in [2, 3, 5, 8, 20] {
                let edgePlace = TicketStampBundleLayout.placement(spread: 1, count: edgeCount, screen: edgeScreen)
                let frontRight = edgePlace.frontOrigin.x + edgePlace.ticket.width
                #expect(
                    abs(frontRight - (edgeScreen.safeRect.maxX - TicketStampBundleLayout.safeMargin)) < 0.5
                )
            }
        }

        for titleScreen in [portrait, historyHeaderPortrait, landscapeScreen()] {
            for titleCount in [5, 20] {
                let titlePlace = TicketStampBundleLayout.placement(spread: 1, count: titleCount, screen: titleScreen)
                let visibleBand = TicketStampBundleLayout.visibleRearBandHeight(
                    ticketWidth: titlePlace.ticket.width,
                    ticketHeight: titlePlace.ticket.height,
                    step: titlePlace.step
                )
                let titleRowHeight = TicketStampBundleLayout.titleRowHeight(ticketWidth: titlePlace.ticket.width)
                let titleRowBottomY = TicketStampBundleLayout.titleRowBottomY(ticketWidth: titlePlace.ticket.width)
                #expect(visibleBand >= titleRowHeight)
                #expect(visibleBand >= titleRowBottomY - 0.5)
                #expect(
                    TicketStampBundleLayout.titleRowIsClear(
                        ticketWidth: titlePlace.ticket.width,
                        ticketHeight: titlePlace.ticket.height,
                        step: titlePlace.step
                    )
                )
            }
        }

        let place5 = TicketStampBundleLayout.placement(
            spread: 1,
            count: 5,
            screen: historyHeaderPortrait
        )
        let overflow5 = TicketStampBundleLayout.overflowAngle(
            count: 5,
            placement: place5,
            safeRect: historyHeaderPortrait.safeRect
        )
        #expect(overflow5 > 0)
        #expect(
            TicketStampBundleLayout.isDrawnOnPhysicalScreen(
                index: 0,
                count: 5,
                focus: 0,
                placement: place5,
                screen: historyHeaderPortrait,
                rotationOffsetDegrees: overflow5
            )
        )
    }

    private func historyObstaclePortraitScreen() -> TicketStampBundleLayout.Screen {
        var screen = referenceScreen(width: 402, height: 874)
        screen.safeTop = 103
        screen.topObstacle = 182
        return screen
    }

    private func historyHeaderObstaclePortraitScreen() -> TicketStampBundleLayout.Screen {
        var screen = referenceScreen(width: 402, height: 874)
        screen.safeTop = 103
        screen.topObstacle = 226
        return screen
    }

    private func referenceScreen(
        width: CGFloat,
        height: CGFloat,
        safeTop: CGFloat = 59,
        safeBottom: CGFloat = 83
    ) -> TicketStampBundleLayout.Screen {
        TicketStampBundleLayout.Screen(
            width: width,
            height: height,
            safeTop: safeTop,
            safeLeading: 0,
            safeTrailing: 0,
            safeBottom: safeBottom,
            bottomObstacle: 0,
            hubColumnWidth: width
        )
    }

    func interpolatedPlacementMatchesPlacementAndFanCardCorners() {
        let screen = portraitScreen()
        let count = 6
        let closed = TicketStampBundleLayout.placement(spread: 0, count: count, screen: screen)
        let opened = TicketStampBundleLayout.placement(spread: 1, count: count, screen: screen)
        for spread in [CGFloat(0), 0.37, 1] {
            let direct = TicketStampBundleLayout.placement(spread: spread, count: count, screen: screen)
            let lerp = TicketStampBundleLayout.interpolatedPlacement(
                spread: spread,
                from: closed,
                to: opened
            )
            #expect(abs(direct.ticket.width - lerp.ticket.width) < 0.01)
            #expect(abs(direct.ticket.height - lerp.ticket.height) < 0.01)
            #expect(abs(direct.radius - lerp.radius) < 0.01)
            #expect(abs(direct.pivot.x - lerp.pivot.x) < 0.01)
            #expect(abs(direct.pivot.y - lerp.pivot.y) < 0.01)
            #expect(abs(direct.step - lerp.step) < 0.001)
            #expect(abs(direct.frontOrigin.x - lerp.frontOrigin.x) < 0.01)
            #expect(abs(direct.frontOrigin.y - lerp.frontOrigin.y) < 0.01)
        }
        let again = TicketStampBundleLayout.expandedStepDegrees(
            ticketWidth: opened.ticket.width,
            ticketHeight: opened.ticket.height
        )
        let first = TicketStampBundleLayout.expandedStepDegrees(
            ticketWidth: opened.ticket.width,
            ticketHeight: opened.ticket.height
        )
        #expect(again == first)

        for index in [0, count - 1] {
            for progress in [CGFloat(0), 1] {
                let placement = TicketStampBundleLayout.placement(
                    spread: progress,
                    count: count,
                    screen: screen
                )
                let transform = TicketStampBundleLayout.fanCardAffine(
                    progress: progress,
                    rotation: 12,
                    lift: index == count - 1 ? 1 : 0,
                    index: index,
                    count: count,
                    closed: closed,
                    opened: opened
                )
                let openWidth = opened.ticket.width
                let openHeight = opened.ticket.height
                let scaleX = placement.ticket.width / openWidth
                let scaleY = placement.ticket.height / openHeight
                let angle = TicketStampBundleLayout.angle(
                    index: index,
                    count: count,
                    step: placement.step
                ) - 12 * Double(progress)
                let liftAmount: CGFloat = index == count - 1 ? 1 : 0
                let distance = placement.ticket.width * TicketStampBundleLayout.liftDistanceRatio * liftAmount
                let theta = angle * .pi / 180
                let pull = CGSize(
                    width: -CGFloat(cos(theta)) * distance,
                    height: -CGFloat(sin(theta)) * distance
                )
                let focusScale = TicketStampBundleLayout.liftFocusScale(for: liftAmount)
                let corners = [
                    CGPoint(x: 0, y: 0),
                    CGPoint(x: openWidth, y: 0),
                    CGPoint(x: 0, y: openHeight),
                    CGPoint(x: openWidth, y: openHeight),
                ]
                for corner in corners {
                    let mapped = corner.applying(transform)
                    let ticketPoint = CGPoint(
                        x: (corner.x - openWidth / 2) * scaleX + placement.ticket.width / 2,
                        y: (corner.y - openHeight) * scaleY + placement.ticket.height
                    )
                    let rotated = TicketStampBundleLayout.rotate(
                        ticketPoint,
                        around: placement.pivot,
                        degrees: angle
                    )
                    let pulled = CGPoint(x: rotated.x + pull.width, y: rotated.y + pull.height)
                    let center = CGPoint(
                        x: placement.ticket.width / 2,
                        y: placement.ticket.height / 2
                    )
                    let scaled = CGPoint(
                        x: center.x + focusScale * (pulled.x - center.x),
                        y: center.y + focusScale * (pulled.y - center.y)
                    )
                    let expected = CGPoint(
                        x: placement.frontOrigin.x + scaled.x,
                        y: placement.frontOrigin.y + scaled.y
                    )
                    #expect(abs(mapped.x - expected.x) < 0.05)
                    #expect(abs(mapped.y - expected.y) < 0.05)
                }
            }
        }
    }

    private func portraitScreen() -> TicketStampBundleLayout.Screen {
        referenceScreen(width: 402, height: 874)
    }

    private func landscapeScreen() -> TicketStampBundleLayout.Screen {
        let width: CGFloat = 874
        let column = TicketStampBundleLayout.hubColumnWidth(containerWidth: width, compactHeight: true)
        return TicketStampBundleLayout.Screen(
            width: width,
            height: 402,
            safeTop: 0,
            safeLeading: 59,
            safeTrailing: 59,
            safeBottom: 21,
            bottomObstacle: 0,
            hubColumnWidth: column
        )
    }

    private func contains(_ rect: CGRect, _ point: CGPoint, slack: CGFloat) -> Bool {
        point.x >= rect.minX - slack
            && point.x <= rect.maxX + slack
            && point.y >= rect.minY - slack
            && point.y <= rect.maxY + slack
    }

    private func contains(_ outer: CGRect, _ inner: CGRect, slack: CGFloat) -> Bool {
        inner.minX >= outer.minX - slack
            && inner.minY >= outer.minY - slack
            && inner.maxX <= outer.maxX + slack
            && inner.maxY <= outer.maxY + slack
    }
}
