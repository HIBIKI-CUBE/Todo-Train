//
//  OpeningPanelMasterHold.swift
//  Todo train
//
//  MASTER を押し続けているあいだだけ、琥珀の輪を出す。
//

import SwiftUI

@Observable
final class OpeningPanelMasterHold {
    /// 押し始めの時点で電源が入っていた押し。
    var isPressing = false
    /// 0 から 1。1 秒で満タン。
    var progress: Double = 0
    /// 盤の電源。輪を出すかは押し始めの値だけを見る。
    var powered = false

    var showsRing: Bool { isPressing }

    /// 押し続けが成立した指離れを、短い押しとして捨てる。押し始めに電源が入っていたときだけ。
    static func suppressesFollowingTap(powered: Bool) -> Bool {
        powered
    }

    static func progress(elapsed: TimeInterval, holdSeconds: TimeInterval = 1) -> Double {
        guard holdSeconds > 0 else { return elapsed > 0 ? 1 : 0 }
        if elapsed <= 0 { return 0 }
        return min(1, elapsed / holdSeconds)
    }

    func beginPress(powered: Bool) {
        guard powered else {
            isPressing = false
            progress = 0
            return
        }
        isPressing = true
        progress = 0
    }

    func endPress() {
        isPressing = false
        progress = 0
    }
}

private struct OpeningPanelMasterHoldKey: EnvironmentKey {
    static let defaultValue = OpeningPanelMasterHold()
}

extension EnvironmentValues {
    var openingPanelMasterHold: OpeningPanelMasterHold {
        get { self[OpeningPanelMasterHoldKey.self] }
        set { self[OpeningPanelMasterHoldKey.self] = newValue }
    }
}
