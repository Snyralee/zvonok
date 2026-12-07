import ActivityKit
import Foundation

// Live Activity (spec §7). Only data and its calculation live here — pure functions, covered by tests.
// ActivityKit calls (start, update, end) are in Shared/Compat/LiveActivityCompat.swift,
// the lock screen and Dynamic Island views are in LessonActivityViews.swift.

/// The static part: the school day's date. An activity for another day ends at once on update.
@available(iOS 16.1, *)
struct LessonActivityAttributes: ActivityAttributes {
    typealias ContentState = LessonActivityState

    var dayDate: LocalDay
}

/// The current span: a lesson, a break or waiting for the first lesson.
struct LessonActivitySegment: Codable, Hashable {
    enum Kind: String, Codable, Hashable {
        case lesson
        /// Break: counts down to the lesson; the title is the lesson after the break.
        case breakTime = "break"
        /// Before the day's first lesson: counts down to it.
        case beforeSchool
    }

    var kind: Kind
    /// The lesson in progress (`lesson`) or starting at the end of the span (`break`, `beforeSchool`).
    var title: String
    /// The tile letter (the subject's `short`) or an SF Symbol.
    var short: String
    var symbol: String?
    var room: String?
    var start: Date
    var end: Date
    /// Lesson number (0 — zero period) and the day's highest number: "lesson 3 of 7".
    var index: Int
    var total: Int
    /// The lesson was changed: an orange dot and the word "changed".
    var isChanged: Bool
}

/// The lesson after the current span: the row "Next: Algebra · 214 at 10:50".
struct LessonActivityNext: Codable, Hashable {
    var title: String
    var room: String?
    var start: Date
    var isChanged: Bool
}

/// Live Activity `ContentState` (spec §7).
struct LessonActivityState: Codable, Hashable {
    var segment: LessonActivitySegment
    /// `nil` — no more lessons (the last lesson or the break before it is in progress).
    var next: LessonActivityNext?
}

/// What to send to the Live Activity at `now`.
struct LessonActivityUpdate: Equatable {
    var dayDate: LocalDay
    var state: LessonActivityState
    /// End of the current span: after it, without an update, the view shows "Bell! Open the app".
    var staleDate: Date
    /// End of the last lesson + 5 minutes (spec §7, "Ending").
    var dismissalDate: Date
    /// The last lesson is in progress: nothing to update after it, so the activity ends right away
    /// with this content and `dismissalPolicy: .after(dismissalDate)` — iOS removes it by itself
    /// even if the app gets no more time.
    var isFinal: Bool
}

enum LessonActivityPlan: Equatable {
    /// No schedule imported.
    case noSchedule
    /// Today is a day off, a holiday, school holidays or a cancelled day: don't start, show a message.
    case notSchoolDay
    /// Today's lessons are over: end the running activity.
    case lessonsOver(dismissalDate: Date)
    case show(LessonActivityUpdate)

    var update: LessonActivityUpdate? {
        if case let .show(update) = self { return update }
        return nil
    }
}

enum LessonActivityPlanner {
    /// How long the activity stays after the last bell.
    static let dismissalDelay: TimeInterval = 5 * 60
    /// The countdown to the first lesson is shown for at most an hour: beyond that the bar would sit almost empty.
    static let beforeSchoolWindow: TimeInterval = 60 * 60

    static func plan(engine: ScheduleEngine?, settings: AppSettings, now: Date) -> LessonActivityPlan {
        guard let engine else { return .noSchedule }
        let calendar = engine.calendar
        let state = engine.state(at: now)
        let today = LocalDay(now, calendar: calendar)

        guard let day = state.day, day.isSchoolDay, let last = day.lastLesson else {
            return state.kind == .noData ? .noSchedule : .notSchoolDay
        }
        let dismissalDate = last.end.date(on: today, calendar: calendar).addingTimeInterval(dismissalDelay)

        switch state.kind {
        case .beforeSchool, .lesson, .lastLesson, .breakTime:
            break
        case .afterSchool:
            return .lessonsOver(dismissalDate: dismissalDate)
        case .noData:
            return .noSchedule
        case .dayOff, .holiday:
            return .notSchoolDay
        }
        guard let lesson = state.lesson, let end = state.intervalEnd else { return .notSchoolDay }

        let kind: LessonActivitySegment.Kind
        var start = state.intervalStart ?? now
        switch state.kind {
        case .breakTime:
            kind = .breakTime
        case .beforeSchool:
            kind = .beforeSchool
            start = min(now, end.addingTimeInterval(-beforeSchoolWindow))
        default:
            kind = .lesson
        }

        let segment = LessonActivitySegment(
            kind: kind,
            title: lesson.title,
            short: lesson.short,
            symbol: lesson.subject?.symbol,
            room: room(lesson.room, settings: settings),
            start: start,
            end: end,
            index: lesson.n,
            total: day.maxLessonNumber,
            isChanged: lesson.change.isMarked
        )
        let next = state.nextLesson.map { (following: ScheduledLesson) -> LessonActivityNext in
            LessonActivityNext(
                title: following.title,
                room: room(following.room, settings: settings),
                start: following.start.date(on: today, calendar: calendar),
                isChanged: following.change.isMarked
            )
        }
        return .show(LessonActivityUpdate(
            dayDate: today,
            state: LessonActivityState(segment: segment, next: next),
            staleDate: end,
            dismissalDate: dismissalDate,
            isFinal: state.kind == .lastLesson
        ))
    }

    private static func room(_ room: String?, settings: AppSettings) -> String? {
        guard settings.showRooms, let room, !room.isEmpty else { return nil }
        return room
    }
}
