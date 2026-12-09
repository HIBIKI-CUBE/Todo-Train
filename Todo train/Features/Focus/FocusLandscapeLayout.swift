//
//  FocusLandscapeLayout.swift
//  Todo train
//

import CoreGraphics

enum FocusLandscapeLayout {
    static let controlContentWidth: CGFloat = 210
    static let reestimateControlFraction: CGFloat = 0.46

    static func controlColumnWidth(
        containerWidth: CGFloat,
        trailingInset: CGFloat,
        isReestimating: Bool
    ) -> CGFloat {
        if isReestimating {
            return containerWidth * reestimateControlFraction
        }
        return controlContentWidth + max(trailingInset, 0)
    }

    static func timerFontSize(in size: CGSize) -> CGFloat {
        min(size.width * 0.48, size.height * 0.9, 260)
    }

    static func plannedEndX(gaugeWidth: CGFloat) -> CGFloat {
        gaugeWidth * CGFloat(CockpitGaugeRange.plannedSpan)
    }
}