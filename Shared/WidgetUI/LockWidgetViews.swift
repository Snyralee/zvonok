import SwiftUI
import UIKit

// Lock screen widgets (spec §6.3, designs/widget-designs.html, "Lock screen" block).
// Monochrome: iOS recolors them itself, so the only color is white with opacity.
// The background (AccessoryWidgetBackground or the in-app preview) is drawn by whoever shows them.

/// Content sizes derived from the real cell size (spec §6.3).
///
/// iOS sets the lock screen cells: the circular widget is one of four cells in the row under the clock
/// (68–76 pt depending on the iPhone model), the rectangular one is two. They can't be made bigger, so
/// fonts, ring and margins are computed from the cell height to fill it like the system widgets.
struct LockLayout: Equatable {
    struct Circular: Equatable {
        var lineWidth: CGFloat
        /// Inset from the cell edge to the middle of the ring line.
        var inset: CGFloat
        /// Radius of the inner edge of the ring track.
        var innerRadius: CGFloat
        var numberSize: CGFloat
        var captionSize: CGFloat
        /// Spacing between the digit and the caption (negative — lines closer together).
        var spacing: CGFloat
        /// Chord of the inner circle at the top of the digits.
        var numberWidth: CGFloat
        /// Chord of the inner circle at the caption's baseline.
        var captionWidth: CGFloat
    }

    struct Rectangular: Equatable {
        var titleSize: CGFloat
        var lineSize: CGFloat
        var barHeight: CGFloat
        var spacing: CGFloat
        var horizontalPadding: CGFloat
        var verticalPadding: CGFloat
    }

    /// Digit and caption sizes are chosen by measuring with UIFont, as in `RingTextFit`:
    /// the caption sits below the center, where the circle is narrower, so it is compared with the chord at its own
    /// baseline. If it doesn't fit — a smaller caption, then digit, then caption again;
    /// the word stays whole, without an ellipsis (spec §4.2, §10.1).
    static func circular(side: CGFloat, number: String, caption: String?) -> Circular {
        let line = max(3, (side * 0.075).rounded())
        let inset = line / 2 + side * 0.03
        let innerRadius = side / 2 - inset - line / 2
        let caption = (caption?.isEmpty == false) ? caption : nil
        let baseNumber = (side * (caption != nil ? 0.36 : 0.42)).rounded()
        let baseCaption = (side * 0.155).rounded()
        let spacing = caption != nil ? -baseCaption * 0.1 : 0

        var numberSize = baseNumber
        var captionSize = baseCaption
        if let caption {
            let fit = RingTextFit.fit(
                unit: caption,
                numberSize: baseNumber,
                unitSize: baseCaption,
                spacing: spacing,
                innerRadius: innerRadius,
                maxWidth: 2 * innerRadius,
                minUnitScale: 0.8,
                minNumberScale: 0.7,
                numberWeight: .bold,
                unitWeight: .semibold
            )
            numberSize = fit.numberSize
            captionSize = fit.unitSize
        }

        // The digit ("1:10", "194") must not overlap the ring either: its width is by the chord at the top of the digits.
        // A smaller digit lets the caption rise toward the center, where its chord only gets wider.
        let numberFloor = (baseNumber * 0.5).rounded(.down)
        var numberWidth = numberChord(numberSize, captionSize: caption != nil ? captionSize : nil, spacing: spacing, innerRadius: innerRadius)
        while numberSize > numberFloor, numberTextWidth(number, size: numberSize) > numberWidth {
            numberSize -= 0.5
            numberWidth = numberChord(numberSize, captionSize: caption != nil ? captionSize : nil, spacing: spacing, innerRadius: innerRadius)
        }
        let captionWidth = caption == nil ? 0 : RingTextFit.chord(
            numberSize: numberSize,
            unitSize: captionSize,
            spacing: spacing,
            innerRadius: innerRadius,
            numberWeight: .bold,
            unitWeight: .semibold
        )

        return Circular(
            lineWidth: line,
            inset: inset,
            innerRadius: innerRadius,
            numberSize: numberSize,
            captionSize: captionSize,
            spacing: spacing,
            numberWidth: numberWidth,
            captionWidth: captionWidth
        )
    }

    /// Width of the ring digit (bold font with equal-width digits, like `.monospacedDigit()`).
    static func numberTextWidth(_ text: String, size: CGFloat) -> CGFloat {
        let font = UIFont.monospacedDigitSystemFont(ofSize: size, weight: .bold)
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    /// The chord at the digits' edge farthest from the center: their top (with a caption the digit sits above the center)
    /// or their baseline (without a caption the digit is centered).
    static func numberChord(_ numberSize: CGFloat, captionSize: CGFloat?, spacing: CGFloat, innerRadius: CGFloat) -> CGFloat {
        let font = UIFont.monospacedDigitSystemFont(ofSize: numberSize, weight: .bold)
        var total = font.lineHeight
        if let captionSize {
            total += spacing + UIFont.systemFont(ofSize: captionSize, weight: .semibold).lineHeight
        }
        // Distances from the ring center, downward is positive.
        let baseline = -total / 2 + font.ascender
        let top = baseline - font.capHeight
        let distance = max(abs(top), abs(baseline))
        return RingTextFit.chordWidth(atDistance: distance, innerRadius: innerRadius)
    }

    /// `threeLines` — a third text line instead of the bar (day off).
    static func rectangular(height: CGFloat, threeLines: Bool) -> Rectangular {
        Rectangular(
            titleSize: (height * (threeLines ? 0.24 : 0.28)).rounded(),
            lineSize: (height * (threeLines ? 0.195 : 0.22)).rounded(),
            barHeight: max(3, (height * 0.065).rounded()),
            spacing: (height * 0.02).rounded(),
            horizontalPadding: (height * 0.14).rounded(),
            verticalPadding: (height * 0.08).rounded()
        )
    }

    /// Content height of the rectangular widget at these sizes — to check that everything fits.
    static func rectangularContentHeight(_ layout: Rectangular, threeLines: Bool) -> CGFloat {
        let title = UIFont.systemFont(ofSize: layout.titleSize, weight: .bold).lineHeight
        let line = UIFont.systemFont(ofSize: layout.lineSize).lineHeight
        let third = threeLines ? line : layout.barHeight
        return title + line + third + 2 * layout.spacing + 2 * layout.verticalPadding
    }
}

/// `accessoryCircular`: progress ring, minutes in the center, the room under them.
struct LockCircularView: View {
    let content: LockContent

    var body: some View {
        GeometryReader { (proxy: GeometryProxy) in
            let side = min(proxy.size.width, proxy.size.height)
            let layout = LockLayout.circular(side: side, number: content.ringNumber, caption: content.ringCaption)
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.25), lineWidth: layout.lineWidth)
                Circle()
                    .trim(from: 0, to: max(0, min(1, content.ringProgress)))
                    .stroke(Color.white, style: StrokeStyle(lineWidth: layout.lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                // Sizes are already fitted to the chords; shrinking is only a safeguard against a measuring mismatch.
                VStack(spacing: layout.spacing) {
                    Text(verbatim: content.ringNumber)
                        .font(.system(size: layout.numberSize, weight: .bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: layout.numberWidth)
                    if let caption = content.ringCaption, !caption.isEmpty {
                        Text(verbatim: caption)
                            .font(.system(size: layout.captionSize, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .frame(maxWidth: layout.captionWidth)
                    }
                }
            }
            .padding(layout.inset)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .foregroundColor(.white)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: content.accessibilityLabel))
    }
}

/// `accessoryRectangular`: "Physics · 312", "until 10:30 · next Algebra", a thin progress bar.
struct LockRectangularView: View {
    let content: LockContent

    var body: some View {
        GeometryReader { (proxy: GeometryProxy) in
            let threeLines = content.progress == nil && content.extra != nil
            let layout = LockLayout.rectangular(height: proxy.size.height, threeLines: threeLines)
            VStack(alignment: .leading, spacing: layout.spacing) {
                Text(verbatim: content.title)
                    .font(.system(size: layout.titleSize, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let detail = content.detail {
                    line(detail, size: layout.lineSize)
                }
                Spacer(minLength: 0)
                if let progress = content.progress {
                    LockProgressBar(progress: progress)
                        .frame(height: layout.barHeight)
                } else if let extra = content.extra {
                    line(extra, size: layout.lineSize)
                }
            }
            .padding(.horizontal, layout.horizontalPadding)
            .padding(.vertical, layout.verticalPadding)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
        }
        .foregroundColor(.white)
        .accessibilityElement(children: .combine)
    }

    private func line(_ text: String, size: CGFloat) -> some View {
        Text(verbatim: text)
            .font(.system(size: size, weight: .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .opacity(0.85)
    }
}

/// `accessoryInline`: the line above the clock. Font and color are set by the system.
struct LockInlineView: View {
    let content: LockContent

    var body: some View {
        Text(verbatim: content.inline)
    }
}

struct LockProgressBar: View {
    let progress: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.25))
                Capsule()
                    .fill(Color.white)
                    .frame(width: proxy.size.width * max(0, min(1, progress)))
            }
        }
    }
}
