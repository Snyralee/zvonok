import UIKit

/// The small widget's "next" row (stage 5.2): icon, subject name and the time on the right.
///
/// The name is always shown in full — no ellipsis and no short name. Sizes are computed
/// by measuring lines with UIFont, like the ring caption (`RingTextFit`):
/// 1. one line: the font shrinks from 12.5 to 10 pt (the icon and spacing may tighten a little);
/// 2. doesn't fit — the name wraps by words onto a second line; the time is on the right of the first
///    line, and if the first word doesn't fit next to the time — on the right of the last line
///    or on its own line on the right;
/// 3. still doesn't fit — a third line (long names like "Основы безопасности
///    жизнедеятельности" physically don't fit into two lines at 10 pt);
/// 4. only then — a break inside a word with a hyphen;
/// 5. and if it still doesn't fit at 10 pt — the second and third lines start under the icon,
///    full width (in SF, "жизнедеятельности" at 10 pt is wider than the space right of the icon).
/// If it doesn't fit with the change dot before the name, the dot goes onto the icon's corner (as in the large
/// widget). Line heights are checked against the space left under the ring (`SmallLayout`).
struct NextLineFit: Equatable {
    /// A name line. `hyphen` — a break inside a word: a hyphen is drawn at the end,
    /// and when the name is joined back the next line is attached without a space.
    struct Line: Equatable {
        var text: String
        var hyphen = false

        var display: String { hyphen && !text.hasSuffix("-") ? text + "-" : text }
    }

    /// Where the time goes.
    enum TimePlacement: Equatable {
        /// On the right of the name's first line.
        case first
        /// On the right of the name's last line.
        case last
        /// On its own line under the name, on the right.
        case own
    }

    var lines: [Line]
    /// Font size of the name and the time.
    var size: CGFloat
    var badgeSize: CGFloat
    var spacing: CGFloat
    var marked: Bool
    /// The change dot sits on the icon's corner, not before the name.
    var dotOnBadge = false
    var hasTime: Bool
    var time: TimePlacement = .first
    /// Lines after the first start under the icon, not under the name.
    var hang = false

    static let maxSize: CGFloat = 12.5
    static let minSize: CGFloat = 10
    static let step: CGFloat = 0.25
    static let maxLines = 3
    static let dotSize: CGFloat = 6
    /// Margin for a mismatch between measuring and the SwiftUI layout.
    static let slack: CGFloat = 1

    private struct Metrics {
        var badge: CGFloat
        var spacing: CGFloat
    }

    private static let metrics = [Metrics(badge: 20, spacing: 7), Metrics(badge: 18, spacing: 5)]

    /// Left inset of the name lines: the icon and, if present, the change dot.
    var indent: CGFloat { badgeSize + spacing + (marked && !dotOnBadge ? Self.dotSize + spacing : 0) }

    var lineHeight: CGFloat { Self.lineHeight(size: size) }

    /// Number of text lines, the time line included.
    var rows: Int { lines.count + (hasTime && time == .own ? 1 : 0) }

    /// Downward shift of the lines so the first line is centered on the icon.
    var textTop: CGFloat { Swift.max(0, (badgeSize - lineHeight) / 2) }

    /// Downward shift of the icon if the line is taller than the icon.
    var badgeTop: CGFloat { Swift.max(0, (lineHeight - badgeSize) / 2) }

    /// Height of the whole "next" row.
    var height: CGFloat { Swift.max(badgeSize, textTop + CGFloat(rows) * lineHeight) }

    /// The name joined back from the lines (to check nothing got lost).
    var joinedTitle: String {
        var result = ""
        var glue = ""
        for line in lines {
            result += glue + line.text
            glue = line.hyphen ? "" : " "
        }
        return result
    }

    /// Left inset of the line at `index` (the `.own` time line has index `lines.count`).
    func lineIndent(_ index: Int) -> CGFloat {
        index == 0 || !hang ? indent : 0
    }

    /// Width available to the name line at `index` (with the time on the right taken into account).
    func lineWidth(_ index: Int, width: CGFloat, subtitle: String?) -> CGFloat {
        let rest = width - lineIndent(index)
        guard let subtitle else { return rest }
        let besideTime = (time == .first && index == 0) || (time == .last && index == lines.count - 1)
        return besideTime ? rest - Self.timeWidth(subtitle, size: size) - spacing : rest
    }

    /// - Parameters:
    ///   - width: the widget's content width.
    ///   - maxHeight: the height the layout can give the "next" row.
    static func fit(title: String, subtitle: String?, marked: Bool, width: CGFloat, maxHeight: CGFloat) -> NextLineFit {
        func attempt(
            rows: Int, size: CGFloat, metrics: Metrics, dotOnBadge: Bool, time: TimePlacement, breakWords: Bool, hang: Bool = false
        ) -> NextLineFit? {
            var result = NextLineFit(
                lines: [], size: size, badgeSize: metrics.badge, spacing: metrics.spacing,
                marked: marked, dotOnBadge: dotOnBadge, hasTime: subtitle != nil, time: time, hang: hang
            )
            let first = width - result.lineIndent(0)
            let rest = width - result.lineIndent(1)
            let timeSpace = subtitle.map { Self.timeWidth($0, size: size) + metrics.spacing } ?? 0
            let lines: [Line]?
            switch time {
            case .first:
                lines = first - timeSpace > 0
                    ? wrap(title, size: size, first: first - timeSpace, rest: rest, maxLines: rows, breakWords: breakWords)
                    : nil
            case .last:
                lines = wrap(title, size: size, first: first, rest: rest, maxLines: rows, breakWords: breakWords)
            case .own:
                lines = rows > 1 ? wrap(title, size: size, first: first, rest: rest, maxLines: rows - 1, breakWords: breakWords) : nil
            }
            guard let lines, !lines.isEmpty else { return nil }
            result.lines = lines
            if time == .last, let last = lines.last,
               titleWidth(last.display, size: size) > (lines.count == 1 ? first : rest) - timeSpace - slack {
                return nil
            }
            guard result.rows <= rows, result.height <= maxHeight else { return nil }
            return result
        }

        let sizes = Array(stride(from: maxSize, through: minSize - 0.001, by: -step))
        let placements: [TimePlacement] = subtitle == nil ? [.first] : [.first, .last, .own]
        let dotModes = marked ? [false, true] : [false]
        for hang in [false, true] {
            for rows in (hang ? 2 : 1)...maxLines {
                // First break only by words, then inside a word.
                for breakWords in rows == 1 ? [false] : [false, true] {
                    for time in rows == 1 ? [TimePlacement.first] : placements {
                        for dotOnBadge in dotModes {
                            for size in sizes {
                                for metric in metrics {
                                    if let result = attempt(
                                        rows: rows, size: size, metrics: metric, dotOnBadge: dotOnBadge,
                                        time: time, breakWords: breakWords, hang: hang
                                    ) {
                                        return result
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // A really long name: smaller than 10 pt, but whole.
        let compact = metrics[metrics.count - 1]
        var size = minSize - step
        while size >= 6 {
            for rows in 1...maxLines {
                if let result = attempt(rows: rows, size: size, metrics: compact, dotOnBadge: marked, time: .first, breakWords: true, hang: true) {
                    return result
                }
            }
            size -= step
        }
        var result = NextLineFit(
            lines: [], size: 6, badgeSize: compact.badge, spacing: compact.spacing,
            marked: marked, dotOnBadge: marked, hasTime: subtitle != nil, time: .own, hang: true
        )
        result.lines = wrap(title, size: 6, first: width - result.indent, rest: width, maxLines: 20, breakWords: true)
            ?? [Line(text: title)]
        return result
    }

    /// Wrapping the name: the first line is `first` wide (time on the right), the rest are `rest`.
    /// `nil` if it doesn't fit into `maxLines` lines.
    static func wrap(_ title: String, size: CGFloat, first: CGFloat, rest: CGFloat, maxLines: Int, breakWords: Bool) -> [Line]? {
        var words = title.split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [Line(text: title)] }
        var lines: [Line] = []
        var current = ""
        var index = 0

        func fits(_ text: String) -> Bool {
            titleWidth(text, size: size) <= (lines.isEmpty ? first : rest) - slack
        }

        while index < words.count {
            guard lines.count < maxLines else { return nil }
            let word = words[index]
            let candidate = current.isEmpty ? word : current + " " + word
            if fits(candidate) {
                current = candidate
                index += 1
            } else if !current.isEmpty {
                lines.append(Line(text: current))
                current = ""
            } else {
                // Even a single word doesn't fit on the line.
                guard breakWords else { return nil }
                let characters = Array(word)
                var cut = 0
                if characters.count >= 4 {
                    for length in stride(from: characters.count - 2, through: 2, by: -1) {
                        let part = Line(text: String(characters[..<length]), hyphen: true)
                        if fits(part.display) {
                            cut = length
                            break
                        }
                    }
                }
                guard cut > 0 else { return nil }
                lines.append(Line(text: String(characters[..<cut]), hyphen: true))
                words[index] = String(characters[cut...])
            }
        }
        if !current.isEmpty {
            guard lines.count < maxLines else { return nil }
            lines.append(Line(text: current))
        }
        return lines
    }

    static func titleFont(size: CGFloat) -> UIFont { UIFont.systemFont(ofSize: size, weight: .bold) }
    static func timeFont(size: CGFloat) -> UIFont { UIFont.systemFont(ofSize: size, weight: .regular) }

    static func titleWidth(_ text: String, size: CGFloat) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: titleFont(size: size)]).width)
    }

    static func timeWidth(_ text: String, size: CGFloat) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: timeFont(size: size)]).width)
    }

    static func lineHeight(size: CGFloat) -> CGFloat {
        Swift.max(titleFont(size: size).lineHeight, timeFont(size: size).lineHeight)
    }
}

/// Vertical layout of the small widget: title, ring, separator and the "next" row.
/// If a two- or three-line "next" row doesn't fit into the normal spacing, the spacing tightens.
enum SmallLayout {
    static let titleSize: CGFloat = 16
    static let rowTop: CGFloat = 7
    static let compactRowTop: CGFloat = 3
    static let spacer: CGFloat = 4
    static let compactSpacer: CGFloat = 1
    static let divider: CGFloat = 1
    /// Margin for SwiftUI's rounding of line heights.
    static let margin: CGFloat = 2

    /// Title, ring, separator and margin — everything except the spacing and the "next" row.
    static var fixedHeight: CGFloat {
        UIFont.systemFont(ofSize: titleSize, weight: .bold).lineHeight + SmallRing.diameter + divider + margin
    }

    /// How much height the "next" row may take with tightened spacing.
    static func nextRowBudget(height: CGFloat) -> CGFloat {
        height - fixedHeight - compactRowTop - 2 * compactSpacer
    }

    /// Whether the spacing must tighten for a "next" row of height `rowHeight`.
    static func isCompact(height: CGFloat, rowHeight: CGFloat) -> Bool {
        height - fixedHeight - rowHeight < rowTop + 2 * spacer
    }

    /// Content width and height from the widget size (paddings as in `HomeWidgetView`).
    static func contentSize(widget: CGSize) -> CGSize {
        CGSize(width: widget.width - 2 * HomeWidgetView.horizontalPadding, height: widget.height - 2 * HomeWidgetView.verticalPadding)
    }
}
