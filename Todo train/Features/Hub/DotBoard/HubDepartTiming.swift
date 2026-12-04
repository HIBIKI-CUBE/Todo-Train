//
//  HubDepartTiming.swift
//  Todo train
//
//  掲示板の先発の明滅と、発車の押し棒を押したあとの段取り。
//  輪の当たりと同じ波（DepartChevronWave）の位相で動くので、先発は輪と同時に点く。
//

import CoreGraphics
import Foundation

/// 先発の明滅。案 8。
/// ずっと点いている → 輪の当たりの直前 `offDuration` だけ消える → 当たりと同時に点き、そのまま点いている。
enum HubHeadBlink {
    enum Scope: Equatable {
        /// 「先発」の札だけ。
        case label
        /// 札と、題名・分数の行全体。
        case row
    }

    /// 明滅させる範囲。既定は札だけ。
    static let scope: Scope = .label
    /// 消えている長さ。輪に「消える長さ」は無いので、当たりの長さ（hitHold）にそろえた。
    static let offDuration: TimeInterval = DepartChevronWave.hitHold
    /// 消えているあいだの明るさ。点いていない点と同じくらい。
    static let unlitLevel: Double = 0.10

    /// 波の位相で消え始める時刻と点く時刻。0.469 秒と 0.559 秒。
    static var offStart: TimeInterval { DepartChevronWave.sweep - offDuration }
    static var offEnd: TimeInterval { DepartChevronWave.sweep }

    static func phase(at date: Date) -> TimeInterval {
        let cycle = DepartChevronWave.period
        var phase = date.timeIntervalSince(.distantPast).truncatingRemainder(dividingBy: cycle)
        if phase < 0 { phase += cycle }
        return phase
    }

    static func isLit(phase: TimeInterval) -> Bool {
        !(phase >= offStart && phase < offEnd)
    }

    static func isLit(at date: Date) -> Bool {
        isLit(phase: phase(at: date))
    }

    /// 先発の明るさ。空きと発車中は点いたまま。
    static func level(at date: Date, hasHead: Bool, departing: Bool) -> Double {
        guard hasHead, !departing else { return 1 }
        return isLit(at: date) ? 1 : unlitLevel
    }

    /// 次に点き消えが変わる時刻。
    static func nextEdge(after date: Date) -> Date {
        let current = phase(at: date)
        let cycle = DepartChevronWave.period
        let epsilon = 0.000_05
        let points = [offStart, offEnd]
        let wait: TimeInterval
        if let point = points.first(where: { $0 > current + epsilon }) {
            wait = point - current
        } else {
            wait = cycle - current + offStart
        }
        // 境界のわずかあとまで進める。和の端数で手前に落ちると、絵が変わらない。
        return date.addingTimeInterval(max(wait, 0.001) + 0.000_2)
    }
}

/// 発車を押してからの段取り。押し棒・矢羽根は OpeningPanelTiming と同じ値を使う。
enum HubDepartTimeline {
    /// 先発の題名が掲示板から消え、きっぷが出てくる。
    static let take: TimeInterval = 0.10
    static let emerge: TimeInterval = 0.10
    static let emergeDuration: TimeInterval = 0.26
    /// きっぷが右へ飛ぶ。現れ終わった時点から。
    /// 時間と勢いは Mac のいまやる発車（ImaYaruFlight.exitMs / exitPower）と同じ。
    static var fly: TimeInterval { emerge + emergeDuration }
    static let flyDuration: TimeInterval = 0.28
    static let flyPower: Double = 3
    /// 画面の右端を越える余白。いまやるの発車と同じ。
    static let flyEdge: CGFloat = 16
    /// 行が 1 段上がる。4 回に分けて送る。
    static let roll: TimeInterval = 0.50
    static let rollStep: TimeInterval = 0.032
    static let rollSteps = 4
    /// ここで乗車を始める。
    static let end: TimeInterval = 0.80

    static func barStage(at elapsed: TimeInterval) -> Int {
        let step = OpeningPanelTiming.departBarStep
        if elapsed < step { return 1 }
        if elapsed < step * 2 { return 2 }
        return 3
    }

    static func markLit(at elapsed: TimeInterval) -> Bool {
        elapsed >= OpeningPanelTiming.departMarkDelay
    }

    static var chevronFillTimes: [TimeInterval] {
        var cursor = OpeningPanelTiming.chevronLead
        return OpeningPanelTiming.chevronSteps.map { step in
            defer { cursor += step }
            return cursor
        }
    }

    static var columnOn: TimeInterval {
        OpeningPanelTiming.chevronLead + OpeningPanelTiming.chevronSteps.reduce(0, +)
    }

    static func chevronFill(at elapsed: TimeInterval) -> Int {
        chevronFillTimes.filter { elapsed >= $0 }.count
    }

    static func columnLit(at elapsed: TimeInterval) -> Bool {
        elapsed >= columnOn && elapsed < columnOn + OpeningPanelTiming.departColumnFlash
    }

    static func isTaken(at elapsed: TimeInterval) -> Bool {
        elapsed >= take
    }

    /// 行送りの段。0 は送る前、`rollSteps` で 1 段ぶん上がりきる。
    static func rollStage(at elapsed: TimeInterval) -> Int {
        guard elapsed >= roll else { return 0 }
        return min(rollSteps, Int(((elapsed - roll) / rollStep).rounded(.down)) + 1)
    }

    /// きっぷの位置。ハブ全体の座標での中心・倍率・回転・不透明度。
    struct TicketPose: Equatable {
        var center: CGPoint
        var scale: CGFloat
        var rotationDegrees: Double
        var opacity: Double
    }

    static func ticketPose(
        at elapsed: TimeInterval,
        boardFrame: CGRect,
        canvasWidth: CGFloat,
        headRowY: CGFloat,
        windowCenterY: CGFloat,
        cardWidth: CGFloat
    ) -> TicketPose? {
        guard elapsed >= emerge, cardWidth > 0 else { return nil }
        let finalScale: CGFloat = 1
        let startScale: CGFloat = 0.2
        let u = clamp01((elapsed - emerge) / emergeDuration)
        let eased = 1 - pow(1 - u, 3)
        let scale = startScale + (finalScale - startScale) * CGFloat(eased)
        let settledX = boardFrame.midX
        let settledY = boardFrame.minY + headRowY + (windowCenterY - headRowY) * CGFloat(eased)
        var x = settledX
        if elapsed >= fly {
            // 高さを変えず、加速しながら画面の右の外まで進む。
            let f = clamp01((elapsed - fly) / flyDuration)
            let g = pow(f, flyPower)
            let destinationX = canvasWidth + cardWidth * scale / 2 + flyEdge
            x = settledX + CGFloat(g) * (destinationX - settledX)
        }
        return TicketPose(
            center: CGPoint(x: x, y: settledY),
            scale: scale,
            rotationDegrees: 0,
            opacity: min(1, u * 3.2)
        )
    }

    private static func clamp01(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }
}
