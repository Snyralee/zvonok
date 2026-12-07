import Foundation

/// What the lock screen widgets show (spec §6.3). All formats are monochrome,
/// so a change is marked not by an orange dot but by a ◆ before the changed name.
/// Line 2 has no word "changed": it stood after the next lesson and read as if that one was changed.
struct LockContent: Hashable {
    static let changeMark = "◆"

    var kind: ScheduleState.Kind

    // accessoryCircular: ring, number, the room under it (or the unit).
    var ringProgress: Double
    var ringNumber: String
    var ringCaption: String?

    // accessoryRectangular: line 1, line 2 and a thin progress bar.
    var title: String
    var detail: String?
    /// Bar fill; `nil` — no bar, an `extra` line instead.
    var progress: Double?
    var extra: String?

    // accessoryInline: one line above the clock.
    var inline: String

    var accessibilityLabel = ""
}

extension WidgetContentBuilder {
    /// Lock screen texts from the same state as the home screen widgets.
    func lockContent(for state: ScheduleState, problem: WidgetProblem? = nil) -> LockContent {
        let home = content(for: state, problem: problem)
        var lock: LockContent
        switch state.kind {
        case .beforeSchool, .lesson, .lastLesson, .breakTime:
            if let lesson = state.lesson {
                lock = schoolLock(state, lesson: lesson, ring: home.ring)
            } else {
                lock = noDataLock(problem: problem)
            }
        case .afterSchool:
            lock = afterSchoolLock(state, ring: home.ring)
        case .dayOff:
            lock = dayOffLock(state, ring: home.ring)
        case .holiday:
            lock = holidayLock(state, ring: home.ring)
        case .noData:
            lock = noDataLock(problem: problem)
        }
        lock.accessibilityLabel = home.accessibilityLabel
        return lock
    }

    // MARK: - States

    /// "Physics · 312" / "until 10:30 · next Algebra"; above the clock "Physics 312 · until 10:30".
    private func schoolLock(_ state: ScheduleState, lesson: ScheduledLesson, ring: WidgetRing) -> LockContent {
        let marked = lesson.change.isMarked
        let room = roomShort(lesson.room)
        let name = markedName(lesson)

        let detail: String?
        let inline: String
        switch state.kind {
        case .beforeSchool:
            detail = join(L10n.text("Up next"), at(lesson.start))
            inline = join(L10n.text("Up next"), "\(name) \(at(lesson.start))") ?? name
        case .breakTime:
            detail = join(L10n.text("Break"), at(lesson.start))
            // Spec §6.3: "Break · Algebra at 10:50".
            inline = join(L10n.text("Break"), "\(name) \(at(lesson.start))") ?? name
        case .lastLesson:
            detail = join(until(lesson.end), L10n.text("last lesson"))
            inline = join([name, room].compactMap { $0 }.joined(separator: " "), until(lesson.end)) ?? name
        default:
            // "until 11:30 · next Algebra", with a change too: it shows by the ◆ in line 1,
            // and the next lesson has its ◆ before its name ("next ◆ Algebra").
            let next = state.nextLesson.map { L10n.text("next \(markedName($0))") }
            detail = join(until(lesson.end), next)
            inline = join([name, room].compactMap { $0 }.joined(separator: " "), until(lesson.end)) ?? name
        }

        return LockContent(
            kind: state.kind,
            ringProgress: ring.progress,
            ringNumber: ring.number,
            ringCaption: marked ? "\(LockContent.changeMark) \(room ?? ring.unit)" : (room ?? ring.unit),
            title: join(name, room) ?? name,
            detail: detail,
            progress: state.progress,
            inline: inline
        )
    }

    /// "Done" / "Tomorrow · Algebra at 9:00", a full ring "0 left".
    private func afterSchoolLock(_ state: ScheduleState, ring: WidgetRing) -> LockContent {
        let done = L10n.text("Done")
        var lock = LockContent(
            kind: .afterSchool,
            ringProgress: ring.progress,
            ringNumber: ring.number,
            ringCaption: ring.unit,
            title: done,
            detail: L10n.text("No lessons"),
            progress: 1,
            inline: done
        )
        if let next = state.nextSchoolDay {
            let dayName = state.daysUntilNextSchoolDay == 1 ? L10n.text("Tomorrow") : capitalized(weekdayShort(next.date))
            if let first = next.firstLesson {
                lock.detail = join(dayName, "\(markedName(first)) \(at(first.start))")
            } else {
                lock.detail = dayName
            }
            lock.inline = lock.detail ?? done
        }
        return lock
    }

    /// "Day off" / "school tomorrow" / "Physics at 9:00"; for a holiday and a cancelled day — their caption.
    private func dayOffLock(_ state: ScheduleState, ring: WidgetRing) -> LockContent {
        var note: String?
        switch state.day?.kind {
        case let .publicHoliday(title)?:
            note = title
        case .cancelled?:
            note = L10n.text("No lessons")
        default:
            note = nil
        }
        let school = schoolText(state)
        var firstLesson: String?
        if let first = state.nextSchoolDay?.firstLesson {
            firstLesson = "\(markedName(first)) \(at(first.start))"
        }
        let title = L10n.text("Day off")
        return LockContent(
            kind: .dayOff,
            ringProgress: ring.progress,
            ringNumber: ring.number,
            ringCaption: ring.unit.isEmpty ? nil : ring.unit,
            title: title,
            detail: note ?? school,
            progress: nil,
            extra: note == nil ? firstLesson : school,
            inline: join(note ?? title, school) ?? title
        )
    }

    /// "Winter holidays" / "until Jan 11" and a bar of the holiday days passed.
    private func holidayLock(_ state: ScheduleState, ring: WidgetRing) -> LockContent {
        let name = state.holiday.map { $0.title ?? L10n.text("Summer holidays") } ?? L10n.text("Holidays")
        let untilText = state.holiday.map { until(dateShort($0.to)) }
        return LockContent(
            kind: .holiday,
            ringProgress: ring.progress,
            ringNumber: ring.number,
            ringCaption: ring.unit.isEmpty ? nil : ring.unit,
            title: name,
            detail: untilText,
            progress: state.progress,
            inline: join(name, untilText) ?? name
        )
    }

    private func noDataLock(problem: WidgetProblem?) -> LockContent {
        let title = L10n.text("No schedule")
        let detail: String
        switch problem {
        case .noAppGroup:
            detail = L10n.text("The widget can't see the data: signing problem")
        case nil:
            detail = L10n.text("Open the app")
        }
        return LockContent(
            kind: .noData,
            ringProgress: 0,
            ringNumber: "—",
            ringCaption: nil,
            title: title,
            detail: detail,
            progress: nil,
            inline: title
        )
    }

    /// The lesson name; a changed one gets the ◆ mark.
    private func markedName(_ lesson: ScheduledLesson) -> String {
        lesson.change.isMarked ? "\(LockContent.changeMark) \(lesson.title)" : lesson.title
    }
}
