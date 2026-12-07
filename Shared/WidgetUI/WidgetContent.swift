import Foundation

/// The icon before the "next" row.
enum WidgetNextIcon: Hashable {
    case arrow
    case moon
}

/// The "next" row: icon, bold name and a muted caption.
struct WidgetNextLine: Hashable {
    var icon: WidgetNextIcon
    var title: String
    var subtitle: String?
    /// The next lesson was changed — an orange dot.
    var isMarked = false
}

/// The caps caption above the name: "Changed · lesson 3 of 8".
struct WidgetCaption: Hashable {
    var lead: String?
    /// `lead` — the word "Changed", drawn in orange.
    var leadIsChange = false
    var rest: String?
}

/// A segment of the day bar in the large widget.
enum WidgetSegment: Hashable {
    case passed
    case current(Double)
    case upcoming
}

/// A row of the lesson list in the large widget.
struct WidgetListRow: Hashable, Identifiable {
    var id: String
    var short: String
    var symbol: String?
    var title: String
    var detail: String
    var change: LessonChangeKind
    /// The nearest lesson — tile in the accent and an arrow.
    var isNearest: Bool
    /// For the compact day row (‹ › buttons): lesson start and room separately.
    var start = ""
    var room: String?

    var isCancelled: Bool { change == .cancelled }
}

struct WidgetRing: Hashable {
    var progress: Double
    var number: String
    var unit: String
}

/// Why the widget can't see the data.
enum WidgetProblem: Hashable {
    case noAppGroup
}

/// Everything the S/M/L widgets show in one state (spec §4.2, §6.1).
/// The element grid is one; per state only texts, the ring and the "next" icon change.
struct WidgetContent: Hashable {
    var kind: ScheduleState.Kind
    var ring: WidgetRing
    var accessibilityLabel = ""

    // Small
    var title: String
    var titleMarked = false
    var counter: String?
    var status: String
    var statusIsChange = false
    var line2: String?
    var line3: String?
    var smallNext: WidgetNextLine?

    // Medium and large
    var headline: String
    var mediumCaption = WidgetCaption()
    var largeCaption = WidgetCaption()
    var mediumSubtitle: String?
    var largeSubtitle: String?
    var mediumNext: WidgetNextLine?

    // Large
    var bellsChanged = false
    var segments: [WidgetSegment] = []
    /// The caption above the list if it is not about today: "Mon, December 14".
    var listCaption: String?
    var rows: [WidgetListRow] = []

    /// Text instead of the "next" row and the list: no data.
    var message: String?

    /// The large widget on a day chosen with ‹ ›: the title is the date, the full day list, no ring.
    var isDayView = false
}

/// Turns a `ScheduleState` into widget texts. A pure function covered by tests.
struct WidgetContentBuilder {
    var settings: AppSettings
    var calendar: Calendar = .autoupdatingCurrent
    /// Time in the user's format (12/24 h).
    var timeLocale: Locale = .autoupdatingCurrent
    /// Weekdays and months in the interface language.
    var dateLocale: Locale = L10n.dateLocale

    func content(for state: ScheduleState, problem: WidgetProblem? = nil) -> WidgetContent {
        switch state.kind {
        case .noData:
            return noData(problem: problem)
        case .beforeSchool, .lesson, .lastLesson, .breakTime:
            guard let lesson = state.lesson else { return noData(problem: problem) }
            return school(state, lesson: lesson)
        case .afterSchool:
            return afterSchool(state)
        case .dayOff:
            return dayOff(state)
        case .holiday:
            return holiday(state)
        }
    }

    // MARK: - States

    private func noData(problem: WidgetProblem?) -> WidgetContent {
        let title = L10n.text("No schedule")
        var content = WidgetContent(
            kind: .noData,
            ring: WidgetRing(progress: 0, number: "—", unit: ""),
            title: title,
            status: L10n.text("Open the app"),
            headline: title
        )
        switch problem {
        case .noAppGroup:
            content.message = L10n.text("The widget can't see the data: signing problem")
        case nil:
            content.message = L10n.text("Import the schedule in the app")
        }
        content.mediumCaption = WidgetCaption(lead: content.status)
        content.largeCaption = content.mediumCaption
        content.accessibilityLabel = [title, content.message ?? ""].joined(separator: ". ")
        return content
    }

    /// Before lessons, lesson, break, last lesson.
    private func school(_ state: ScheduleState, lesson: ScheduledLesson) -> WidgetContent {
        let marked = lesson.change.isMarked
        let room = roomText(lesson.room)
        var content = WidgetContent(
            kind: state.kind,
            ring: minutesRing(state),
            title: lesson.title,
            status: "",
            headline: lesson.title
        )
        content.titleMarked = marked
        content.line2 = room

        switch state.kind {
        case .beforeSchool:
            content.status = L10n.text("Up next")
            content.line3 = at(lesson.start)
            content.mediumCaption = WidgetCaption(lead: content.status, rest: shortNumber(lesson))
            content.mediumSubtitle = join(room, at(lesson.start))
        case .breakTime:
            content.status = L10n.text("Break")
            content.line3 = at(lesson.start)
            content.mediumCaption = WidgetCaption(lead: content.status, rest: shortNumber(lesson))
            content.mediumSubtitle = join(room, at(lesson.start))
        default:
            let isLast = state.kind == .lastLesson
            if marked {
                content.status = L10n.text("Changed")
            } else if isLast {
                content.status = L10n.text("Last")
            } else {
                content.status = L10n.text("Now")
            }
            content.statusIsChange = marked
            content.counter = state.lessonCounter.map { "\($0.current)/\($0.total)" }
            content.line3 = until(lesson.end)
            let lead: String?
            if marked {
                lead = L10n.text("Changed")
            } else if isLast {
                lead = L10n.text("Last")
            } else {
                lead = nil
            }
            let total = state.day?.maxLessonNumber ?? lesson.n
            content.mediumCaption = WidgetCaption(lead: lead, leadIsChange: marked, rest: fullNumber(lesson, total: total))
            content.mediumSubtitle = join(room, until(lesson.end))
        }

        content.largeCaption = WidgetCaption(lead: content.status, leadIsChange: content.statusIsChange, rest: shortNumber(lesson))
        content.largeSubtitle = join(room, range(lesson))

        if let next = state.nextLesson {
            content.smallNext = WidgetNextLine(icon: .arrow, title: next.title, subtitle: time(next.start), isMarked: next.change.isMarked)
            content.mediumNext = WidgetNextLine(
                icon: .arrow,
                title: join(next.title, roomShort(next.room)) ?? next.title,
                subtitle: join(at(next.start), next.note),
                isMarked: next.change.isMarked
            )
        } else {
            // No lessons after this one: 🌙 "Free at 14:00".
            let free = WidgetNextLine(icon: .moon, title: L10n.text("Free"), subtitle: at(lesson.end))
            content.smallNext = free
            content.mediumNext = free
        }

        if let day = state.day {
            content.bellsChanged = day.bellsChanged
            content.segments = segments(day: day, state: state, lesson: lesson)
            if let index = day.lessons.firstIndex(of: lesson) {
                content.rows = listRows(Array(day.lessons[(index + 1)...]))
            }
        }

        if (state.kind == .lesson || state.kind == .lastLesson), let minutes = state.minutesLeft {
            content.accessibilityLabel = L10n.text("\(L10n.minutes(minutes)) left in \(lesson.title)")
        } else {
            content.accessibilityLabel = [content.status, lesson.title, "\(content.ring.number) \(content.ring.unit)"].joined(separator: ", ")
        }
        return content
    }

    private func afterSchool(_ state: ScheduleState) -> WidgetContent {
        let status = L10n.text("Done")
        var content = WidgetContent(
            kind: .afterSchool,
            ring: WidgetRing(progress: 1, number: "0", unit: L10n.text("left")),
            title: status,
            status: status,
            headline: status
        )
        content.mediumCaption = WidgetCaption(lead: status)
        content.largeCaption = content.mediumCaption

        if let next = state.nextSchoolDay {
            if state.daysUntilNextSchoolDay == 1 {
                content.title = L10n.text("Tomorrow")
                content.headline = content.title
            } else {
                content.title = capitalized(weekdayShort(next.date))
                content.headline = capitalized(weekdayWide(next.date))
            }
            let active = next.activeLessons
            let count = L10n.lessons(active.count)
            var span: String?
            if let first = active.first, let end = active.map(\.end).max() {
                span = "\(time(first.start))–\(time(end))"
            }
            content.line2 = count
            content.line3 = span
            content.mediumSubtitle = join(count, span)
            content.largeSubtitle = content.mediumSubtitle
            if let first = next.firstLesson {
                // In the small one — only the name and the time (spec §6.1), so the name fits.
                content.smallNext = WidgetNextLine(
                    icon: .arrow,
                    title: first.title,
                    subtitle: time(first.start),
                    isMarked: first.change.isMarked
                )
                content.mediumNext = WidgetNextLine(
                    icon: .arrow,
                    title: join(first.title, roomShort(first.room)) ?? first.title,
                    subtitle: join(at(first.start), first.note),
                    isMarked: first.change.isMarked
                )
            }
            content.listCaption = dayCaption(next.date)
            content.rows = listRows(next.lessons)
        } else {
            content.headline = L10n.text("No lessons")
        }
        if let day = state.day {
            content.segments = day.activeLessons.map { _ in WidgetSegment.passed }
        }
        content.accessibilityLabel = [status, content.headline, content.line2 ?? ""].joined(separator: ", ")
        return content
    }

    private func dayOff(_ state: ScheduleState) -> WidgetContent {
        let today = state.day?.date ?? LocalDay(state.date, calendar: calendar)
        let title = L10n.text("Day off")
        var content = WidgetContent(
            kind: .dayOff,
            ring: daysRing(state.daysUntilNextSchoolDay, progress: 0),
            title: title,
            status: capitalized(weekdayWide(today)),
            headline: title
        )
        var note: String?
        switch state.day?.kind {
        case let .publicHoliday(holidayTitle)?:
            note = holidayTitle
        case .cancelled?:
            note = L10n.text("No lessons")
        default:
            note = nil
        }
        let school = schoolText(state)
        content.line2 = note ?? school
        content.line3 = note == nil ? nil : school
        content.mediumSubtitle = join(note, school)
        content.largeSubtitle = content.mediumSubtitle
        content.mediumCaption = WidgetCaption(lead: content.status)
        content.largeCaption = content.mediumCaption

        if let next = state.nextSchoolDay {
            let weekday = capitalized(weekdayShort(next.date))
            if let first = next.firstLesson {
                // The day is already named in the second line ("school tomorrow" / "school on Mon").
                content.smallNext = WidgetNextLine(
                    icon: .arrow,
                    title: first.title,
                    subtitle: time(first.start),
                    isMarked: first.change.isMarked
                )
                content.mediumNext = WidgetNextLine(
                    icon: .arrow,
                    title: join(first.title, roomShort(first.room)) ?? first.title,
                    subtitle: join(weekday, time(first.start)),
                    isMarked: first.change.isMarked
                )
            }
            content.segments = next.activeLessons.map { _ in WidgetSegment.upcoming }
            content.listCaption = dayCaption(next.date)
            content.rows = listRows(next.lessons)
        }
        content.accessibilityLabel = [content.status, title, content.mediumSubtitle ?? ""].joined(separator: ", ")
        return content
    }

    private func holiday(_ state: ScheduleState) -> WidgetContent {
        let title = L10n.text("Holidays")
        var content = WidgetContent(
            kind: .holiday,
            ring: daysRing(state.holidayDaysLeft, progress: state.progress),
            title: title,
            status: L10n.text("Rest"),
            headline: title
        )
        if let period = state.holiday {
            let name = period.title ?? L10n.text("Summer holidays")
            let untilText = until(dateShort(period.to))
            content.line2 = name
            content.line3 = untilText
            content.headline = name
            content.mediumSubtitle = untilText
            content.largeSubtitle = untilText
            let resume = state.nextSchoolDay?.date ?? period.to.adding(days: 1)
            let back = WidgetNextLine(icon: .moon, title: L10n.text("School"), subtitle: L10n.text("from \(dateShort(resume))"))
            content.smallNext = back
            content.mediumNext = back
        }
        content.mediumCaption = WidgetCaption(lead: content.status)
        content.largeCaption = content.mediumCaption
        if let next = state.nextSchoolDay {
            content.segments = next.activeLessons.map { _ in WidgetSegment.upcoming }
            content.listCaption = dayCaption(next.date)
            content.rows = listRows(next.lessons)
        }
        content.accessibilityLabel = [content.headline, content.line3 ?? "", "\(content.ring.number) \(content.ring.unit)"].joined(separator: ", ")
        return content
    }

    // MARK: - Ring

    /// Minutes to the bell: `mm` or `h:mm` (spec §4.2, "Rounding").
    func minutesRing(_ state: ScheduleState) -> WidgetRing {
        guard let minutes = state.minutesLeft else {
            return WidgetRing(progress: state.progress, number: "—", unit: "")
        }
        if minutes >= 60 {
            let number = "\(minutes / 60):" + String(format: "%02d", minutes % 60)
            return WidgetRing(progress: state.progress, number: number, unit: L10n.text("h:min"))
        }
        return WidgetRing(progress: state.progress, number: "\(minutes)", unit: L10n.text("min"))
    }

    func daysRing(_ days: Int?, progress: Double) -> WidgetRing {
        guard let days else { return WidgetRing(progress: progress, number: "—", unit: "") }
        return WidgetRing(progress: progress, number: "\(days)", unit: L10n.dayUnit(days))
    }

    // MARK: - Large widget

    func segments(day: DaySchedule, state: ScheduleState, lesson: ScheduledLesson) -> [WidgetSegment] {
        let active = day.activeLessons
        let index = active.firstIndex(of: lesson) ?? 0
        return active.indices.map { (i: Int) -> WidgetSegment in
            switch state.kind {
            case .lesson, .lastLesson:
                if i < index { return .passed }
                if i == index { return .current(state.progress) }
                return .upcoming
            case .breakTime:
                return i < index ? .passed : .upcoming
            default:
                return .upcoming
            }
        }
    }

    // MARK: - Another day (‹ › buttons, spec §6.1)

    /// The large widget on a chosen day: "Thursday, Dec 5", above it "Tomorrow · 6 lessons",
    /// the day's hours and the full lesson list (with cancelled ones and changes). No ring.
    func dayContent(for day: DaySchedule, offset: Int) -> WidgetContent {
        let headline = dayTitle(day.date)
        var content = WidgetContent(
            kind: .beforeSchool,
            ring: WidgetRing(progress: 0, number: "", unit: ""),
            title: headline,
            status: "",
            headline: headline
        )
        content.isDayView = true
        let relative: String?
        switch offset {
        case 1: relative = L10n.text("Tomorrow")
        case -1: relative = L10n.text("Yesterday")
        default: relative = nil
        }
        let active = day.activeLessons
        let status: String
        switch day.kind {
        case .regular:
            if active.isEmpty {
                content.kind = .dayOff
                status = day.lessons.isEmpty ? L10n.text("Day off") : L10n.text("No lessons")
            } else {
                status = L10n.lessons(active.count)
                if let first = active.first, let end = active.map(\.end).max() {
                    content.largeSubtitle = "\(time(first.start))–\(time(end))"
                }
                content.bellsChanged = day.bellsChanged
            }
            content.rows = listRows(day.lessons, markNearest: false)
        case let .holiday(period):
            content.kind = .holiday
            status = L10n.text("Holidays")
            content.largeSubtitle = join(period.title ?? L10n.text("Summer holidays"), until(dateShort(period.to)))
        case let .publicHoliday(title):
            content.kind = .dayOff
            status = L10n.text("Day off")
            content.largeSubtitle = title
        case .cancelled:
            content.kind = .dayOff
            status = L10n.text("Day off")
            content.largeSubtitle = L10n.text("No lessons")
        }
        content.status = status
        content.largeCaption = WidgetCaption(lead: relative, rest: status)
        content.mediumCaption = content.largeCaption
        if content.rows.isEmpty {
            content.message = L10n.text("No lessons")
        }
        content.accessibilityLabel = [headline, status, content.largeSubtitle ?? ""].joined(separator: ", ")
        return content
    }

    /// "Четверг, 5 дек." / "Thursday, Dec 5".
    func dayTitle(_ day: LocalDay) -> String {
        capitalized(date(day).formatted(dateStyle.weekday(.wide).day().month(.abbreviated)))
    }

    func listRows(_ lessons: [ScheduledLesson], markNearest: Bool = true) -> [WidgetListRow] {
        let nearest = markNearest ? lessons.firstIndex { !$0.isCancelled } : nil
        return lessons.enumerated().map { (item: EnumeratedSequence<[ScheduledLesson]>.Element) -> WidgetListRow in
            let offset = item.offset
            let lesson = item.element
            let detail: String
            if lesson.isCancelled {
                detail = range(lesson)
            } else {
                detail = join(range(lesson), roomText(lesson.room), lesson.note) ?? range(lesson)
            }
            return WidgetListRow(
                id: "\(offset)-\(lesson.id)",
                short: lesson.short,
                symbol: lesson.subject?.symbol,
                title: lesson.title,
                detail: detail,
                change: lesson.change,
                isNearest: offset == nearest,
                start: time(lesson.start),
                room: roomShort(lesson.room)
            )
        }
    }

    // MARK: - Texts (shared with the lock screen and notifications)

    func time(_ value: ClockTime) -> String {
        value.formatted(locale: timeLocale, calendar: calendar)
    }

    func at(_ value: ClockTime) -> String {
        L10n.text("at \(time(value))")
    }

    func until(_ value: ClockTime) -> String {
        until(time(value))
    }

    func until(_ text: String) -> String {
        L10n.text("until \(text)")
    }

    func range(_ lesson: ScheduledLesson) -> String {
        "\(time(lesson.start))–\(time(lesson.end))"
    }

    /// "Room 312" for a number, "Gym" as is. `nil` if rooms are turned off.
    func roomText(_ room: String?) -> String? {
        guard let room = roomShort(room) else { return nil }
        if room.first?.isNumber == true {
            return L10n.text("Room \(room)")
        }
        return room
    }

    func roomShort(_ room: String?) -> String? {
        guard settings.showRooms, let room, !room.isEmpty else { return nil }
        return room
    }

    /// "Lesson 3 of 7" / "Zero period".
    func fullNumber(_ lesson: ScheduledLesson, total: Int) -> String {
        lesson.isZero ? L10n.text("Zero period") : L10n.text("Lesson \(lesson.n) of \(total)")
    }

    /// "Lesson 3" / "Zero period".
    func shortNumber(_ lesson: ScheduledLesson) -> String {
        lesson.isZero ? L10n.text("Zero period") : L10n.text("Lesson \(lesson.n)")
    }

    /// "school tomorrow", "school on Tue", "school from Jan 12".
    func schoolText(_ state: ScheduleState) -> String? {
        guard let next = state.nextSchoolDay, let days = state.daysUntilNextSchoolDay else { return nil }
        if days == 1 { return L10n.text("school tomorrow") }
        if days < 7 {
            switch next.date.weekday {
            case .mon: return L10n.text("school on Monday")
            case .tue: return L10n.text("school on Tuesday")
            case .wed: return L10n.text("school on Wednesday")
            case .thu: return L10n.text("school on Thursday")
            case .fri: return L10n.text("school on Friday")
            case .sat: return L10n.text("school on Saturday")
            case .sun: return L10n.text("school on Sunday")
            }
        }
        return L10n.text("school from \(dateShort(next.date))")
    }

    func join(_ parts: String?...) -> String? {
        let present = parts.compactMap { $0 }.filter { !$0.isEmpty }
        return present.isEmpty ? nil : present.joined(separator: " · ")
    }

    // MARK: - Dates

    var dateStyle: Date.FormatStyle {
        Date.FormatStyle(locale: dateLocale, calendar: calendar, timeZone: calendar.timeZone)
    }

    func date(_ day: LocalDay) -> Date {
        day.startDate(calendar: calendar)
    }

    func weekdayShort(_ day: LocalDay) -> String {
        date(day).formatted(dateStyle.weekday(.abbreviated))
    }

    func weekdayWide(_ day: LocalDay) -> String {
        date(day).formatted(dateStyle.weekday(.wide))
    }

    func dateShort(_ day: LocalDay) -> String {
        date(day).formatted(dateStyle.day().month(.abbreviated))
    }

    func dayCaption(_ day: LocalDay) -> String {
        capitalized(date(day).formatted(dateStyle.weekday(.abbreviated).day().month(.wide)))
    }

    func capitalized(_ text: String) -> String {
        guard let first = text.first else { return text }
        return String(first).uppercased(with: dateLocale) + text.dropFirst()
    }
}
