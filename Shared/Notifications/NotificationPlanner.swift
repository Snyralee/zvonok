import Foundation

/// A local notification to schedule (spec §8). Plain data, no UserNotifications.
struct PlannedNotification: Hashable {
    enum Kind: String, Hashable {
        /// "In 5 min — Physics" / "Lesson started: Physics".
        case beforeLesson = "before"
        /// "Bell! Break 20 min".
        case lessonEnd = "end"
    }

    /// Identifier with a common prefix: all our requests are removed by it before rescheduling.
    var id: String
    var kind: Kind
    var date: Date
    var title: String
    var body: String
}

/// Which notifications and when: from the dates' timetables with changes, zero period, holidays (spec §8).
/// A pure function covered by tests; `NotificationScheduler` in the app schedules them.
struct NotificationPlanner {
    static let idPrefix = "zvonok.lesson."
    /// The system keeps at most 64 pending notifications per app.
    static let systemLimit = 64
    static let horizonDays = 7

    var engine: ScheduleEngine
    var settings: AppSettings
    /// Time in the user's format (12/24 h).
    var timeLocale: Locale = .autoupdatingCurrent

    private var calendar: Calendar { engine.calendar }

    private var texts: WidgetContentBuilder {
        WidgetContentBuilder(settings: settings, calendar: calendar, timeLocale: timeLocale)
    }

    /// Notifications for the next 7 days starting today, future ones only.
    /// If they don't all fit into `limit`, the horizon is cut by whole days.
    func plan(now: Date, limit: Int = systemLimit) -> [PlannedNotification] {
        guard settings.notificationsEnabled, limit > 0 else { return [] }
        let today = LocalDay(now, calendar: calendar)
        var result: [PlannedNotification] = []
        for offset in 0..<Self.horizonDays {
            let upcoming = notifications(for: engine.day(today.adding(days: offset))).filter { $0.date > now }
            if result.count + upcoming.count > limit {
                if result.isEmpty {
                    result = Array(upcoming.prefix(limit))
                }
                break
            }
            result += upcoming
        }
        return result
    }

    /// All notifications of one date, past ones included. Cancelled lessons, days off,
    /// cancelled days (`cancelDay`), public holidays and school holidays have none: they have no lessons left.
    func notifications(for day: DaySchedule) -> [PlannedNotification] {
        guard day.isSchoolDay else { return [] }
        let texts = texts
        let lessons = day.activeLessons
        var result: [PlannedNotification] = []

        for (index, lesson) in lessons.enumerated() {
            let start = lesson.start.date(on: day.date, calendar: calendar)
            let end = lesson.end.date(on: day.date, calendar: calendar)
            let minutes = settings.notifyMinutesBefore
            let name = Self.title(of: lesson)

            result.append(PlannedNotification(
                id: Self.identifier(day: day.date, index: index, kind: .beforeLesson),
                kind: .beforeLesson,
                date: start.addingTimeInterval(TimeInterval(-minutes * 60)),
                title: minutes == 0 ? L10n.text("Lesson started: \(name)") : L10n.text("In \(minutes) min — \(name)"),
                body: texts.join(texts.roomText(lesson.room), texts.range(lesson)) ?? texts.range(lesson)
            ))

            guard settings.notifyLessonEnd else { continue }
            let title: String
            var body = ""
            if index + 1 < lessons.count {
                let next = lessons[index + 1]
                let nextStart = next.start.date(on: day.date, calendar: calendar)
                let gap = ScheduleEngine.minutes(fromSeconds: nextStart.timeIntervalSince(end))
                title = gap > 0 ? L10n.text("Bell! Break \(gap) min") : L10n.text("Bell!")
                var nextName = texts.join(next.title, texts.roomShort(next.room)) ?? next.title
                if next.change.isMarked {
                    nextName = L10n.text("\(nextName) (changed)")
                }
                body = L10n.text("Next: \(nextName)")
            } else {
                title = L10n.text("Bell! Lessons are over")
            }
            result.append(PlannedNotification(
                id: Self.identifier(day: day.date, index: index, kind: .lessonEnd),
                kind: .lessonEnd,
                date: end,
                title: title,
                body: body
            ))
        }
        return result.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    /// The lesson name in the title, with the change mark (spec §8).
    static func title(of lesson: ScheduledLesson) -> String {
        switch lesson.change {
        case .replaced:
            if let original = lesson.originalTitle, original != lesson.title {
                return L10n.text("\(lesson.title) (changed, instead of \(original))")
            }
            return L10n.text("\(lesson.title) (changed)")
        case .added:
            return L10n.text("\(lesson.title) (added lesson)")
        case .roomChanged:
            return L10n.text("\(lesson.title) (room changed)")
        case .none, .cancelled:
            return lesson.title
        }
    }

    static func identifier(day: LocalDay, index: Int, kind: PlannedNotification.Kind) -> String {
        "\(idPrefix)\(day).\(String(format: "%02d", index)).\(kind.rawValue)"
    }
}
