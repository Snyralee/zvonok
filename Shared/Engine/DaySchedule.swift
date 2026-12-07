import Foundation

/// What a one-day change did to a lesson (spec §4.1, item 6).
enum LessonChangeKind: String, Hashable, Codable {
    case none, replaced, roomChanged, added, cancelled

    /// Whether the change altered the lesson so it needs the orange mark.
    var isMarked: Bool {
        switch self {
        case .replaced, .roomChanged, .added: return true
        case .none, .cancelled: return false
        }
    }
}

/// A lesson on a specific date: with time, room and a change flag.
struct ScheduledLesson: Hashable, Identifiable {
    var n: Int
    /// Subject key or name, as in the file.
    var subjectReference: String
    /// Name to display.
    var title: String
    var subject: Subject?
    var room: String?
    var teacher: String?
    var note: String?
    var start: ClockTime
    var end: ClockTime
    var change: LessonChangeKind
    /// For `replaced`: which subject the regular timetable had.
    var originalTitle: String?

    var id: String { "\(n)-\(start.minutes)-\(change.rawValue)" }

    var isCancelled: Bool { change == .cancelled }
    var isZero: Bool { n == 0 }

    /// Short label for the tile.
    var short: String { subject?.displayShort ?? (title.first.map(String.init) ?? "") }
}

/// Timetable of one date after applying the calendar and changes (spec §4.1).
struct DaySchedule: Hashable {
    enum Kind: Hashable {
        /// A regular day; a school day if it has lessons that are not cancelled.
        case regular
        /// Holidays: a period of ≥ 2 days or outside the school year.
        case holiday(HolidayPeriod)
        /// A single holiday (`holidays[].date`) — a day off with a caption.
        case publicHoliday(title: String)
        /// A change with `cancelDay: true` — "No lessons".
        case cancelled
    }

    var date: LocalDay
    var kind: Kind
    /// All lessons of the day by time, cancelled ones included (they are shown struck through).
    var lessons: [ScheduledLesson]
    /// The day's bells differ from the usual ones (a `bells` or `bellsPreset` change).
    var bellsChanged: Bool
    /// The change entry for this date, if any.
    var change: DayChange?

    /// Lessons that take part in the state calculation.
    var activeLessons: [ScheduledLesson] { lessons.filter { !$0.isCancelled } }

    var isSchoolDay: Bool {
        guard case .regular = kind else { return false }
        return lessons.contains { !$0.isCancelled }
    }

    var firstLesson: ScheduledLesson? { activeLessons.first }
    var lastLesson: ScheduledLesson? { activeLessons.last }

    /// Highest `n` among lessons that are not cancelled — the denominator in "3/7".
    var maxLessonNumber: Int { activeLessons.map(\.n).max() ?? 0 }

    var hasChanges: Bool { change.map { !$0.isEmpty } ?? false }
}

/// Holidays for the `holiday` state.
struct HolidayPeriod: Hashable {
    /// `nil` — summer holidays (outside the school year).
    var title: String?
    var from: LocalDay
    var to: LocalDay

    var isSummer: Bool { title == nil }

    var length: Int { from.days(to: to) + 1 }
}
