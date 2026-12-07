import UIKit

/// Digit and caption font sizes in the ring (spec §6.2), chosen by measuring lines with UIFont.
///
/// The caption ("left", "min", "days") sits under the digit, below the ring's center, where the inner
/// circle is narrower than its diameter. The caption width is compared with the chord at its baseline
/// (the bottom edge of the letters is the widest place that must fit). If the caption
/// doesn't fit, it shrinks first (down to `minUnitScale`), then the digit (down to `minNumberScale`),
/// and only then the caption gets smaller still. So the word is always whole, without an ellipsis.
struct RingTextFit: Equatable {
    var numberSize: CGFloat
    var unitSize: CGFloat
    /// The width the caption is set into: the chord minus the gap to the ring.
    var unitWidth: CGFloat

    /// Gap between the caption and the ring's inner edge on each side.
    static let gap: CGFloat = 1
    static let step: CGFloat = 0.25

    /// - Parameters:
    ///   - innerRadius: radius of the inner edge of the ring track.
    ///   - maxWidth: the width the layout gives the line at all (the ring minus paddings).
    static func fit(
        unit: String,
        numberSize: CGFloat,
        unitSize: CGFloat,
        spacing: CGFloat,
        innerRadius: CGFloat,
        maxWidth: CGFloat,
        minUnitScale: CGFloat = 0.8,
        minNumberScale: CGFloat = 0.75,
        numberWeight: UIFont.Weight = .heavy,
        unitWeight: UIFont.Weight = .regular
    ) -> RingTextFit {
        func chordAt(number: CGFloat, unitSize: CGFloat) -> CGFloat {
            chord(
                numberSize: number, unitSize: unitSize, spacing: spacing, innerRadius: innerRadius,
                numberWeight: numberWeight, unitWeight: unitWeight
            )
        }
        func attempt(number: CGFloat, unitSize: CGFloat) -> RingTextFit? {
            let width = Swift.min(maxWidth, chordAt(number: number, unitSize: unitSize))
            guard textWidth(unit, size: unitSize, weight: unitWeight) <= width else { return nil }
            return RingTextFit(numberSize: number, unitSize: unitSize, unitWidth: width)
        }

        guard !unit.isEmpty else {
            return RingTextFit(numberSize: numberSize, unitSize: unitSize, unitWidth: 0)
        }
        let unitFloor = unitSize * minUnitScale
        let numberFloor = (numberSize * minNumberScale).rounded(.down)

        var number = numberSize
        while number >= numberFloor {
            var size = unitSize
            while size >= unitFloor - 0.001 {
                if let result = attempt(number: number, unitSize: size) { return result }
                size -= step
            }
            number -= 1
        }

        // At the minimal digit the caption keeps shrinking until it fits.
        var size = unitFloor - step
        while size > 4 {
            if let result = attempt(number: numberFloor, unitSize: size) { return result }
            size -= step
        }
        let width = Swift.min(maxWidth, chordAt(number: numberFloor, unitSize: 4))
        return RingTextFit(numberSize: numberFloor, unitSize: 4, unitWidth: width)
    }

    /// Line width (by default the regular weight of the system font, like the caption in `RingView`).
    static func textWidth(_ text: String, size: CGFloat, weight: UIFont.Weight = .regular) -> CGFloat {
        let font = UIFont.systemFont(ofSize: size, weight: weight)
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    /// Chord of the inner circle at the caption's baseline. Digit and caption are a `VStack`
    /// centered in the ring; line heights are the fonts' `lineHeight`, as SwiftUI lays them out.
    static func chord(
        numberSize: CGFloat,
        unitSize: CGFloat,
        spacing: CGFloat,
        innerRadius: CGFloat,
        numberWeight: UIFont.Weight = .heavy,
        unitWeight: UIFont.Weight = .regular
    ) -> CGFloat {
        let numberLine = UIFont.systemFont(ofSize: numberSize, weight: numberWeight).lineHeight
        let unitFont = UIFont.systemFont(ofSize: unitSize, weight: unitWeight)
        let total = numberLine + spacing + unitFont.lineHeight
        // Distances downward from the ring center.
        let unitTop = total / 2 - unitFont.lineHeight
        let baseline = Swift.max(0, unitTop + unitFont.ascender)
        return chordWidth(atDistance: baseline, innerRadius: innerRadius)
    }

    /// Chord of the inner circle at `distance` from the center minus the gaps to the ring.
    static func chordWidth(atDistance distance: CGFloat, innerRadius: CGFloat) -> CGFloat {
        guard innerRadius > distance else { return 0 }
        let half = (innerRadius * innerRadius - distance * distance).squareRoot()
        return Swift.max(0, 2 * half - 2 * gap)
    }
}
