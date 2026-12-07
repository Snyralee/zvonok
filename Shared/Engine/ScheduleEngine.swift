import Foundation

/// State at a moment in time (spec §4.2). Names match the design.
struct ScheduleState: Hashable {
    enum Kind: String, Hashable {
        case noData
        case beforeSchool
        case lesson
        case breakTime
        case lastLesson
        case afterSchool
        case dayOff
        case holiday
    }

    var kind: Kind
    var date: Date
    /// Timetable of today's date.
    var day: DaySchedule?
    /// Main lesson: the current one (`lesson`, `lastLesson`) or the nearest one (`beforeSchool`, `breakTime`).
    var lesson: ScheduledLesson?
    /// The "next" row.
    var nextLesson: ScheduledLesson?
    /// The span the ring shows (a lesson or a break).
    var intervalStart: Date?
    var intervalEnd: Date?
    /// Ring fill, 0…1.
    var progress: Double = 0
    /// Seconds to the bell (or to the start of the first lesson).
    var secondsLeft: TimeInterval?
    /// The nearest school day after today (searched up to 120 days ahead).
    var nextSchoolDay: DaySchedule?
    var daysUntilNextSchoolDay: Int?
    var holiday: HolidayPeriod?
    /// Holiday days left, today included.
    var holidayDaysLeft: Int?

    /// Minutes to the bell: `ceil(seconds / 60)` (spec §4.2, "Rounding").
    var minutesLeft: Int? {
        secondsLeft.map { ScheduleEngine.minutes(fromSeconds: $0) }
    }

    /// The "3/7" counter: lesson number and the highest number among the day's lessons that are not cancelled.
    var lessonCounter: (current: Int, total: Int)? {
        guard kind == .lesson || kind == .lastLesson, let lesson, let day else { return nil }
        return (lesson.n, day.maxLessonNumber)
    }
}

/// Pure timetable logic without UI (spec §4).
struct ScheduleEngine {
    static let nextSchoolDaySearchLimit = 120

    let bells: BellSchedule
    let lessons: LessonSchedule
    let calendar: Calendar

    init(bells: BellSchedule, lessons: LessonSchedule, calendar: Calendar = .autoupdatingCurrent) {
        self.bells = bells
        self.lessons = lessons
        self.calendar = calendar
    }

    /// The signature from spec §4. Without an import — `noData`.
    static func state(at date: Date, bells: BellSchedule?, lessons: LessonSchedule?, calendar: Calendar) -> ScheduleState {
        guard let bells, let lessons else {
            return ScheduleState(kind: .noData, date: date)
        }
        return ScheduleEngine(bells: bells, lessons: lessons, calendar: calendar).state(at: date)
    }

    static func minutes(fromSeconds seconds: TimeInterval) -> Int {
        max(0, Int((seconds / 60).rounded(.up)))
    }

    // MARK: - Day timetable (4.1)

    func day(_ date: LocalDay) -> DaySchedule {
        // 1. Holidays.
        if let period = summerHoliday(on: date) {
            return DaySchedule(date: date, kind: .holiday(period), lessons: [], bellsChanged: false, change: nil)
        }
        let matching = bells.holidays.filter { $0.contains(date) }
        if let long = matching.first(where: { $0.length >= 2 }) {
            let period = HolidayPeriod(title: long.title, from: long.from, to: long.to)
            return DaySchedule(date: date, kind: .holiday(period), lessons: [], bellsChanged: false, change: nil)
        }
        if let single = matching.first {
            return DaySchedule(date: date, kind: .publicHoliday(title: single.title), lessons: [], bellsChanged: false, change: nil)
        }

        let change = lessons.change(on: date)
        // 2. The whole day cancelled.
        if let change, change.cancelDay {
            return DaySchedule(date: date, kind: .cancelled, lessons: [], bellsChanged: false, change: change)
        }

        // 3–7. Bells, lessons, changes.
        let weekday = date.weekday
        let (grid, bellsChanged) = Self.grid(for: weekday, change: change, bells: bells)
        let resolved = Self.resolveLessons(
            items: lessons.items(for: weekday),
            edits: change?.lessons ?? [],
            grid: grid,
            lessons: lessons
        )
        return DaySchedule(date: date, kind: .regular, lessons: resolved, bellsChanged: bellsChanged, change: change)
    }

    func day(containing date: Date) -> DaySchedule {
        day(LocalDay(date, calendar: calendar))
    }

    /// The nearest school day after `date` (excluding it), no further than 120 days.
    func nextSchoolDay(after date: LocalDay) -> DaySchedule? {
        var current = date
        for _ in 0..<Self.nextSchoolDaySearchLimit {
            current = current.adding(days: 1)
            let schedule = day(current)
            if schedule.isSchoolDay { return schedule }
        }
        return nil
    }

    /// Summer holidays: a date outside `schoolYear`. The bounds of the neighbouring school year
    /// are estimated from the current one (shifted by a year), so the ring can show a fraction.
    private func summerHoliday(on date: LocalDay) -> HolidayPeriod? {
        guard let year = bells.schoolYear else { return nil }
        if date < year.start {
            let to = year.start.adding(days: -1)
            var from = LocalDay(year: year.end.year - 1, month: year.end.month, day: year.end.day).adding(days: 1)
            if from > date { from = date }
            return HolidayPeriod(title: nil, from: from, to: to)
        }
        if date > year.end {
            let from = year.end.adding(days: 1)
            var to = LocalDay(year: year.start.year + 1, month: year.start.month, day: year.start.day).adding(days: -1)
            if to < date { to = date }
            return HolidayPeriod(title: nil, from: from, to: to)
        }
        return nil
    }

    /// Bells for a date: `changes.bells` → `changes.bellsPreset` → `weekdayOverrides` → `bells`.
    static func grid(for weekday: Weekday, change: DayChange?, bells: BellSchedule) -> (grid: [Bell], changed: Bool) {
        if let custom = change?.bells {
            return (custom, true)
        }
        if let name = change?.bellsPreset, let preset = bells.presets[name] {
            return (preset, true)
        }
        return (bells.grid(for: weekday), false)
    }

    /// Applies the change's edits to the day's lessons and matches them to bells.
    /// Lessons without a bell (and `add` without its own time) do not make it into the result.
    static func resolveLessons(items: [WeekItem], edits: [LessonEdit], grid: [Bell], lessons: LessonSchedule) -> [ScheduledLesson] {
        struct Draft {
            var n: Int
            var subject: String
            var room: String?
            var teacher: String?
            var note: String?
            var start: ClockTime?
            var end: ClockTime?
            var change: LessonChangeKind
            var originalTitle: String?
        }

        var drafts: [Draft] = LessonSchedule.numberItems(items).compactMap { (item: WeekItem) -> Draft? in
            guard let lesson = item.lesson else { return nil }
            let subject = lessons.subject(for: lesson.subject)
            return Draft(
                n: lesson.n,
                subject: lesson.subject,
                room: lesson.room ?? subject?.room,
                teacher: lesson.teacher ?? subject?.teacher,
                note: lesson.note,
                change: .none
            )
        }

        func target(_ n: Int) -> Int? {
            drafts.firstIndex { $0.n == n && $0.change != .cancelled }
                ?? drafts.firstIndex { $0.n == n }
        }

        for edit in edits {
            switch edit.action {
            case .replace:
                guard let index = target(edit.n) else { continue }
                var draft = drafts[index]
                let newReference = edit.subject ?? draft.subject
                let newSubject = lessons.subject(for: newReference)
                if draft.change != .replaced, draft.change != .added {
                    draft.originalTitle = lessons.subjectName(for: draft.subject)
                }
                draft.subject = newReference
                // Fields not given come from the subject, not from the old lesson.
                draft.room = edit.room ?? newSubject?.room
                draft.teacher = edit.teacher ?? newSubject?.teacher
                draft.note = nil
                if draft.change != .added { draft.change = .replaced }
                drafts[index] = draft
            case .room:
                guard let index = target(edit.n) else { continue }
                drafts[index].room = edit.room
                if drafts[index].change == .none { drafts[index].change = .roomChanged }
            case .cancel:
                guard let index = target(edit.n) else { continue }
                drafts[index].change = .cancelled
            case .add:
                let reference = edit.subject ?? ""
                let subject = lessons.subject(for: reference)
                drafts.append(Draft(
                    n: edit.n,
                    subject: reference,
                    room: edit.room ?? subject?.room,
                    teacher: edit.teacher ?? subject?.teacher,
                    note: nil,
                    start: edit.start,
                    end: edit.end,
                    change: .added
                ))
            }
        }

        var result: [ScheduledLesson] = []
        for draft in drafts {
            let start: ClockTime
            let end: ClockTime
            if let explicitStart = draft.start, let explicitEnd = draft.end {
                start = explicitStart
                end = explicitEnd
            } else if let bell = grid.first(where: { $0.n == draft.n }) {
                start = bell.start
                end = bell.end
            } else {
                continue
            }
            result.append(ScheduledLesson(
                n: draft.n,
                subjectReference: draft.subject,
                title: lessons.subjectName(for: draft.subject),
                subject: lessons.subject(for: draft.subject),
                room: draft.room,
                teacher: draft.teacher,
                note: draft.note,
                start: start,
                end: end,
                change: draft.change,
                originalTitle: draft.originalTitle
            ))
        }
        return result.sorted { ($0.start, $0.n) < ($1.start, $1.n) }
    }

    // MARK: - State (4.2)

    func state(at now: Date) -> ScheduleState {
        let today = LocalDay(now, calendar: calendar)
        let schedule = day(today)
        var state = ScheduleState(kind: .dayOff, date: now, day: schedule)

        if schedule.isSchoolDay {
            let active = schedule.activeLessons
            let intervals = active.map { lesson in
                (start: lesson.start.date(on: today, calendar: calendar), end: lesson.end.date(on: today, calendar: calendar))
            }

            if now < intervals[0].start {
                state.kind = .beforeSchool
                state.lesson = active[0]
                state.nextLesson = active.count > 1 ? active[1] : nil
                state.intervalStart = calendar.startOfDay(for: now)
                state.intervalEnd = intervals[0].start
                state.progress = 0
                state.secondsLeft = intervals[0].start.timeIntervalSince(now)
                return state
            }

            for index in active.indices {
                let interval = intervals[index]
                if interval.start <= now, now < interval.end {
                    let isLast = index == active.count - 1
                    state.kind = isLast ? .lastLesson : .lesson
                    state.lesson = active[index]
                    state.nextLesson = isLast ? nil : active[index + 1]
                    fill(&state, from: interval.start, to: interval.end, now: now)
                    return state
                }
                if index + 1 < active.count, interval.end <= now, now < intervals[index + 1].start {
                    state.kind = .breakTime
                    state.lesson = active[index + 1]
                    state.nextLesson = index + 2 < active.count ? active[index + 2] : nil
                    fill(&state, from: interval.end, to: intervals[index + 1].start, now: now)
                    return state
                }
            }

            // After the end of the last lesson and until midnight.
            state.kind = .afterSchool
            state.progress = 1
            state.secondsLeft = 0
            state.intervalStart = intervals.last?.end
            addNextSchoolDay(to: &state, from: today)
            state.nextLesson = state.nextSchoolDay?.firstLesson
            return state
        }

        if case let .holiday(period) = schedule.kind {
            state.kind = .holiday
            state.holiday = period
            let elapsed = period.from.days(to: today)
            state.progress = period.length > 0 ? min(1, max(0, Double(elapsed) / Double(period.length))) : 0
            state.holidayDaysLeft = today.days(to: period.to) + 1
        } else {
            state.kind = .dayOff
        }
        addNextSchoolDay(to: &state, from: today)
        state.nextLesson = state.nextSchoolDay?.firstLesson
        return state
    }

    private func fill(_ state: inout ScheduleState, from start: Date, to end: Date, now: Date) {
        state.intervalStart = start
        state.intervalEnd = end
        let total = end.timeIntervalSince(start)
        state.progress = total > 0 ? min(1, max(0, now.timeIntervalSince(start) / total)) : 1
        state.secondsLeft = end.timeIntervalSince(now)
    }

    private func addNextSchoolDay(to state: inout ScheduleState, from today: LocalDay) {
        guard let next = nextSchoolDay(after: today) else { return }
        state.nextSchoolDay = next
        state.daysUntilNextSchoolDay = today.days(to: next.date)
    }
}
