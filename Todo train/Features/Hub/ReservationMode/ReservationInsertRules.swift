//
//  ReservationInsertRules.swift
//  Todo train
//
//  予約モードで、きっぷを列のどこに入れるかを決める純関数。
//  位置は「行と行のあいだ」の番号。0 が先頭、予約の本数が末尾。▶ー の印がその位置を指す。
//

import CoreGraphics
import Foundation

enum ReservationInsertRules {
    /// 印の当たりの高さ（pt）。行のあいだの線を中心に、上下に半分ずつ。
    static let seamBandHeight: CGFloat = 22

    /// 印と隙間を出すか。入れるきっぷがあり、列に空きがあるとき。満杯のときは出さない。
    static func showsMarker(
        reservationCount: Int,
        hasTicketsToInsert: Bool,
        capacity: Int = SessionManager.nextRideQueueCapacity
    ) -> Bool {
        hasTicketsToInsert && reservationCount < capacity
    }

    /// 指定した位置を、いまの本数に収めた番号にする。`nil` は末尾。
    static func effectiveIndex(requested: Int?, reservationCount: Int) -> Int {
        let count = max(0, reservationCount)
        guard let requested else { return count }
        return min(max(requested, 0), count)
    }

    /// 選んだ番号を、覚えておく形にする。末尾は `nil` にして、本数が増減しても末尾に付いていく。
    static func requested(forSeam index: Int, reservationCount: Int) -> Int? {
        let count = max(0, reservationCount)
        let clamped = min(max(index, 0), count)
        return clamped >= count ? nil : clamped
    }

    /// 指の高さにいちばん近い、行のあいだの番号。`seamYs` は隙間を開ける前の、行のあいだの高さ（上から順）。
    /// 隙間を開けたあとの高さで測ると、印が動くたびに判定の境が動いてしまう。
    static func nearestSeam(y: CGFloat, seamYs: [CGFloat]) -> Int {
        guard !seamYs.isEmpty else { return 0 }
        var best = 0
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for (index, seam) in seamYs.enumerated() {
            let distance = abs(y - seam)
            if distance < bestDistance {
                bestDistance = distance
                best = index
            }
        }
        return best
    }

    /// 行のあいだの番号に当たりを置く高さ。窓の外に出ないよう、上下を切る。
    static func seamBand(centerY: CGFloat, windowHeight: CGFloat) -> (top: CGFloat, height: CGFloat) {
        let top = max(0, centerY - seamBandHeight / 2)
        let bottom = min(windowHeight, centerY + seamBandHeight / 2)
        return (top, max(0, bottom - top))
    }

    /// 読み上げと、ヒントに出す位置の言い方。
    static func label(index: Int, reservationCount: Int) -> String {
        let count = max(0, reservationCount)
        let clamped = min(max(index, 0), count)
        if count == 0 || clamped == 0 { return "列の先頭" }
        if clamped >= count { return "列の末尾" }
        let roles = HubDotBoardComposer.roleNames
        let before = roles[min(clamped - 1, roles.count - 1)]
        let after = roles[min(clamped, roles.count - 1)]
        return "\(before)と\(after)のあいだ"
    }
}
