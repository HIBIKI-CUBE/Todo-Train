//
//  TicketStampBundleLayout.swift
//  Todo train
//
//  束は扇。spread 0 は隅の小さい弧、1 は Hub と同じ券面の弧。
//  扇は回さず、指の下の 1 枚だけ軸から離す。
//

import CoreGraphics
import Foundation
import TodoTrainSync
import TodoTrainTicketUI

enum TicketStampBundleLayout {
    /// たたんだ帯。履歴も運行終了もこれを超えない。
    static let collapsedBandMax: CGFloat = 140
    /// 運行終了の盤の縦余白を含めても帯が 140 を超えないよう、券面の扇はここまで。
    static let collapsedFanMax: CGFloat = 112
    static let compactRadiusRatio: CGFloat = 0.48
    /// 開いた扇の半径。券面幅に対する倍率。
    static let expandedRadiusRatio: CGFloat = 3.6
    /// 1 枚あたりの角度の上限。
    static let maxExpandedStepDegrees: Double = 28
    /// たたんだ弧の総角。枚数が増えても帯の大きさはここまで。
    static let collapsedArcDegrees: Double = 6.4
    static let safeMargin: CGFloat = 12
    /// 手前の券面の下端と、下ボタンやタブバーの上端とのあいだ。
    static let bottomClearance: CGFloat = 8
    /// 支点は券面の下半分。右端から半径だけ外。
    static let pivotYRatio: CGFloat = 0.64
    static let compactStepDegrees: Double = 1.6
    static let compactScale: CGFloat = 0.42
    static let baseWidth: CGFloat = 300
    static let expandedHeightMaxRatio: CGFloat = 0.55
    static let liftDistanceRatio: CGFloat = 0.0375
    /// 指の下の券面を少しだけ手前に見せる拡大の上限。
    static let liftFocusScaleMax: CGFloat = 1.08
    static let liftSpringResponse: Double = 0.08
    static let liftSpringDamping: Double = 0.90

    static let cornerSealSideRatio: CGFloat = 0.38
    static let cornerSealCenterXRatio: CGFloat = 0.66
    static let cornerSealCenterYRatio: CGFloat = 0.23
    static let cornerSealRotationDegrees: Double = -8

    static let openSpringResponse: Double = 0.18
    static let openSpringDamping: Double = 0.82
    static let closeSpringResponse: Double = 0.16
    static let closeSpringDamping: Double = 0.9
    /// 開くとき、手前の切符から 1 枚ずつ遅らせる秒。
    static let openStaggerDelayPerCard: Double = 0.0076
    /// 1 枚が閉位置から開位置へ動く秒。
    static let openStaggerMotionDuration: Double = 0.28
    /// 枚数が多いとき、最初の遅れから最後の遅れまでの上限。
    static let openStaggerDelayCap: Double = 0.22

    struct Screen: Equatable {
        var width: CGFloat
        var height: CGFloat
        var safeTop: CGFloat = 0
        var safeLeading: CGFloat = 0
        var safeTrailing: CGFloat = 0
        var safeBottom: CGFloat = 0
        /// ナビゲーションバーとは別に、画面内の上の見出しが占める高さ。
        var topObstacle: CGFloat = 0
        /// タブバーとは別に、画面内の下ボタンが占める高さ。
        var bottomObstacle: CGFloat = 0
        var hubColumnWidth: CGFloat

        var safeRect: CGRect {
            let top = max(0, safeTop) + max(0, topObstacle)
            let bottom = max(0, safeBottom) + max(0, bottomObstacle)
            return CGRect(
                x: safeLeading,
                y: top,
                width: max(1, width - safeLeading - safeTrailing),
                height: max(1, height - top - bottom)
            )
        }

        var usableHeight: CGFloat { safeRect.height }
    }

    struct Placement: Equatable {
        var ticket: CGSize
        var radius: CGFloat
        var pivot: CGPoint
        /// いまの spread での、1 枚あたりの角度。
        var step: Double
        /// 角度 0 の券面の左上。
        var frontOrigin: CGPoint
    }

    static func unit(_ spread: CGFloat) -> CGFloat {
        min(1, max(0, spread))
    }

    static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        let u = unit(t)
        return a + (b - a) * u
    }

    static func lerp(_ a: Double, _ b: Double, _ t: CGFloat) -> Double {
        let u = Double(unit(t))
        return a + (b - a) * u
    }

    static func compactTicketSize() -> CGSize {
        let width = baseWidth * compactScale
        return CGSize(width: width, height: MarsTicketSpec.height(forWidth: width))
    }

    static func ticketSize(compact: CGSize, expanded: CGSize, spread: CGFloat) -> CGSize {
        CGSize(
            width: lerp(compact.width, expanded.width, spread),
            height: lerp(compact.height, expanded.height, spread)
        )
    }

    /// `spread` 0 は開いた券面に対する縮小、1 は等倍。
    static func visualScale(compact: CGSize, expanded: CGSize, spread: CGFloat) -> CGFloat {
        guard expanded.width > 1 else { return 1 }
        return ticketSize(compact: compact, expanded: expanded, spread: spread).width / expanded.width
    }

    /// Hub の切符の段。横で二段のときだけ、運行の段を除いた幅。
    static func hubColumnWidth(containerWidth: CGFloat, compactHeight: Bool) -> CGFloat {
        guard TrainLayout.shouldSplitHub(availableWidth: containerWidth, compactHeight: compactHeight) else {
            return max(1, containerWidth)
        }
        let pane = TrainLayout.hubServicePaneWidth(for: containerWidth)
        return max(1, containerWidth - pane)
    }

    /// Hub と同じ券面。高さが使える高さの 55% を超えるときだけ、その高さに縮める。
    static func expandedTicketSize(hubColumnWidth: CGFloat, usableHeight: CGFloat) -> CGSize {
        let natural = TrainLayout.ticketFaceSize(containerWidth: max(1, hubColumnWidth))
        let limit = max(1, usableHeight) * expandedHeightMaxRatio
        guard natural.height > limit else { return natural }
        let width = limit * MarsTicketSpec.aspectWidth / MarsTicketSpec.aspectHeight
        return CGSize(width: width, height: MarsTicketSpec.height(forWidth: width))
    }

    /// 右端から支点までの距離。両端を直線でつなぐ。
    static func radius(compactWidth: CGFloat, expandedWidth: CGFloat, spread: CGFloat) -> CGFloat {
        lerp(compactWidth * compactRadiusRatio, expandedWidth * expandedRadiusRatio, spread)
    }

    static func pivot(ticketWidth: CGFloat, ticketHeight: CGFloat, radius: CGFloat) -> CGPoint {
        CGPoint(x: ticketWidth + radius, y: ticketHeight * pivotYRatio)
    }

    static func pivot(compact: CGSize, expanded: CGSize, spread: CGFloat) -> CGPoint {
        let size = ticketSize(compact: compact, expanded: expanded, spread: spread)
        let radius = radius(compactWidth: compact.width, expandedWidth: expanded.width, spread: spread)
        return pivot(ticketWidth: size.width, ticketHeight: size.height, radius: radius)
    }

    static func stepDegrees(spread: CGFloat, expandedStep: Double) -> Double {
        lerp(compactStepDegrees, expandedStep, spread)
    }

    /// 時計回りが正。奥の切符は左が持ち上がる。
    static func angleDegrees(depth: Double, spread: CGFloat, expandedStep: Double) -> Double {
        depth * stepDegrees(spread: spread, expandedStep: expandedStep)
    }

    /// 最新（index count−1）が 0。古いほど大きい。
    static func angle(index: Int, count: Int, step: Double) -> Double {
        guard count > 1 else { return 0 }
        return Double(max(0, count - 1 - index)) * step
    }

    /// 名前と角の印が見える角、枚あたりの上限、画面に収まる総角の、いちばん小さいもの。
    static func step(count: Int, clearStep: Double, arcBudget: Double) -> Double {
        guard count > 1 else { return 0 }
        let perCard = arcBudget / Double(count - 1)
        return min(clearStep, maxExpandedStepDegrees, perCard)
    }

    static func compactStep(count: Int) -> Double {
        let slots = Double(max(count - 1, 1))
        return min(compactStepDegrees, collapsedArcDegrees / slots)
    }

    /// focus 上の 1 枚が 1、隣が 0。
    static func lift(index: Int, focus: CGFloat) -> CGFloat {
        max(0, 1 - abs(CGFloat(index) - focus))
    }

    /// `lift` が 0.5 以上の 1 枚。同点は新しい側。
    static func liftsToFront(index: Int, focus: CGFloat, count: Int) -> Bool {
        let mine = lift(index: index, focus: focus)
        guard mine >= 0.5 else { return false }
        for other in 0..<count where other != index {
            let otherLift = lift(index: other, focus: focus)
            if otherLift > mine { return false }
            if otherLift == mine, other > index { return false }
        }
        return true
    }

    static func travelPerCard(viewportWidth: CGFloat, count: Int) -> CGFloat {
        let slots = CGFloat(max(count - 1, 1))
        let raw = max(0, viewportWidth) * TicketStampBundleGesture.dragWidthRatio / slots
        return min(
            TicketStampBundleGesture.maxTravelPerCard,
            max(TicketStampBundleGesture.minTravelPerCard, raw)
        )
    }

    /// 右（translation > 0）で focus が減る。0…count−1。
    static func focus(
        start: CGFloat,
        translation: CGFloat,
        travelPerCard: CGFloat,
        count: Int
    ) -> CGFloat {
        guard count > 0 else { return 0 }
        let span = max(travelPerCard, 0.001)
        let raw = start - translation / span
        return min(CGFloat(count - 1), max(0, raw))
    }

    /// 扇の座標系での支点。
    static func screenPivot(for placement: Placement) -> CGPoint {
        CGPoint(
            x: placement.frontOrigin.x + placement.pivot.x,
            y: placement.frontOrigin.y + placement.pivot.y
        )
    }

    /// 支点から見た点の角度（度）。左向き水平が 0、時計回り（上方向）が正。
    static func angle(of point: CGPoint, around screenPivot: CGPoint) -> Double {
        let dx = screenPivot.x - point.x
        let dy = screenPivot.y - point.y
        guard dx != 0 || dy != 0 else { return 0 }
        return atan2(Double(dy), Double(dx)) * 180 / .pi
    }

    /// `angle(index:count:step:)` と同じ向きの角度を連続 focus（0…count−1）へ写す。
    static func focus(forAngle degrees: Double, count: Int, step: Double) -> CGFloat {
        guard count > 1, step > 0 else { return 0 }
        let newest = Double(count - 1)
        let maxAngle = angle(index: 0, count: count, step: step)
        if degrees <= 0 { return CGFloat(newest) }
        if degrees >= maxAngle { return 0 }
        let raw = newest - degrees / step
        return min(CGFloat(newest), max(0, CGFloat(raw)))
    }

    /// 扇の座標系での指の位置から、弧の上で指の下にある切符の連続 focus（0…count−1）を求める。
    /// `rotationOffset` は扇全体を支点まわりに下へ回した分（度）。指の角度へ足してから focus に渡す。
    static func focus(
        at point: CGPoint,
        placement: Placement,
        count: Int,
        rotationOffset: Double = 0
    ) -> CGFloat {
        guard count > 1, placement.step > 0 else { return 0 }
        let pivot = screenPivot(for: placement)
        let topMid = CGPoint(
            x: placement.frontOrigin.x + placement.ticket.width / 2,
            y: placement.frontOrigin.y
        )
        let bandOffset = angle(of: topMid, around: pivot) - placement.step / 2
        let fingerAngle = angle(of: point, around: pivot) - bandOffset + rotationOffset
        return focus(forAngle: fingerAngle, count: count, step: placement.step)
    }

    static func rotate(_ point: CGPoint, around pivot: CGPoint, degrees: Double) -> CGPoint {
        let theta = degrees * .pi / 180
        let dx = point.x - pivot.x
        let dy = point.y - pivot.y
        let c = cos(theta)
        let s = sin(theta)
        return CGPoint(
            x: pivot.x + c * dx - s * dy,
            y: pivot.y + s * dx + c * dy
        )
    }

    static func titleBottomLeft(ticketWidth: CGFloat) -> CGPoint {
        let scale = ticketWidth / baseWidth
        let x = MarsTicketSpec.contentPad * scale
        let y = (
            MarsTicketSpec.contentPad
                + MarsTicketSpec.durationTrackHeight
                + 6
                + MarsTicketSpec.titlePointSize
        ) * scale
        return CGPoint(x: x, y: y)
    }

    static func titleRowHeight(ticketWidth: CGFloat) -> CGFloat {
        MarsTicketSpec.titlePointSize * (ticketWidth / baseWidth)
    }

    static func titleRowBottomY(ticketWidth: CGFloat) -> CGFloat {
        let scale = ticketWidth / baseWidth
        return (
            MarsTicketSpec.contentPad
                + MarsTicketSpec.durationTrackHeight
                + 6
                + MarsTicketSpec.titlePointSize * 1.2
        ) * scale
    }

    /// 1 枚奥の切符の題名行（上余白・時間帯・題名行高）が、手前の券面の上端より上に出る角度か。
    static func titleRowIsClear(
        ticketWidth: CGFloat,
        ticketHeight: CGFloat,
        step: Double
    ) -> Bool {
        let radius = ticketWidth * expandedRadiusRatio
        let pivot = pivot(ticketWidth: ticketWidth, ticketHeight: ticketHeight, radius: radius)
        let titleX = MarsTicketSpec.contentPad * (ticketWidth / baseWidth)
        let target = CGPoint(x: titleX, y: titleRowBottomY(ticketWidth: ticketWidth))
        let rotated = rotate(target, around: pivot, degrees: step)
        return rotated.y <= 0
    }

    /// 隣り合う奥の切符同士で、題名の位置において手前より上に見えている帯の高さ。
    static func visibleRearBandHeight(
        ticketWidth: CGFloat,
        ticketHeight: CGFloat,
        step: Double
    ) -> CGFloat {
        let radius = ticketWidth * expandedRadiusRatio
        let pivot = pivot(ticketWidth: ticketWidth, ticketHeight: ticketHeight, radius: radius)
        let titleX = MarsTicketSpec.contentPad * (ticketWidth / baseWidth)
        let rotatedTop = rotate(CGPoint(x: titleX, y: 0), around: pivot, degrees: step)
        return max(0, -rotatedTop.y)
    }

    /// 1 枚奥の題名行が見える角度。`expandedStepDegrees` の題名・帯の判定と同じ。
    static func titleClearStepDegrees(ticketWidth: CGFloat, ticketHeight: CGFloat) -> Double {
        min(
            expandedStepDegrees(ticketWidth: ticketWidth, ticketHeight: ticketHeight),
            maxExpandedStepDegrees
        )
    }

    /// 角判の「定時」の下端。風景印を luxury 1 で置いた位置。
    static func onTimeTitleBottomCenter(ticketWidth: CGFloat, ticketHeight: CGFloat) -> CGPoint {
        let side = min(ticketWidth, ticketHeight) * cornerSealSideRatio
        let metrics = FukeiSealLayout.metrics(luxury: 1)
        let center = CGPoint(
            x: ticketWidth * cornerSealCenterXRatio,
            y: ticketHeight * cornerSealCenterYRatio
        )
        let localY = CGFloat(metrics.textBlockTop + metrics.titleSize) * side
        let unrotated = CGPoint(x: center.x, y: center.y - side / 2 + localY)
        return rotate(unrotated, around: center, degrees: cornerSealRotationDegrees)
    }

    static func placed(
        _ local: CGPoint,
        depth: Double,
        ticketWidth: CGFloat,
        ticketHeight: CGFloat,
        radius: CGFloat,
        spread: CGFloat,
        expandedStep: Double
    ) -> CGPoint {
        let pivot = pivot(ticketWidth: ticketWidth, ticketHeight: ticketHeight, radius: radius)
        let angle = angleDegrees(depth: depth, spread: spread, expandedStep: expandedStep)
        return rotate(local, around: pivot, degrees: angle)
    }

    /// 名前の下端と「定時」の下端が、手前の券面の上か左へ出ている。
    static func rearBandIsClear(
        ticketWidth: CGFloat,
        ticketHeight: CGFloat,
        step: Double,
        margin: CGFloat
    ) -> Bool {
        let radius = ticketWidth * expandedRadiusRatio
        let pivot = pivot(ticketWidth: ticketWidth, ticketHeight: ticketHeight, radius: radius)
        let name = rotate(titleBottomLeft(ticketWidth: ticketWidth), around: pivot, degrees: step)
        let mark = rotate(
            onTimeTitleBottomCenter(ticketWidth: ticketWidth, ticketHeight: ticketHeight),
            around: pivot,
            degrees: step
        )
        let front = CGRect(x: 0, y: 0, width: ticketWidth, height: ticketHeight)
        return isPeeking(name, front: front, margin: margin)
            && isPeeking(mark, front: front, margin: margin)
    }

    static func isPeeking(_ point: CGPoint, front: CGRect, margin: CGFloat) -> Bool {
        if point.y <= front.minY - margin { return true }
        if point.x <= front.minX - margin, point.y < front.midY { return true }
        return false
    }

    static func clearanceMargin(ticketHeight: CGFloat) -> CGFloat {
        max(8, ticketHeight * 0.035)
    }

    /// 開いたとき、1 枚奥の上の帯が見える最小角に少し足す。
    /// 券面の大きさだけで決まる。同じ大きさは探索しない。
    static func expandedStepDegrees(ticketWidth: CGFloat, ticketHeight: CGFloat) -> Double {
        let key = geometryKey(bits(ticketWidth), bits(ticketHeight))
        return cachedGeometry(&expandedStepCache, key: key) {
            expandedStepDegreesUncached(ticketWidth: ticketWidth, ticketHeight: ticketHeight)
        }
    }

    private static func expandedStepDegreesUncached(ticketWidth: CGFloat, ticketHeight: CGFloat) -> Double {
        let margin = clearanceMargin(ticketHeight: ticketHeight)
        let ceiling = 36.0
        guard rearBandIsClear(
            ticketWidth: ticketWidth,
            ticketHeight: ticketHeight,
            step: ceiling,
            margin: margin
        ) else {
            return ceiling
        }
        var low = compactStepDegrees
        var high = ceiling
        for _ in 0..<22 {
            let mid = (low + high) / 2
            if rearBandIsClear(
                ticketWidth: ticketWidth,
                ticketHeight: ticketHeight,
                step: mid,
                margin: margin
            ) {
                high = mid
            } else {
                low = mid
            }
        }
        return min(ceiling, high + 0.4)
    }

    /// 回転後の全きっぷの右端が安全領域の内側に収まっている。
    static func rightEdgeIsClear(
        count: Int,
        placement: Placement,
        safeRect: CGRect,
        margin: CGFloat = 0
    ) -> Bool {
        let bounds = stackBounds(count: count, placement: placement)
        return bounds.maxX <= safeRect.maxX - margin
    }

    /// 開いた券面。Hub と同じ幅。高さが使える高さの 55% を超えるときだけ、その高さに縮める。
    static func openExpandedTicketSize(screen: Screen) -> CGSize {
        expandedTicketSize(
            hubColumnWidth: screen.hubColumnWidth,
            usableHeight: screen.usableHeight
        )
    }

    /// 手前（最新）が 0。奥ほど大きい。合計が上限を超えるときは、最後の遅れが上限になるよう比例させる。
    static func openStaggerDelay(index: Int, count: Int, reduceMotion: Bool = false) -> Double {
        if reduceMotion { return 0 }
        let count = max(count, 1)
        guard count > 1 else { return 0 }
        let depth = min(max(0, count - 1 - index), count - 1)
        let slots = Double(count - 1)
        let uncapped = slots * openStaggerDelayPerCard
        if uncapped <= openStaggerDelayCap {
            return Double(depth) * openStaggerDelayPerCard
        }
        return (Double(depth) / slots) * openStaggerDelayCap
    }

    /// 手前が動き始めてから、いちばん奥が開き終わるまでの秒。
    static func openStaggerFinish(count: Int, reduceMotion: Bool = false) -> Double {
        if reduceMotion { return 0 }
        return openStaggerDelay(index: 0, count: count, reduceMotion: false) + openStaggerMotionDuration
    }

    /// `clock` は 0（閉じ）…1（開き終わり）。手前から easeInOut で 0.28s 動く。
    static func staggeredSpread(index: Int, count: Int, clock: CGFloat, reduceMotion: Bool = false) -> CGFloat {
        let clock = min(1, max(0, clock))
        if reduceMotion {
            return clock
        }
        let finish = openStaggerFinish(count: count)
        guard finish > 0.0001 else { return clock }
        let time = Double(clock) * finish
        let delay = openStaggerDelay(index: index, count: count)
        let duration = openStaggerMotionDuration
        if time <= delay { return 0 }
        if time >= delay + duration { return 1 }
        return CGFloat(easeInOutUnit((time - delay) / duration))
    }

    /// 画面の物理的な矩形。安全領域は引かない。
    static func physicalScreenRect(for screen: Screen) -> CGRect {
        CGRect(x: 0, y: 0, width: screen.width, height: screen.height)
    }

    /// 面積が残る重なりだけを交差とみなす。
    static func intersectsPhysicalScreen(_ rect: CGRect, screen: Screen) -> Bool {
        let bounds = physicalScreenRect(for: screen)
        return rect.maxX > bounds.minX
            && rect.minX < bounds.maxX
            && rect.maxY > bounds.minY
            && rect.minY < bounds.maxY
    }

    /// 開いた扇で、この切符を描くか。持ち上がり後の外接矩形が画面と交わるときだけ true。
    static func isDrawnOnPhysicalScreen(
        index: Int,
        count: Int,
        focus: CGFloat,
        placement: Placement,
        screen: Screen,
        rotationOffsetDegrees: Double
    ) -> Bool {
        let bounds = liftedCardBounds(
            index: index,
            focus: focus,
            count: count,
            placement: placement,
            rotationOffsetDegrees: rotationOffsetDegrees
        )
        return intersectsPhysicalScreen(bounds, screen: screen)
    }

    static func placement(spread: CGFloat, count: Int, screen: Screen) -> Placement {
        let count = max(count, 1)
        let compact = compactTicketSize()
        let openExpanded = openExpandedTicketSize(screen: screen)
        let ticket = ticketSize(compact: compact, expanded: openExpanded, spread: spread)
        let radius = radius(compactWidth: compact.width, expandedWidth: openExpanded.width, spread: spread)
        let pivot = pivot(ticketWidth: ticket.width, ticketHeight: ticket.height, radius: radius)
        let openStep = expandedPerCardStep(ticket: openExpanded)
        let openRadius = openExpanded.width * expandedRadiusRatio
        let openPivot = Self.pivot(
            ticketWidth: openExpanded.width,
            ticketHeight: openExpanded.height,
            radius: openRadius
        )
        let step = lerp(compactStep(count: count), openStep, spread)
        let folded = collapsedFrontOrigin(count: count, screen: screen)
        let opened = expandedFrontOrigin(ticket: openExpanded, screen: screen)
        return Placement(
            ticket: ticket,
            radius: radius,
            pivot: pivot,
            step: step,
            frontOrigin: CGPoint(
                x: lerp(folded.x, opened.x, spread),
                y: lerp(folded.y, opened.y, spread)
            )
        )
    }

    /// `placement(spread:)` と同じ。spread 0 と 1 を一度求めて、あいだは直線でつなぐ。
    static func interpolatedPlacement(
        spread: CGFloat,
        from closed: Placement,
        to opened: Placement
    ) -> Placement {
        let t = unit(spread)
        return Placement(
            ticket: CGSize(
                width: lerp(closed.ticket.width, opened.ticket.width, t),
                height: lerp(closed.ticket.height, opened.ticket.height, t)
            ),
            radius: lerp(closed.radius, opened.radius, t),
            pivot: CGPoint(
                x: lerp(closed.pivot.x, opened.pivot.x, t),
                y: lerp(closed.pivot.y, opened.pivot.y, t)
            ),
            step: lerp(closed.step, opened.step, t),
            frontOrigin: CGPoint(
                x: lerp(closed.frontOrigin.x, opened.frontOrigin.x, t),
                y: lerp(closed.frontOrigin.y, opened.frontOrigin.y, t)
            )
        )
    }

    /// 指を上へ移したとき、最古の券面の上端が安全領域の上に届く角度（度）。
    /// 描く範囲は角度では切らない。画面の物理的な境界との交差で決める。
    static func openFanVisibleAngleMax(placement: Placement, safeRect: CGRect) -> Double {
        func minScreenY(at cardAngle: Double) -> CGFloat {
            var minY = CGFloat.greatestFiniteMagnitude
            for corner in ticketCorners(placement.ticket) {
                let rotated = rotate(corner, around: placement.pivot, degrees: cardAngle)
                minY = min(minY, placement.frontOrigin.y + rotated.y)
            }
            return minY
        }
        func fits(_ cardAngle: Double) -> Bool {
            minScreenY(at: cardAngle) >= safeRect.minY - 0.001
        }
        guard fits(0) else { return 0 }
        var low = 0.0
        var high = 12.0
        while high < 180, fits(high) {
            high += 12
        }
        guard fits(high) else {
            for _ in 0..<28 {
                let mid = (low + high) / 2
                if fits(mid) {
                    low = mid
                } else {
                    high = mid
                }
            }
            return low
        }
        return high
    }

    static func effectiveAngle(
        index: Int,
        count: Int,
        step: Double,
        rotationOffsetDegrees: Double
    ) -> Double {
        angle(index: index, count: count, step: step) - rotationOffsetDegrees
    }

    /// 最古の券面が、指を上へ移しきった位置を超える分だけ、支点まわりに下へ回す（度）。
    static func overflowAngle(count: Int, placement: Placement, safeRect: CGRect) -> Double {
        let thetaMax = openFanVisibleAngleMax(placement: placement, safeRect: safeRect)
        let oldest = angle(index: 0, count: count, step: placement.step)
        return max(0, oldest - thetaMax)
    }

    /// 指の縦位置を 0（上端）…1（下端）に正規化する。
    static func fanScrollProgress(fingerY: CGFloat, safeRect: CGRect) -> CGFloat {
        guard safeRect.height > 0 else { return 0 }
        return min(1, max(0, (fingerY - safeRect.minY) / safeRect.height))
    }

    /// 指の位置に応じた扇の下向き回転（度）。`s` = 1 で 0、`s` = 0 で `overflowAngle`。
    static func rotationOffset(overflowAngle: Double, fingerY: CGFloat, safeRect: CGRect) -> Double {
        guard overflowAngle > 0.0001 else { return 0 }
        let s = Double(fanScrollProgress(fingerY: fingerY, safeRect: safeRect))
        return overflowAngle * (1 - s)
    }

    static func frontRect(_ placement: Placement) -> CGRect {
        CGRect(origin: placement.frontOrigin, size: placement.ticket)
    }

    static func markCenter(index: Int, count: Int, placement: Placement) -> CGPoint {
        let local = onTimeTitleBottomCenter(
            ticketWidth: placement.ticket.width,
            ticketHeight: placement.ticket.height
        )
        let angle = angle(index: index, count: count, step: placement.step)
        let rotated = rotate(local, around: placement.pivot, degrees: angle)
        return CGPoint(
            x: placement.frontOrigin.x + rotated.x,
            y: placement.frontOrigin.y + rotated.y
        )
    }

    /// 扇軸から離す量。径方向の小さな引き出しだけ（横移動の押し込みはしない）。
    static func liftOffset(
        index: Int,
        focus: CGFloat,
        count: Int,
        placement: Placement,
        safeRect: CGRect,
        rotationOffsetDegrees: Double = 0
    ) -> CGSize {
        _ = safeRect
        let liftAmount = lift(index: index, focus: focus)
        guard liftAmount > 0.0001 else { return .zero }
        let radial = radialLift(at: index, count: count, placement: placement, rotationOffsetDegrees: rotationOffsetDegrees)
        return CGSize(width: radial.width * liftAmount, height: radial.height * liftAmount)
    }

    static func liftFocusScale(for lift: CGFloat) -> CGFloat {
        let u = min(1, max(0, lift))
        return 1 + (liftFocusScaleMax - 1) * u
    }

    static func liftedCardBounds(
        index: Int,
        focus: CGFloat,
        count: Int,
        placement: Placement,
        rotationOffsetDegrees: Double = 0
    ) -> CGRect {
        let liftAmount = lift(index: index, focus: focus)
        let angle = angle(index: index, count: count, step: placement.step) - rotationOffsetDegrees
        let radial = radialLift(at: index, count: count, placement: placement, rotationOffsetDegrees: rotationOffsetDegrees)
        let pull = CGSize(
            width: radial.width * liftAmount,
            height: radial.height * liftAmount
        )
        let rect = cardBounds(placement: placement, angle: angle, extra: pull)
        let scale = liftFocusScale(for: liftAmount)
        guard scale > 1.0001 else { return rect }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let grown = CGSize(width: rect.width * scale, height: rect.height * scale)
        return CGRect(
            x: center.x - grown.width / 2,
            y: center.y - grown.height / 2,
            width: grown.width,
            height: grown.height
        )
    }

    static func rotationOffsetsToCheck(overflowAngle: Double) -> [Double] {
        guard overflowAngle > 0.001 else { return [0] }
        return [0, overflowAngle * 0.25, overflowAngle * 0.5, overflowAngle * 0.75, overflowAngle]
    }

    static func stackBounds(
        count: Int,
        placement: Placement,
        rotationOffsetDegrees: Double = 0
    ) -> CGRect {
        var rect = CGRect.null
        let corners = ticketCorners(placement.ticket)
        let count = max(count, 1)
        for index in 0..<count {
            let angle = angle(index: index, count: count, step: placement.step) - rotationOffsetDegrees
            for corner in corners {
                let rotated = rotate(corner, around: placement.pivot, degrees: angle)
                let point = CGPoint(
                    x: placement.frontOrigin.x + rotated.x,
                    y: placement.frontOrigin.y + rotated.y
                )
                rect = rect.union(CGRect(origin: point, size: .zero))
            }
        }
        if rect.isNull {
            return frontRect(placement)
        }
        return rect
    }

    /// 容器の下端から、下ボタン（またはタブバー）と余白を除いた扇の高さ。
    static func usableFanHeight(
        fittingHeight: CGFloat,
        bottomObstacle: CGFloat,
        bottomClearance: CGFloat
    ) -> CGFloat {
        fittingHeight - max(0, bottomObstacle) - max(0, bottomClearance)
    }

    /// 新しい切符ほど上。
    static func stackRank(index: Int) -> Double {
        Double(index)
    }

    static var collapsedFanSize: CGSize {
        let size = compactTicketSize()
        let radius = size.width * compactRadiusRatio
        let pivot = pivot(ticketWidth: size.width, ticketHeight: size.height, radius: radius)
        let bounds = localStackBounds(
            ticket: size,
            pivot: pivot,
            step: compactStepDegrees,
            count: 5
        )
        let width = max(bounds.maxX, size.width) - min(bounds.minX, 0)
        let height = max(bounds.maxY, size.height) - min(bounds.minY, 0)
        return CGSize(width: ceil(width), height: ceil(height))
    }

    static var collapsedFanHeight: CGFloat { collapsedFanSize.height }

    /// 回転後の全きっぷが安全領域（左右・上端）に収まる、いちばん大きい総角。
    static func arcBudget(count: Int, ticket: CGSize, screen: Screen) -> Double {
        let slots = Double(max(count - 1, 1))
        let ceiling = maxExpandedStepDegrees * slots
        let cardCount = max(count, 1)
        let openTicket = openExpandedTicketSize(screen: screen)
        func fits(_ total: Double) -> Bool {
            let step = slots > 0 ? total / slots : 0
            let radius = openTicket.width * expandedRadiusRatio
            let pivot = pivot(
                ticketWidth: openTicket.width,
                ticketHeight: openTicket.height,
                radius: radius
            )
            let origin = expandedFrontOrigin(ticket: openTicket, screen: screen)
            let placement = Placement(
                ticket: openTicket,
                radius: radius,
                pivot: pivot,
                step: step,
                frontOrigin: origin
            )
            return bandStaysInSafeArea(count: cardCount, placement: placement, screen: screen)
        }
        guard fits(0) else { return 0 }
        if fits(ceiling) { return ceiling }
        var low = 0.0
        var high = ceiling
        for _ in 0..<24 {
            let mid = (low + high) / 2
            if fits(mid) {
                low = mid
            } else {
                high = mid
            }
        }
        return low
    }

    private static func expandedPerCardStep(ticket: CGSize) -> Double {
        titleClearStepDegrees(ticketWidth: ticket.width, ticketHeight: ticket.height)
    }

    private static func bandStaysInSafeArea(count: Int, placement: Placement, screen: Screen) -> Bool {
        let safe = screen.safeRect.insetBy(dx: 1, dy: 1)
        let leftLimit = screen.safeRect.minX + safeMargin
        guard safe.width > 2, safe.height > 2 else { return false }
        guard rightEdgeIsClear(count: count, placement: placement, safeRect: safe) else {
            return false
        }
        let bounds = stackBounds(count: count, placement: placement)
        if bounds.minX < leftLimit - 0.001 || bounds.minY < safe.minY || bounds.maxY > screen.safeRect.maxY {
            return false
        }
        for index in 0..<count {
            let mark = markCenter(index: index, count: count, placement: placement)
            if !safe.contains(mark) { return false }
            let title = titleOnScreen(index: index, count: count, placement: placement)
            if title.y < safe.minY { return false }
        }
        return true
    }

    private static func titleOnScreen(index: Int, count: Int, placement: Placement) -> CGPoint {
        let local = titleBottomLeft(ticketWidth: placement.ticket.width)
        let angle = angle(index: index, count: count, step: placement.step)
        let rotated = rotate(local, around: placement.pivot, degrees: angle)
        return CGPoint(
            x: placement.frontOrigin.x + rotated.x,
            y: placement.frontOrigin.y + rotated.y
        )
    }

    private static func collapsedFrontOrigin(count: Int, screen: Screen) -> CGPoint {
        let key = geometryKey(
            UInt64(max(count, 1)),
            bits(screen.width),
            bits(screen.height),
            bits(screen.safeTrailing),
            bits(screen.safeBottom),
            bits(screen.bottomObstacle)
        )
        return cachedGeometry(&collapsedOriginCache, key: key) {
            let ticket = compactTicketSize()
            let radius = ticket.width * compactRadiusRatio
            let pivot = pivot(ticketWidth: ticket.width, ticketHeight: ticket.height, radius: radius)
            let step = compactStep(count: count)
            let bounds = localStackBounds(ticket: ticket, pivot: pivot, step: step, count: max(count, 1))
            let right = screen.width - max(screen.safeTrailing, safeMargin)
            let bottom = screen.height - screen.safeBottom - max(0, screen.bottomObstacle) - bottomClearance
            return CGPoint(x: right - bounds.maxX, y: bottom - bounds.maxY)
        }
    }

    private static func expandedFrontOrigin(ticket: CGSize, screen: Screen) -> CGPoint {
        let rightLimit = screen.safeRect.maxX - safeMargin
        let bottomLimit = screen.safeRect.maxY - bottomClearance
        return CGPoint(
            x: rightLimit - ticket.width,
            y: bottomLimit - ticket.height
        )
    }

    private static func localStackBounds(
        ticket: CGSize,
        pivot: CGPoint,
        step: Double,
        count: Int
    ) -> CGRect {
        let count = max(count, 1)
        let key = geometryKey(
            bits(ticket.width),
            bits(ticket.height),
            bits(pivot.x),
            bits(pivot.y),
            bits(step),
            UInt64(count)
        )
        return cachedGeometry(&localStackBoundsCache, key: key) {
            var rect = CGRect.null
            let corners = ticketCorners(ticket)
            for depth in 0..<count {
                let angle = Double(depth) * step
                for corner in corners {
                    let point = rotate(corner, around: pivot, degrees: angle)
                    rect = rect.union(CGRect(origin: point, size: .zero))
                }
            }
            if rect.isNull {
                return CGRect(origin: .zero, size: ticket)
            }
            return rect
        }
    }

    private static func ticketCorners(_ ticket: CGSize) -> [CGPoint] {
        [
            CGPoint(x: 0, y: 0),
            CGPoint(x: ticket.width, y: 0),
            CGPoint(x: 0, y: ticket.height),
            CGPoint(x: ticket.width, y: ticket.height),
        ]
    }

    private static func radialLift(
        at index: Int,
        count: Int,
        placement: Placement,
        rotationOffsetDegrees: Double
    ) -> CGSize {
        let angle = angle(index: index, count: count, step: placement.step) - rotationOffsetDegrees
        let distance = placement.ticket.width * liftDistanceRatio
        return radialPull(angle: angle, distance: distance)
    }

    private static func radialPull(angle: Double, distance: CGFloat) -> CGSize {
        let theta = angle * .pi / 180
        return CGSize(width: -CGFloat(cos(theta)) * distance, height: -CGFloat(sin(theta)) * distance)
    }

    /// SwiftUI の easeInOut（制御点 0.42, 0 と 0.58, 1）。
    private static func easeInOutUnit(_ amount: Double) -> Double {
        let t = min(1, max(0, amount))
        if t == 0 || t == 1 { return t }
        return unitBezierY(atX: t, x1: 0.42, y1: 0, x2: 0.58, y2: 1)
    }

    private static func unitBezierY(atX x: Double, x1: Double, y1: Double, x2: Double, y2: Double) -> Double {
        var t = x
        for _ in 0..<8 {
            let delta = bezierComponent(t, a1: x1, a2: x2) - x
            let slope = bezierSlope(t, a1: x1, a2: x2)
            if abs(slope) < 1e-6 { break }
            t -= delta / slope
        }
        t = min(1, max(0, t))
        return bezierComponent(t, a1: y1, a2: y2)
    }

    private static func bezierComponent(_ t: Double, a1: Double, a2: Double) -> Double {
        let c = 3 * a1
        let b = 3 * (a2 - a1) - c
        let a = 1 - c - b
        return ((a * t + b) * t + c) * t
    }

    private static func bezierSlope(_ t: Double, a1: Double, a2: Double) -> Double {
        let c = 3 * a1
        let b = 3 * (a2 - a1) - c
        let a = 1 - c - b
        return (3 * a * t + 2 * b) * t + c
    }

    private static func cardBounds(placement: Placement, angle: Double, extra: CGSize) -> CGRect {
        var rect = CGRect.null
        for corner in ticketCorners(placement.ticket) {
            let rotated = rotate(corner, around: placement.pivot, degrees: angle)
            let point = CGPoint(
                x: placement.frontOrigin.x + rotated.x + extra.width,
                y: placement.frontOrigin.y + rotated.y + extra.height
            )
            rect = rect.union(CGRect(origin: point, size: .zero))
        }
        return rect
    }

    /// 開いた券面の局所座標を、progress の扇の画面座標へ写す。
    /// progress 0 と 1 は `placement` の券面と一致する。回転は progress に比例して入る。
    static func fanCardAffine(
        progress: CGFloat,
        rotation: Double,
        lift: CGFloat,
        index: Int,
        count: Int,
        closed: Placement,
        opened: Placement
    ) -> CGAffineTransform {
        let t = unit(progress)
        let placement = interpolatedPlacement(spread: t, from: closed, to: opened)
        let width = placement.ticket.width
        let height = placement.ticket.height
        let openWidth = max(opened.ticket.width, 0.001)
        let openHeight = max(opened.ticket.height, 0.001)
        let scaleX = width / openWidth
        let scaleY = height / openHeight
        let origin = placement.frontOrigin
        let pivot = placement.pivot
        let angle = angle(index: index, count: count, step: placement.step) - rotation * Double(t)
        let liftAmount = min(1, max(0, lift))
        let distance = width * liftDistanceRatio * liftAmount
        let theta = angle * .pi / 180
        let pull = CGSize(
            width: -CGFloat(cos(theta)) * distance,
            height: -CGFloat(sin(theta)) * distance
        )
        let focusScale = liftFocusScale(for: liftAmount)
        let bottomCenter = CGPoint(x: openWidth / 2, y: openHeight)
        let scaledTopLeft = CGPoint(
            x: openWidth / 2 * (1 - scaleX),
            y: openHeight * (1 - scaleY)
        )
        var transform = CGAffineTransform(translationX: -bottomCenter.x, y: -bottomCenter.y)
            .concatenating(CGAffineTransform(scaleX: scaleX, y: scaleY))
            .concatenating(CGAffineTransform(translationX: bottomCenter.x, y: bottomCenter.y))
        transform = transform.concatenating(
            CGAffineTransform(
                translationX: origin.x - scaledTopLeft.x,
                y: origin.y - scaledTopLeft.y
            )
        )
        let pivotScreen = CGPoint(x: origin.x + pivot.x, y: origin.y + pivot.y)
        let radians = CGFloat(angle * .pi / 180)
        transform = transform
            .concatenating(CGAffineTransform(translationX: -pivotScreen.x, y: -pivotScreen.y))
            .concatenating(CGAffineTransform(rotationAngle: radians))
            .concatenating(CGAffineTransform(translationX: pivotScreen.x, y: pivotScreen.y))
        transform = transform.concatenating(
            CGAffineTransform(translationX: pull.width, y: pull.height)
        )
        let centerScreen = CGPoint(x: origin.x + width / 2, y: origin.y + height / 2)
        transform = transform
            .concatenating(CGAffineTransform(translationX: -centerScreen.x, y: -centerScreen.y))
            .concatenating(CGAffineTransform(scaleX: focusScale, y: focusScale))
            .concatenating(CGAffineTransform(translationX: centerScreen.x, y: centerScreen.y))
        return transform
    }

    private static let geometryCacheLock = NSLock()
    private static var expandedStepCache: [UInt64: Double] = [:]
    private static var collapsedOriginCache: [UInt64: CGPoint] = [:]
    private static var localStackBoundsCache: [UInt64: CGRect] = [:]

    private static func bits(_ value: CGFloat) -> UInt64 {
        Double(value).bitPattern
    }

    private static func bits(_ value: Double) -> UInt64 {
        value.bitPattern
    }

    private static func geometryKey(_ parts: UInt64...) -> UInt64 {
        var hasher = Hasher()
        for part in parts {
            hasher.combine(part)
        }
        return UInt64(bitPattern: Int64(hasher.finalize()))
    }

    private static func cachedGeometry<T>(
        _ cache: inout [UInt64: T],
        key: UInt64,
        make: () -> T
    ) -> T {
        geometryCacheLock.lock()
        if let hit = cache[key] {
            geometryCacheLock.unlock()
            return hit
        }
        geometryCacheLock.unlock()
        let value = make()
        geometryCacheLock.lock()
        if cache.count > 64 {
            cache.removeAll(keepingCapacity: true)
        }
        cache[key] = value
        geometryCacheLock.unlock()
        return value
    }

}
