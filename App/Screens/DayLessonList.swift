import SwiftUI

/// Dates in the interface language (spec §10.1): "Monday, December 14".
enum AppDates {
    static func style(_ calendar: Calendar) -> Date.FormatStyle {
        Date.FormatStyle(locale: L10n.dateLocale, calendar: calendar, timeZone: calendar.timeZone)
    }

    static func dayTitle(_ day: LocalDay, calendar: Calendar) -> String {
        capitalized(day.startDate(calendar: calendar).formatted(style(calendar).weekday(.wide).day().month(.wide)))
    }

    static func weekdayShort(_ day: LocalDay, calendar: Calendar) -> String {
        capitalized(day.startDate(calendar: calendar).formatted(style(calendar).weekday(.abbreviated)))
    }

    static func dayNumber(_ day: LocalDay, calendar: Calendar) -> String {
        day.startDate(calendar: calendar).formatted(style(calendar).day())
    }

    static func dayMonth(_ day: LocalDay, calendar: Calendar) -> String {
        day.startDate(calendar: calendar).formatted(style(calendar).day().month(.abbreviated))
    }

    /// "Mon, December 14" — the change title.
    static func shortDayTitle(_ day: LocalDay, calendar: Calendar) -> String {
        capitalized(day.startDate(calendar: calendar).formatted(style(calendar).weekday(.abbreviated).day().month(.wide)))
    }

    /// "December 14".
    static func dayMonthWide(_ day: LocalDay, calendar: Calendar) -> String {
        day.startDate(calendar: calendar).formatted(style(calendar).day().month(.wide))
    }

    /// A weekday without the date: "Mon" / "Monday".
    static func weekdayName(_ weekday: Weekday, short: Bool) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = L10n.dateLocale
        let symbols = short ? calendar.shortStandaloneWeekdaySymbols : calendar.standaloneWeekdaySymbols
        let index = weekday.calendarWeekday - 1
        guard symbols.indices.contains(index) else { return weekday.rawValue }
        return capitalized(symbols[index])
    }

    /// Weekdays starting with the first day of the locale's calendar (spec §10.1).
    static func orderedWeekdays(calendar: Calendar = .autoupdatingCurrent) -> [Weekday] {
        let first = calendar.firstWeekday
        return Weekday.allCases.sorted { (lhs: Weekday, rhs: Weekday) -> Bool in
            (lhs.calendarWeekday - first + 7) % 7 < (rhs.calendarWeekday - first + 7) % 7
        }
    }

    static func capitalized(_ text: String) -> String {
        guard let first = text.first else { return text }
        return String(first).uppercased(with: L10n.dateLocale) + text.dropFirst()
    }

    /// Whether the user's time format is 12-hour (for the width of the time column).
    static let uses12HourClock: Bool = {
        let format = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .autoupdatingCurrent) ?? ""
        return format.contains("a")
    }()
}

/// A day section: lessons with breaks or a day-off / holiday banner (spec §5.1, §5.2 "Week").
struct DaySection: View {
    let day: DaySchedule
    let calendar: Calendar
    /// The moment for highlighting past and current lessons. `nil` — no highlighting.
    var now: Date?
    var showRooms: Bool
    var tint: Color
    var header: String?
    /// The long-press menu on a lesson: a one-day change for this date or an edit of the regular timetable.
    var onLessonAction: ((LocalDay, ScheduledLesson, LessonMenuAction) -> Void)?

    var body: some View {
        Section {
            if day.lessons.isEmpty {
                DayPlaque(day: day)
            } else {
                DayLessonRows(day: day, calendar: calendar, now: now, showRooms: showRooms, tint: tint, onLessonAction: lessonHandler)
            }
        } header: {
            Text(verbatim: header ?? AppDates.dayTitle(day.date, calendar: calendar))
        } footer: {
            if day.bellsChanged {
                Text("Bells changed for this day")
            }
        }
    }
}

extension DaySection {
    fileprivate var lessonHandler: ((ScheduledLesson, LessonMenuAction) -> Void)? {
        guard let onLessonAction else { return nil }
        let date = day.date
        return { (lesson: ScheduledLesson, action: LessonMenuAction) in
            onLessonAction(date, lesson, action)
        }
    }
}

/// The banner of a day without lessons: holidays, a public holiday, a cancelled day, a day off.
struct DayPlaque: View {
    let day: DaySchedule

    var body: some View {
        switch day.kind {
        case let .holiday(period):
            Label {
                Text(verbatim: period.title ?? L10n.text("Summer holidays"))
            } icon: {
                Image(systemName: "sun.max.fill").foregroundStyle(.orange)
            }
        case let .publicHoliday(title):
            Label {
                Text(verbatim: title)
            } icon: {
                Image(systemName: "star.fill").foregroundStyle(.orange)
            }
        case .cancelled:
            Label {
                Text("No lessons")
            } icon: {
                ChangeDot(size: 8)
            }
        case .regular:
            Label {
                Text("Day off")
            } icon: {
                Image(systemName: "moon.zzz.fill").foregroundStyle(.secondary)
            }
        }
    }
}

/// The day's lessons with breaks between them.
struct DayLessonRows: View {
    let day: DaySchedule
    let calendar: Calendar
    var now: Date?
    var showRooms: Bool
    var tint: Color
    var onLessonAction: ((ScheduledLesson, LessonMenuAction) -> Void)?

    var body: some View {
        let clock = currentClock
        ForEach(items) { (item: DayItem) in
            switch item.kind {
            case let .lesson(lesson):
                let phase = phase(of: lesson, clock: clock)
                LessonRow(lesson: lesson, phase: phase, showRooms: showRooms)
                    .listRowBackground(phase == .current ? tint.opacity(0.14) : nil)
                    .contextMenu {
                        if let onLessonAction {
                            LessonActionButtons(lesson: lesson) { (action: LessonMenuAction) in
                                onLessonAction(lesson, action)
                            }
                        }
                    }
            case let .pause(start, end):
                let isCurrent = clock.map { start.minutes <= $0 && $0 < end.minutes } ?? false
                BreakRow(minutes: end.minutes - start.minutes, isCurrent: isCurrent)
            }
        }
    }

    /// Minutes from midnight if `now` is on this day.
    private var currentClock: Int? {
        guard let now, LocalDay(now, calendar: calendar) == day.date else { return nil }
        let parts = calendar.dateComponents([.hour, .minute], from: now)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private func phase(of lesson: ScheduledLesson, clock: Int?) -> LessonRow.Phase {
        guard let clock else { return .upcoming }
        if lesson.end.minutes <= clock { return .past }
        if !lesson.isCancelled, lesson.start.minutes <= clock { return .current }
        return .upcoming
    }

    private var items: [DayItem] {
        var result: [DayItem] = []
        var previous: ScheduledLesson?
        for lesson in day.lessons {
            if let previous, lesson.start > previous.end {
                result.append(DayItem(id: "pause-\(previous.end.minutes)-\(lesson.start.minutes)", kind: .pause(previous.end, lesson.start)))
            }
            result.append(DayItem(id: "lesson-\(lesson.id)", kind: .lesson(lesson)))
            previous = lesson
        }
        return result
    }
}

struct DayItem: Identifiable {
    enum Kind {
        case lesson(ScheduledLesson)
        case pause(ClockTime, ClockTime)
    }

    var id: String
    var kind: Kind
}

/// Lesson menu items (spec §5, "Week"): a one-day change for this date or the regular timetable.
struct LessonActionButtons: View {
    let lesson: ScheduledLesson
    let action: (LessonMenuAction) -> Void

    var body: some View {
        Button {
            action(.replace)
        } label: {
            Label("Replace subject", systemImage: "arrow.left.arrow.right")
        }
        Button {
            action(.room)
        } label: {
            Label("Change room", systemImage: "door.left.hand.open")
        }
        if !lesson.isCancelled {
            Button(role: .destructive) {
                action(.cancel)
            } label: {
                Label("Cancel lesson", systemImage: "xmark.circle")
            }
        }
        if lesson.change != .none {
            Button {
                action(.revert)
            } label: {
                Label("Undo change", systemImage: "arrow.uturn.backward")
            }
        }
        if lesson.change != .added {
            Button {
                action(.editMain)
            } label: {
                Label("Edit in the main schedule", systemImage: "square.and.pencil")
            }
        }
    }
}

/// Widths of the number and time columns — shared by lessons and breaks.
private struct LessonColumns {
    static let spacing: CGFloat = 10
}

/// A lesson: number (the zero period shows "0"), time, subject, room, note, change marks.
struct LessonRow: View {
    enum Phase {
        case past, current, upcoming
    }

    let lesson: ScheduledLesson
    var phase: Phase = .upcoming
    var showRooms = true

    @ScaledMetric(relativeTo: .subheadline) private var numberWidth: CGFloat = 20
    @ScaledMetric(relativeTo: .subheadline) private var timeWidth: CGFloat = AppDates.uses12HourClock ? 68 : 44

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: LessonColumns.spacing) {
            Text(verbatim: "\(lesson.n)")
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(phase == .current ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: numberWidth)
            Text(verbatim: lesson.start.formatted())
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(phase == .current ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: timeWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if lesson.change.isMarked {
                        ChangeDot(size: 7)
                            .transition(.scale.combined(with: .opacity))
                    }
                    Text(verbatim: lesson.title)
                        .fontWeight(phase == .current ? .semibold : .regular)
                        .strikethrough(lesson.isCancelled)
                }
                if hasDetails {
                    HStack(spacing: 6) {
                        badge
                        if let original = lesson.originalTitle {
                            Text("Instead of \(original)")
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                if let note = lesson.note, !note.isEmpty, !lesson.isCancelled {
                    Text(verbatim: note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 6)
            if showRooms, let room = lesson.room, !room.isEmpty, !lesson.isCancelled {
                Text(verbatim: room)
                    .font(.subheadline)
                    .foregroundStyle(lesson.change == .roomChanged ? AnyShapeStyle(WidgetPalette.changeOrange) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
            }
        }
        .foregroundStyle(phase == .past || lesson.isCancelled ? HierarchicalShapeStyle.secondary : HierarchicalShapeStyle.primary)
        .opacity(lesson.isCancelled ? 0.7 : 1)
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var hasDetails: Bool {
        lesson.change != .none || lesson.originalTitle != nil
    }

    @ViewBuilder
    private var badge: some View {
        switch lesson.change {
        case .replaced, .roomChanged:
            Chip(text: L10n.text("changed"), color: WidgetPalette.changeOrange)
        case .added:
            Chip(text: L10n.text("added"), color: .green)
        case .cancelled:
            Chip(text: L10n.text("cancelled"), color: .red)
        case .none:
            EmptyView()
        }
    }
}

/// A break — a thin row with its length; the current one in the accent color.
struct BreakRow: View {
    let minutes: Int
    let isCurrent: Bool

    @ScaledMetric(relativeTo: .subheadline) private var numberWidth: CGFloat = 20
    @ScaledMetric(relativeTo: .subheadline) private var timeWidth: CGFloat = AppDates.uses12HourClock ? 68 : 44

    var body: some View {
        Text("Break \(minutes) min")
            .font(.caption.weight(isCurrent ? .semibold : .regular))
            .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .padding(.leading, numberWidth + timeWidth + 2 * LessonColumns.spacing)
            .listRowInsets(EdgeInsets(top: 3, leading: 16, bottom: 3, trailing: 16))
    }
}
