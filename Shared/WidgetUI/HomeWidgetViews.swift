import AppIntents
import SwiftUI
import UIKit
import WidgetKit

/// Home screen widget size. Our own type so the same views are drawn in the app too (preview).
enum HomeWidgetSize: CaseIterable {
    case small, medium, large

    /// Sizes from the design designs/widget-b-v2.html (for the in-app preview).
    var designSize: CGSize {
        switch self {
        case .small: return CGSize(width: 158, height: 158)
        case .medium: return CGSize(width: 338, height: 158)
        case .large: return CGSize(width: 338, height: 354)
        }
    }
}

/// The S/M/L widget without a background. The background is drawn by `WidgetUnderlay` (via `adaptiveWidgetBackground`).
struct HomeWidgetView: View {
    let size: HomeWidgetSize
    let content: WidgetContent
    let palette: WidgetPalette
    /// The ‹ › buttons of the large widget (iOS 17+); `nil` — no buttons (iOS 16).
    var dayControls: WidgetDayControls?

    static let horizontalPadding: CGFloat = 15
    static let verticalPadding: CGFloat = 14

    var body: some View {
        Group {
            switch size {
            case .small:
                // The "next" row is laid out by the widget's real size (155 pt on the iPhone X).
                GeometryReader { proxy in
                    SmallHomeWidget(content: content, palette: palette, size: proxy.size)
                }
            case .medium: MediumHomeWidget(content: content, palette: palette)
            case .large: LargeHomeWidget(content: content, palette: palette, controls: dayControls)
            }
        }
        .padding(.horizontal, Self.horizontalPadding)
        .padding(.vertical, Self.verticalPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundColor(palette.foreground)
    }
}

/// Widget underlay (spec §6.2): theme color, a soft gradient of accent colors and a thin inner border.
struct WidgetUnderlay: View {
    let palette: WidgetPalette

    var body: some View {
        ZStack {
            palette.surface
            LinearGradient(
                colors: [palette.ring1.opacity(palette.isDark ? 0.18 : 0.16), palette.ring2.opacity(palette.isDark ? 0.18 : 0.15)],
                startPoint: .bottomLeading,
                endPoint: .topTrailing
            )
            ContainerRelativeShape()
                .strokeBorder(palette.border, lineWidth: 1)
        }
    }
}

// MARK: - Small (2×2)

/// The small widget's ring: diameter 60, thickness 11.
enum SmallRing {
    static let diameter: CGFloat = 60
    static let stroke: CGFloat = 11
    static let unitSize: CGFloat = 9
    /// Negative spacing eats the empty bottom of the digit line (room for descenders):
    /// the caption sits closer to the center, where the circle is wider, and digit and caption read as one block.
    static let unitSpacing: CGFloat = -4

    static func numberSize(_ number: String) -> CGFloat {
        number.count > 3 ? 16 : 22
    }
}

private struct SmallHomeWidget: View {
    let content: WidgetContent
    let palette: WidgetPalette
    /// Content size (without outer padding).
    let size: CGSize

    /// Layout of the "next" row, if it is shown.
    private var nextFit: NextLineFit? {
        guard content.message == nil, let next = content.smallNext else { return nil }
        return NextLineFit.fit(
            title: next.title,
            subtitle: next.subtitle,
            marked: next.isMarked,
            width: size.width,
            maxHeight: SmallLayout.nextRowBudget(height: size.height)
        )
    }

    var body: some View {
        let fit = nextFit
        let compact = fit.map { SmallLayout.isCompact(height: size.height, rowHeight: $0.height) } ?? false
        let spacer = compact ? SmallLayout.compactSpacer : SmallLayout.spacer
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                MarkedTitle(text: content.title, marked: content.titleMarked, size: SmallLayout.titleSize, dot: 6)
                Spacer(minLength: 0)
                if let counter = content.counter {
                    Text(verbatim: counter)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(palette.muted)
                        .fixedSize()
                }
            }

            Spacer(minLength: spacer)

            HStack(spacing: 10) {
                RingView(
                    diameter: SmallRing.diameter,
                    stroke: SmallRing.stroke,
                    ring: content.ring,
                    numberSize: SmallRing.numberSize(content.ring.number),
                    unitSize: SmallRing.unitSize,
                    unitSpacing: SmallRing.unitSpacing,
                    palette: palette,
                    accessibilityLabel: content.accessibilityLabel
                )
                // Right of the ring there is ~58 pt and 60 pt of height: 4 lines of 11 pt.
                // The status and the third line fit on one line with shrinking,
                // the second wraps onto 2 lines ("school / tomorrow", "Winter / holidays").
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: content.status)
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(content.statusIsChange ? WidgetPalette.changeOrange : palette.accentText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .widgetAccentable(!content.statusIsChange)
                    if let line2 = content.line2 {
                        Text(verbatim: line2)
                            .font(.system(size: 11))
                            .foregroundColor(palette.muted)
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let line3 = content.line3 {
                        Text(verbatim: line3)
                            .font(.system(size: 11))
                            .foregroundColor(palette.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer(minLength: spacer)

            VStack(alignment: .leading, spacing: 0) {
                Rectangle()
                    .fill(palette.line)
                    .frame(height: SmallLayout.divider)
                Group {
                    if let message = content.message {
                        Text(verbatim: message)
                            .font(.system(size: 11.5))
                            .foregroundColor(palette.muted)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if let next = content.smallNext, let fit {
                        SmallNextRow(next: next, fit: fit, palette: palette)
                    }
                }
                .padding(.top, compact ? SmallLayout.compactRowTop : SmallLayout.rowTop)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

/// The small widget's "next" row from the ready layout of `NextLineFit`:
/// the whole name (on one to three lines), time on the right.
private struct SmallNextRow: View {
    let next: WidgetNextLine
    let fit: NextLineFit
    let palette: WidgetPalette

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(fit.lines.enumerated()), id: \.offset) { item in
                    line(item.offset, text: item.element.display)
                        .padding(.leading, fit.lineIndent(item.offset))
                }
                if fit.time == .own {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        time
                    }
                    .padding(.leading, fit.lineIndent(fit.lines.count))
                }
            }
            .padding(.top, fit.textTop)

            HStack(spacing: fit.spacing) {
                NextBadge(icon: next.icon, palette: palette, size: fit.badgeSize)
                    .overlay(alignment: .topTrailing) {
                        if fit.marked && fit.dotOnBadge {
                            ChangeDot(size: NextLineFit.dotSize)
                                .offset(x: 1.5, y: -1.5)
                        }
                    }
                if fit.marked && !fit.dotOnBadge {
                    ChangeDot(size: NextLineFit.dotSize)
                }
            }
            .padding(.top, fit.badgeTop)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: fit.height, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [next.title, next.subtitle].compactMap { $0 }.joined(separator: ", ")))
    }

    /// A name line; the time is on the right of the first or last line, as `NextLineFit` decided.
    @ViewBuilder
    private func line(_ index: Int, text: String) -> some View {
        let besideTime = (fit.time == .first && index == 0) || (fit.time == .last && index == fit.lines.count - 1)
        if besideTime && fit.rows == 1 {
            // One line: the time right after the name, as in the design.
            HStack(spacing: fit.spacing) {
                title(text)
                time
            }
        } else if besideTime {
            HStack(spacing: fit.spacing) {
                title(text)
                Spacer(minLength: 0)
                time
            }
        } else {
            title(text)
        }
    }

    /// A name line. The width is already chosen by measuring; shrinking is only a safeguard
    /// against a measuring mismatch, so the line shrinks a little instead of getting an ellipsis.
    private func title(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: fit.size, weight: .bold))
            .lineLimit(1)
            .allowsTightening(true)
            .minimumScaleFactor(0.85)
    }

    @ViewBuilder
    private var time: some View {
        if let subtitle = next.subtitle {
            Text(verbatim: subtitle)
                .font(.system(size: fit.size))
                .foregroundColor(palette.muted)
                .lineLimit(1)
                .fixedSize()
                .layoutPriority(1)
        }
    }
}

// MARK: - Medium (4×2)

private struct MediumHomeWidget: View {
    let content: WidgetContent
    let palette: WidgetPalette

    var body: some View {
        HStack(spacing: 16) {
            RingView(
                diameter: 122,
                stroke: 10,
                ring: content.ring,
                numberSize: 36,
                unitSize: 13,
                unitSpacing: 4.5,
                palette: palette,
                accessibilityLabel: content.accessibilityLabel
            )
            VStack(alignment: .leading, spacing: 3) {
                CaptionText(caption: content.mediumCaption, palette: palette)
                MarkedTitle(text: content.headline, marked: content.titleMarked, size: 24, dot: 8, tracking: -0.48)
                if let subtitle = content.mediumSubtitle {
                    Text(verbatim: subtitle)
                        .font(.system(size: 12.5))
                        .foregroundColor(palette.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Rectangle()
                    .fill(palette.line)
                    .frame(height: 1)
                    .padding(.vertical, 6)
                if let message = content.message {
                    Text(verbatim: message)
                        .font(.system(size: 12.5))
                        .foregroundColor(palette.muted)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let next = content.mediumNext {
                    HStack(spacing: 8) {
                        NextBadge(icon: next.icon, palette: palette)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 5) {
                                if next.isMarked {
                                    ChangeDot(size: 6)
                                }
                                Text(verbatim: next.title)
                                    .font(.system(size: 14, weight: .semibold))
                                    .lineLimit(1)
                            }
                            if let subtitle = next.subtitle {
                                Text(verbatim: subtitle)
                                    .font(.system(size: 11.5))
                                    .foregroundColor(palette.muted)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
    }
}

// MARK: - Large (4×4)

/// The ‹ › buttons under the large widget's list (spec §6.1, iOS 17+).
struct WidgetDayControls: Hashable {
    /// Not "today" is shown — a "Today" button sits next to them.
    var isShifted: Bool
    /// `false` — appearance only, no action (the in-app preview).
    var interactive: Bool
}

private struct LargeHomeWidget: View {
    let content: WidgetContent
    let palette: WidgetPalette
    var controls: WidgetDayControls?

    /// How many list rows fit (spec §6.1: "up to 4–5, as many as fit").
    /// With the ‹ › buttons (iOS 17+) the bottom row is taken: "+ N more" goes into it, left of the buttons.
    /// In the day view (no ring) rows are compact, one line each — almost the whole day fits.
    private var capacity: Int {
        if content.isDayView { return 7 }
        if controls != nil { return content.listCaption == nil ? 4 : 3 }
        return content.listCaption == nil ? 5 : 4
    }

    private var visibleRows: ArraySlice<WidgetListRow> {
        if controls != nil {
            return content.rows.prefix(capacity)
        }
        return content.rows.count > capacity ? content.rows.prefix(capacity - 1) : content.rows.prefix(capacity)
    }

    private var hiddenCount: Int { content.rows.count - visibleRows.count }

    /// Width of the time column in the day view — by the longest lesson start
    /// ("9:00" or "10:20 AM"), so the time is not cut in the 12-hour format.
    private var timeColumnWidth: CGFloat {
        let font = UIFont.monospacedDigitSystemFont(ofSize: CompactLessonRowView.timeFontSize, weight: .medium)
        let widest = visibleRows
            .map { ($0.start as NSString).size(withAttributes: [.font: font]).width }
            .max() ?? 0
        return min(max(ceil(widest) + 1, 34), 72)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if content.isDayView {
                dayHeader
            } else {
                ringHeader
            }

            if !content.segments.isEmpty && !content.isDayView {
                HStack(spacing: 4) {
                    ForEach(Array(content.segments.enumerated()), id: \.offset) { item in
                        SegmentView(segment: item.element, palette: palette)
                    }
                }
            }

            VStack(alignment: .leading, spacing: content.isDayView ? 6 : 9) {
                if let message = content.message {
                    Text(verbatim: message)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    if let caption = content.listCaption, !content.rows.isEmpty, !content.isDayView {
                        Text(verbatim: caption.uppercased())
                            .font(.system(size: 10.5, weight: .bold))
                            .tracking(0.5)
                            .foregroundColor(palette.muted)
                            .lineLimit(1)
                    }
                    ForEach(visibleRows) { row in
                        if content.isDayView {
                            CompactLessonRowView(row: row, palette: palette, timeWidth: timeColumnWidth)
                        } else {
                            LessonRowView(row: row, palette: palette)
                        }
                    }
                    if hiddenCount > 0 && controls == nil {
                        moreText
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .overlay(alignment: .bottom) {
            if let controls {
                DayControlsRow(controls: controls, more: hiddenCount > 0 && content.message == nil ? moreText : nil, palette: palette)
            }
        }
    }

    private var moreText: Text {
        Text(verbatim: L10n.text("+ \(hiddenCount) more"))
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundColor(palette.muted)
    }

    private var ringHeader: some View {
        HStack(spacing: 16) {
            RingView(
                diameter: 108,
                stroke: 10,
                ring: content.ring,
                numberSize: 32,
                unitSize: 12,
                unitSpacing: 3.5,
                palette: palette,
                accessibilityLabel: content.accessibilityLabel
            )
            VStack(alignment: .leading, spacing: 3) {
                CaptionText(caption: content.largeCaption, palette: palette)
                MarkedTitle(text: content.headline, marked: content.titleMarked, size: 26, dot: 8)
                if let subtitle = content.largeSubtitle {
                    Text(verbatim: subtitle)
                        .font(.system(size: 12.5))
                        .foregroundColor(palette.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                bellsChangedLine
            }
            Spacer(minLength: 0)
        }
    }

    /// The day view: "Tomorrow · 6 lessons", "Thursday, Dec 5", "8:10–14:00" — no ring.
    private var dayHeader: some View {
        VStack(alignment: .leading, spacing: 3) {
            CaptionText(caption: content.largeCaption, palette: palette)
            MarkedTitle(text: content.headline, marked: false, size: 26, dot: 8)
            if let subtitle = content.largeSubtitle {
                Text(verbatim: subtitle)
                    .font(.system(size: 12.5))
                    .foregroundColor(palette.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            bellsChangedLine
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var bellsChangedLine: some View {
        if content.bellsChanged {
            HStack(spacing: 5) {
                ChangeDot(size: 6)
                Text(verbatim: L10n.text("bells changed"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(WidgetPalette.changeOrange)
                    .lineLimit(1)
            }
            .padding(.top, 2)
        }
    }
}

/// The large widget's bottom row (iOS 17+): "+ N more" on the left, on the right ‹, "Today" (if the day
/// is shifted) and ›. The buttons are `Button(intent:)` via `adaptiveWidgetButton` (Shared/Compat).
private struct DayControlsRow: View {
    let controls: WidgetDayControls
    let more: Text?
    let palette: WidgetPalette

    var body: some View {
        HStack(spacing: 8) {
            if let more {
                more.lineLimit(1)
            }
            Spacer(minLength: 0)
            circle("chevron.left")
                .adaptiveWidgetButton(ShiftWidgetDayIntent(offset: -1), interactive: controls.interactive)
                .accessibilityLabel(Text("Previous day"))
            if controls.isShifted {
                Text("Today")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.accentText)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(Capsule().fill(palette.a2.opacity(0.22)))
                    .widgetAccentable()
                    .adaptiveWidgetButton(ResetWidgetDayIntent(), interactive: controls.interactive)
            }
            circle("chevron.right")
                .adaptiveWidgetButton(ShiftWidgetDayIntent(offset: 1), interactive: controls.interactive)
                .accessibilityLabel(Text("Next day"))
        }
        .frame(height: 26)
    }

    private func circle(_ symbol: String) -> some View {
        ZStack {
            Circle().fill(palette.a2.opacity(0.22))
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(palette.accentText)
        }
        .frame(width: 26, height: 26)
        .widgetAccentable()
    }
}

/// A one-line day row (day view, ‹ › buttons): time, tile, name, marks, room.
private struct CompactLessonRowView: View {
    static let timeFontSize: CGFloat = 12

    let row: WidgetListRow
    let palette: WidgetPalette
    var timeWidth: CGFloat = 42

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Text(verbatim: row.start)
                    .font(.system(size: Self.timeFontSize, weight: .medium))
                    .monospacedDigit()
                    .foregroundColor(palette.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: timeWidth, alignment: .leading)
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(palette.soft)
                    Group {
                        if let symbol = row.symbol {
                            Image(systemName: symbol)
                                .font(.system(size: 11, weight: .semibold))
                        } else {
                            Text(verbatim: row.short)
                                .font(.system(size: 10.5, weight: .bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                        }
                    }
                    .padding(1)
                }
                .frame(width: 22, height: 22)
                .overlay(alignment: .topTrailing) {
                    if row.change.isMarked {
                        ChangeDot(size: 6)
                            .offset(x: 2, y: -2)
                    }
                }
                Text(verbatim: row.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .strikethrough(row.isCancelled)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .opacity(row.isCancelled ? 0.5 : 1)
            Spacer(minLength: 4)
            if row.isCancelled {
                Chip(text: L10n.text("cancelled"), color: palette.cancelRed)
            } else if row.change.isMarked {
                Chip(text: L10n.text("changed"), color: WidgetPalette.changeOrange)
            }
            if let room = row.room, !row.isCancelled {
                Text(verbatim: room)
                    .font(.system(size: 11.5))
                    .foregroundColor(palette.muted)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .frame(height: 22)
        .accessibilityElement(children: .combine)
    }
}

private struct LessonRowView: View {
    let row: WidgetListRow
    let palette: WidgetPalette

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                tile
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: row.title)
                        .font(.system(size: 14, weight: .semibold))
                        .strikethrough(row.isCancelled)
                        .lineLimit(1)
                    Text(verbatim: row.detail)
                        .font(.system(size: 11.5))
                        .strikethrough(row.isCancelled)
                        .foregroundColor(palette.muted)
                        .lineLimit(1)
                }
            }
            .opacity(row.isCancelled ? 0.5 : 1)
            Spacer(minLength: 4)
            if row.isCancelled {
                Chip(text: L10n.text("cancelled"), color: palette.cancelRed)
            } else if row.change.isMarked {
                Chip(text: L10n.text("changed"), color: WidgetPalette.changeOrange)
            }
            if row.isNearest {
                NextBadge(icon: .arrow, palette: palette)
            }
        }
    }

    private var tile: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(row.isNearest ? palette.a1.opacity(0.25) : palette.soft)
            Group {
                if let symbol = row.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .semibold))
                } else {
                    Text(verbatim: row.short)
                        .font(.system(size: 12.5, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            .foregroundColor(row.isNearest ? palette.accentText : palette.foreground)
            .padding(2)
        }
        .widgetAccentable(row.isNearest)
        .frame(width: 28, height: 28)
        .overlay(alignment: .topTrailing) {
            if row.change.isMarked {
                ChangeDot(size: 7)
                    .offset(x: 2, y: -2)
            }
        }
    }
}

private struct SegmentView: View {
    let segment: WidgetSegment
    let palette: WidgetPalette

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle().fill(palette.track)
                switch segment {
                case .passed:
                    Rectangle().fill(palette.a2.opacity(0.75))
                        .widgetAccentable()
                case let .current(progress):
                    Rectangle()
                        .fill(palette.a1)
                        .frame(width: proxy.size.width * min(1, max(0, progress)))
                        .widgetAccentable()
                case .upcoming:
                    EmptyView()
                }
            }
        }
        .frame(height: 6)
        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
    }
}

// MARK: - Shared elements

/// Progress ring (spec §6.2): track, gradient color 1 → color 2, rounded caps.
/// Geometry as in the design's SVG: viewBox 100, r = 42, `stroke` — thickness in viewBox units.
struct RingView: View {
    let diameter: CGFloat
    let stroke: CGFloat
    let ring: WidgetRing
    let numberSize: CGFloat
    let unitSize: CGFloat
    let unitSpacing: CGFloat
    let palette: WidgetPalette
    var accessibilityLabel = ""
    @Environment(\.widgetLook) private var look

    var body: some View {
        let scale = diameter / 100
        let circle = 84 * scale
        let lineWidth = stroke * scale
        let fit = textFit
        ZStack {
            Circle()
                .stroke(palette.track, lineWidth: lineWidth)
                .frame(width: circle, height: circle)
            if ring.progress > 0 {
                Circle()
                    .trim(from: 0, to: min(1, ring.progress))
                    .stroke(ringStyle, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: circle, height: circle)
                    .widgetAccentable()
            }
            VStack(spacing: unitSpacing) {
                Text(verbatim: ring.number)
                    .font(.system(size: fit.numberSize, weight: .heavy))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .adaptiveNumericTransition()
                if !ring.unit.isEmpty {
                    // The font size is already fitted to the chord; shrinking is only a safeguard against
                    // a measuring mismatch, so the line shrinks a little instead of getting an ellipsis.
                    Text(verbatim: ring.unit)
                        .font(.system(size: fit.unitSize))
                        .foregroundColor(palette.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: fit.unitWidth)
                }
            }
            .padding(.horizontal, Self.contentInset(lineWidth: lineWidth))
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilityLabel))
    }

    /// Ring gradient; in Tinted / Clear modes and without our background — a solid color (spec §5.5, §6.2).
    private var ringStyle: AnyShapeStyle {
        if look.usesSolidColors {
            return AnyShapeStyle(palette.ring2)
        }
        return AnyShapeStyle(LinearGradient(colors: [palette.ring1, palette.ring2], startPoint: .bottomLeading, endPoint: .topTrailing))
    }

    /// Digit and caption font sizes for this ring (see `RingTextFit`).
    var textFit: RingTextFit {
        Self.textFit(unit: ring.unit, diameter: diameter, stroke: stroke, numberSize: numberSize, unitSize: unitSize, unitSpacing: unitSpacing)
    }

    static func textFit(
        unit: String,
        diameter: CGFloat,
        stroke: CGFloat,
        numberSize: CGFloat,
        unitSize: CGFloat,
        unitSpacing: CGFloat
    ) -> RingTextFit {
        let scale = diameter / 100
        let circle = 84 * scale
        let lineWidth = stroke * scale
        return RingTextFit.fit(
            unit: unit,
            numberSize: numberSize,
            unitSize: unitSize,
            spacing: unitSpacing,
            innerRadius: circle / 2 - lineWidth / 2,
            maxWidth: diameter - 2 * contentInset(lineWidth: lineWidth)
        )
    }

    private static func contentInset(lineWidth: CGFloat) -> CGFloat {
        lineWidth + 2
    }
}

/// A title with the orange change dot.
struct MarkedTitle: View {
    let text: String
    let marked: Bool
    let size: CGFloat
    let dot: CGFloat
    var tracking: CGFloat = 0

    var body: some View {
        HStack(spacing: dot >= 8 ? 6 : 5) {
            if marked {
                ChangeDot(size: dot)
            }
            Text(verbatim: text)
                .font(.system(size: size, weight: .bold))
                .tracking(tracking)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .truncationMode(.tail)
        }
    }
}

/// A caps caption: "CHANGED · LESSON 3 OF 8" (the word "Changed" in orange).
struct CaptionText: View {
    let caption: WidgetCaption
    let palette: WidgetPalette

    var body: some View {
        text
            .font(.system(size: 10.5, weight: .bold))
            .tracking(0.5)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .widgetAccentable(!caption.leadIsChange)
    }

    private var text: Text {
        var parts: [Text] = []
        if let lead = caption.lead {
            parts.append(Text(verbatim: lead.uppercased()).foregroundColor(caption.leadIsChange ? WidgetPalette.changeOrange : palette.accentText))
        }
        if let rest = caption.rest {
            parts.append(Text(verbatim: rest.uppercased()).foregroundColor(palette.accentText))
        }
        guard var result = parts.first else { return Text(verbatim: " ") }
        for part in parts.dropFirst() {
            result = result + Text(verbatim: " · ").foregroundColor(palette.accentText) + part
        }
        return result
    }
}

/// The round "next" icon: an arrow or a moon in the accent tint.
struct NextBadge: View {
    let icon: WidgetNextIcon
    let palette: WidgetPalette
    var size: CGFloat = 20

    var body: some View {
        ZStack {
            Circle().fill(palette.a2.opacity(0.22))
            Image(systemName: icon == .arrow ? "arrow.right" : "moon")
                .font(.system(size: size / 2, weight: .heavy))
                .foregroundColor(palette.accentText)
        }
        .frame(width: size, height: size)
        .widgetAccentable()
    }
}

struct ChangeDot: View {
    let size: CGFloat

    var body: some View {
        Circle()
            .fill(WidgetPalette.changeOrange)
            .frame(width: size, height: size)
    }
}

struct Chip: View {
    let text: String
    let color: Color

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(color)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.17)))
            .fixedSize()
    }
}

extension WidgetPalette {
    /// Muted text (`.mu` in the design — 62 % opacity).
    var muted: Color { foreground.opacity(increasedContrast ? Self.mutedOpacityHighContrast : Self.mutedOpacity) }
}
