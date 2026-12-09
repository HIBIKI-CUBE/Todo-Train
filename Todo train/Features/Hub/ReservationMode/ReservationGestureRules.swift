//
//  ReservationGestureRules.swift
//  Todo train
//

import CoreGraphics
import Foundation

enum ReservationGestureRules {
    static let directionLockDistance: CGFloat = 8
    static let liftHitPadding: CGFloat = 12
    static let inertiaFactor: CGFloat = 0.22
    static let swallowProximity: CGFloat = 36
    static let swallowFlickMinDistance: CGFloat = 24
    static let swallowFlickVelocity: CGFloat = 900
    static let velocityWindowSeconds: TimeInterval = 0.090
    static let swallowSpeed: CGFloat = 6000
    static let fullNoticeDurationSeconds: TimeInterval = 1.8

    enum DragDirection: Equatable {
        case undecided
        case lift
        case scroll
        case ignore
    }

    /// 最初の 8pt で方向を判定する。決まったあとは変わらない。
    static func resolveDirection(
        startPoint: CGPoint,
        translation: CGSize,
        centerCardRect: CGRect
    ) -> DragDirection {
        let dx = translation.width
        let dy = translation.height
        guard hypot(dx, dy) >= directionLockDistance else {
            return .undecided
        }
        if abs(dy) > abs(dx) {
            let expanded = centerCardRect.insetBy(dx: -liftHitPadding, dy: -liftHitPadding)
            if dy < 0, expanded.contains(startPoint) {
                return .lift
            }
            return .ignore
        }
        return .scroll
    }

    /// 指と 1:1 の横送り位置。端を越えると重くなる。
    static func scrollPosition(
        startPosition: CGFloat,
        translationX: CGFloat,
        itemCount: Int,
        step: CGFloat = ReservationFlowLayout.firstStep
    ) -> CGFloat {
        guard itemCount > 0 else { return 0 }
        let raw = startPosition - translationX / max(1, step)
        let maxIndex = CGFloat(itemCount - 1)
        if raw < 0 {
            let overshoot = -raw
            return -(overshoot * 0.28 / (1 + overshoot * 0.6))
        }
        if raw > maxIndex {
            let overshoot = raw - maxIndex
            return maxIndex + (overshoot * 0.28 / (1 + overshoot * 0.6))
        }
        return raw
    }

    /// 離したときの慣性スナップ先（位置 − 速度 ÷ 137 × 0.22 の四捨五入、端で頭打ち）。
    static func snapTargetIndex(
        position: CGFloat,
        velocityX: CGFloat,
        itemCount: Int,
        step: CGFloat = ReservationFlowLayout.firstStep
    ) -> Int {
        guard itemCount > 0 else { return 0 }
        let projected = position - (velocityX / max(1, step)) * inertiaFactor
        let rounded = Int(projected.rounded())
        return min(max(rounded, 0), itemCount - 1)
    }

    /// 吸い込みの条件（ドラッグ中）：上端がスリット中心 + 36 以内、または 24pt 以上動いて上向き 900pt/s 超。
    static func shouldSwallowWhileDragging(
        ticketTopY: CGFloat,
        slitCenterY: CGFloat,
        upwardDistance: CGFloat,
        upwardVelocity: CGFloat
    ) -> Bool {
        if ticketTopY <= slitCenterY + swallowProximity {
            return true
        }
        if upwardDistance >= swallowFlickMinDistance && upwardVelocity > swallowFlickVelocity {
            return true
        }
        return false
    }

    /// 吸い込みの条件（指を離した瞬間）：上端がスリット中心 + 36 以内、または上向き 900pt/s 超。
    static func shouldSwallowOnRelease(
        ticketTopY: CGFloat,
        slitCenterY: CGFloat,
        upwardVelocity: CGFloat
    ) -> Bool {
        ticketTopY <= slitCenterY + swallowProximity || upwardVelocity > swallowFlickVelocity
    }

    /// 満杯時にスリットの縁を越えた量 o に対する抵抗量：o × 0.18 ÷ (1 + o ÷ 50)
    static func fullResistance(overshoot o: CGFloat) -> CGFloat {
        guard o > 0 else { return 0 }
        return o * 0.18 / (1 + o / 50)
    }

    /// 持ち上げ時の表示 Y オフセット（上向きだけ。満杯時はスリットの縁で重い抵抗）。
    static func liftOffsetY(
        translationY: CGFloat,
        slitStopOffsetY: CGFloat,
        isFull: Bool
    ) -> CGFloat {
        let upward = min(0, translationY)
        guard isFull else { return upward }
        if upward < slitStopOffsetY {
            let overshoot = slitStopOffsetY - upward
            return slitStopOffsetY - fullResistance(overshoot: overshoot)
        }
        return upward
    }

    /// 動かさずに脇の切符（1 枚か 2 枚隣）を叩いたとき、その切符のインデックスを返す。
    static func tappedSideIndex(
        at point: CGPoint,
        currentPosition: CGFloat,
        itemCount: Int,
        centerX: CGFloat,
        centerY: CGFloat
    ) -> Int? {
        guard itemCount > 1 else { return nil }
        let centerIndex = min(max(Int(currentPosition.rounded()), 0), itemCount - 1)
        let centerRect = ReservationFlowLayout.projectedCardRect(
            distance: CGFloat(centerIndex) - currentPosition,
            centerX: centerX,
            centerY: centerY
        )
        if centerRect.contains(point) {
            return nil
        }
        for delta in [-1, 1, -2, 2] {
            let candidate = centerIndex + delta
            guard candidate >= 0 && candidate < itemCount else { continue }
            let rect = ReservationFlowLayout.projectedCardRect(
                distance: CGFloat(candidate) - currentPosition,
                centerX: centerX,
                centerY: centerY
            )
            if rect.contains(point) {
                return candidate
            }
        }
        return nil
    }
}

/// 直近 90ms の移動サンプルから速度（pt/s）を出す。
struct ReservationVelocityTracker {
    struct Sample: Equatable {
        var time: TimeInterval
        var point: CGPoint
    }

    private(set) var samples: [Sample] = []
    let window: TimeInterval

    init(window: TimeInterval = ReservationGestureRules.velocityWindowSeconds) {
        self.window = window
    }

    mutating func reset() {
        samples.removeAll(keepingCapacity: true)
    }

    mutating func add(point: CGPoint, at time: TimeInterval) {
        samples.append(Sample(time: time, point: point))
        prune(now: time)
    }

    mutating func prune(now: TimeInterval) {
        let cutoff = now - window
        while samples.count > 2, samples[1].time < cutoff {
            samples.removeFirst()
        }
    }

    func velocity(at now: TimeInterval) -> CGVector {
        guard let last = samples.last else { return .zero }
        if now - last.time > window {
            return .zero
        }
        let cutoff = now - window
        let anchor = samples.first(where: { $0.time >= cutoff }) ?? samples.first!
        let dt = last.time - anchor.time
        guard dt >= 0.004 else { return .zero }
        return CGVector(
            dx: (last.point.x - anchor.point.x) / dt,
            dy: (last.point.y - anchor.point.y) / dt
        )
    }
}
