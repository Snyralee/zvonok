import ActivityKit
import SwiftUI
import WidgetKit

// The Live Activity view (spec §7, designs/widget-designs.html, "Live Activity" block):
// on the left the subject tile, the name and "Room 312 · Lesson 3 of 7", on the right the timer to the bell,
// below a bar in the accent color and the row "9:50 · Next: Algebra · 214 at 10:50 · 10:30".
// Colors come from the chosen theme and accent (settings.json in the App Group).

/// Live Activity texts. Time in the system format (12/24 h).
struct LessonActivityText {
    var timeLocale: Locale = .autoupdatingCurrent
    var timeZone: TimeZone = .autoupdatingCurrent

    func time(_ date: Date) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.locale = timeLocale
        style.timeZone = timeZone
        return date.formatted(style)
    }

    /// "Room 312 · Lesson 3 of 7", "Break · Room 214", "Up next · Room 105". The word "changed" is separate.
    func subtitle(_ segment: LessonActivitySegment) -> String {
        var parts: [String] = []
        switch segment.kind {
        case .breakTime:
            parts.append(L10n.text("Break"))
        case .beforeSchool:
            parts.append(L10n.text("Up next"))
        case .lesson:
            break
        }
        if let room = roomText(segment.room) {
            parts.append(room)
        }
        if segment.kind == .lesson {
            parts.append(segment.index == 0 ? L10n.text("Zero period") : L10n.text("Lesson \(segment.index) of \(segment.total)"))
        }
        return parts.joined(separator: " · ")
    }

    /// The caption under the timer: "until the bell" in a lesson, "until the lesson" in a break and before the first lesson.
    func timerCaption(_ segment: LessonActivitySegment) -> String {
        segment.kind == .lesson ? L10n.text("until the bell") : L10n.text("until the lesson")
    }

    /// "Next: Algebra · 214 at 10:50"; without a next lesson — "Last lesson",
    /// and after the bell of the last lesson — "Lessons are over".
    func nextLine(_ state: LessonActivityState, isStale: Bool) -> String {
        guard let next = state.next else {
            return isStale && state.segment.kind == .lesson ? L10n.text("Lessons are over") : L10n.text("Last lesson")
        }
        let name = [next.title, next.room].compactMap { $0 }.joined(separator: " · ")
        let when = time(next.start)
        let atTime = L10n.text("at \(when)")
        let details = name + " " + atTime
        return L10n.text("Next: \(details)")
    }

    func roomText(_ room: String?) -> String? {
        guard let room, !room.isEmpty else { return nil }
        return room.first?.isNumber == true ? L10n.text("Room \(room)") : room
    }

    /// Time left like the system timer: "40:00", "7:05", "1:05:00".
    static func remaining(until end: Date, from now: Date) -> String {
        let seconds = Int(max(0, end.timeIntervalSince(now)).rounded(.up))
        let hours = seconds / 3600
        let minutes = seconds % 3600 / 60
        let rest = seconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, rest)
        }
        return String(format: "%d:%02d", minutes, rest)
    }

    /// Fraction of the span that has passed, 0…1.
    static func progress(_ segment: LessonActivitySegment, at now: Date) -> Double {
        let total = segment.end.timeIntervalSince(segment.start)
        guard total > 0 else { return 1 }
        return min(1, max(0, now.timeIntervalSince(segment.start) / total))
    }
}

/// The subject tile with the orange change dot.
struct LessonActivityTile: View {
    let segment: LessonActivitySegment
    let palette: WidgetPalette
    var size: CGFloat = 36

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(palette.a1.opacity(0.25))
            Group {
                if let symbol = segment.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: size * 0.45, weight: .semibold))
                } else {
                    Text(verbatim: segment.short)
                        .font(.system(size: size * 0.42, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            .foregroundColor(palette.accentText)
            .padding(2)
        }
        .frame(width: size, height: size)
        .overlay(alignment: .topTrailing) {
            if segment.isChanged {
                ChangeDot(size: max(6, size * 0.22))
                    .offset(x: 2, y: -2)
            }
        }
    }
}

/// "changed · Room 301 · Lesson 3 of 7" — the word "changed" in orange.
struct LessonActivitySubtitle: View {
    let segment: LessonActivitySegment
    let palette: WidgetPalette
    var text = LessonActivityText()

    var body: some View {
        let rest = Text(verbatim: text.subtitle(segment)).foregroundColor(palette.foreground.opacity(WidgetPalette.mutedOpacity))
        Group {
            if segment.isChanged {
                Text(verbatim: L10n.text("changed") + " · ").foregroundColor(WidgetPalette.changeOrange) + rest
            } else {
                rest
            }
        }
        .lineLimit(1)
    }
}

/// The "16:42" timer, counting down to the end of the span by seconds.
/// `frozenAt` — for the in-app preview at a chosen moment: the system timer runs only
/// on the real clock, so a static value is shown there.
struct LessonActivityTimer: View {
    let segment: LessonActivitySegment
    var size: CGFloat = 26
    var frozenAt: Date?

    var body: some View {
        Group {
            if let frozenAt {
                Text(verbatim: LessonActivityText.remaining(until: segment.end, from: frozenAt))
            } else {
                Text(timerInterval: segment.start...max(segment.start, segment.end), countsDown: true)
            }
        }
            .font(.system(size: size, weight: .bold))
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// Progress bar of the span in the accent color: fills by itself, without updates.
struct LessonActivityProgress: View {
    let segment: LessonActivitySegment
    let palette: WidgetPalette
    var frozenAt: Date?

    var body: some View {
        Group {
            if let frozenAt {
                ProgressView(value: LessonActivityText.progress(segment, at: frozenAt))
            } else {
                ProgressView(timerInterval: segment.start...max(segment.start, segment.end), countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
            }
        }
        .progressViewStyle(.linear)
        .tint(palette.a1)
    }
}

/// The lock screen banner — the only view the owner sees (iPhone X).
struct LessonActivityBanner: View {
    let state: LessonActivityState
    let isStale: Bool
    let palette: WidgetPalette
    var text = LessonActivityText()
    /// Only for the in-app preview at a chosen time (see `LessonActivityTimer`).
    var frozenAt: Date?

    var body: some View {
        let segment = state.segment
        let muted = palette.foreground.opacity(WidgetPalette.mutedOpacity)
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 10) {
                LessonActivityTile(segment: segment, palette: palette)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: segment.title)
                        .font(.system(size: 15, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    LessonActivitySubtitle(segment: segment, palette: palette, text: text)
                        .font(.system(size: 11.5))
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 1) {
                    if isStale {
                        Text("Bell!")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(palette.accentText)
                    } else {
                        LessonActivityTimer(segment: segment, frozenAt: frozenAt)
                            .frame(maxWidth: 110, alignment: .trailing)
                    }
                    Text(verbatim: text.timerCaption(segment))
                        .font(.system(size: 11))
                        .foregroundColor(muted)
                        .opacity(isStale ? 0 : 1)
                }
            }

            if isStale {
                Text("Open the app to update")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.accentText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } else {
                LessonActivityProgress(segment: segment, palette: palette, frozenAt: frozenAt)
            }

            HStack(spacing: 6) {
                Text(verbatim: text.time(segment.start))
                    .foregroundColor(muted)
                Spacer(minLength: 4)
                HStack(spacing: 4) {
                    if state.next?.isChanged == true {
                        ChangeDot(size: 6)
                    }
                    Text(verbatim: text.nextLine(state, isStale: isStale))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 4)
                Text(verbatim: text.time(segment.end))
                    .foregroundColor(muted)
            }
            .font(.system(size: 11.5))
        }
        .foregroundColor(palette.foreground)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}

/// Live Activity in the widget extension (no new extension — the free Apple ID's App ID limit).
@available(iOS 16.1, *)
struct LessonActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LessonActivityAttributes.self) { (context: ActivityViewContext<LessonActivityAttributes>) in
            LessonActivityLockView(state: context.state, isStale: context.adaptiveIsStale)
        } dynamicIsland: { (context: ActivityViewContext<LessonActivityAttributes>) -> DynamicIsland in
            // Dynamic Island is always on black — the dark theme palette.
            let palette = WidgetPalette(settings: AppSettings.load(), system: .dark)
            let text = LessonActivityText()
            let segment = context.state.segment
            let stale = context.adaptiveIsStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        LessonActivityTile(segment: segment, palette: palette, size: 32)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: segment.title)
                                .font(.system(size: 15, weight: .bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            LessonActivitySubtitle(segment: segment, palette: palette, text: text)
                                .font(.system(size: 11))
                        }
                    }
                    .foregroundColor(.white)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 1) {
                        if stale {
                            Text("Bell!")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundColor(palette.accentText)
                        } else {
                            LessonActivityTimer(segment: segment, size: 24)
                                .frame(maxWidth: 100, alignment: .trailing)
                                .foregroundColor(.white)
                        }
                        Text(verbatim: text.timerCaption(segment))
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(WidgetPalette.mutedOpacity))
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        if stale {
                            Text("Open the app to update")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(palette.accentText)
                        } else {
                            LessonActivityProgress(segment: segment, palette: palette)
                        }
                        Text(verbatim: text.nextLine(context.state, isStale: stale))
                            .font(.system(size: 11.5))
                            .foregroundColor(.white)
                            .lineLimit(1)
                    }
                }
            } compactLeading: {
                LessonActivityTile(segment: segment, palette: palette, size: 22)
            } compactTrailing: {
                LessonActivityTimer(segment: segment, size: 14)
                    .frame(maxWidth: 52)
                    .foregroundColor(palette.accentText)
            } minimal: {
                LessonActivityTimer(segment: segment, size: 11)
                    .frame(maxWidth: 34)
                    .foregroundColor(palette.accentText)
            }
            .keylineTint(palette.a1)
        }
    }
}

/// Lock screen: the banner in the theme and accent colors from Settings.
@available(iOS 16.1, *)
private struct LessonActivityLockView: View {
    let state: LessonActivityState
    let isStale: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = WidgetPalette(settings: AppSettings.load(), system: colorScheme)
        LessonActivityBanner(state: state, isStale: isStale, palette: palette)
            .activityBackgroundTint(palette.surface.opacity(0.92))
            .activitySystemActionForegroundColor(palette.foreground)
    }
}
