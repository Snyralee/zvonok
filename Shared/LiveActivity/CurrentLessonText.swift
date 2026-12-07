import Foundation

extension WidgetContentBuilder {
    /// The answer of `GetCurrentLessonIntent` (spec §5.1) for Shortcuts and automations:
    /// "Physics, room 312, until 10:30", "Break, next Algebra, room 214, at 10:50",
    /// "Up next: Homeroom, room 105, at 8:10", "Chemistry (changed), room 301, until 11:30".
    func currentLessonText(for state: ScheduleState) -> String {
        switch state.kind {
        case .lesson, .lastLesson:
            if let lesson = state.lesson {
                return parts(intentName(lesson), roomText(lesson.room), until(lesson.end))
            }
        case .breakTime:
            if let lesson = state.lesson {
                let name = intentName(lesson)
                return parts(L10n.text("Break"), L10n.text("next \(name)"), roomText(lesson.room), at(lesson.start))
            }
        case .beforeSchool:
            if let lesson = state.lesson {
                let details = parts(intentName(lesson), roomText(lesson.room), at(lesson.start))
                return L10n.text("Up next: \(details)")
            }
        case .afterSchool:
            return L10n.text("Lessons are over")
        case .dayOff:
            var title = L10n.text("Day off")
            switch state.day?.kind {
            case let .publicHoliday(name)?:
                title = name
            case .cancelled?:
                title = L10n.text("No lessons")
            default:
                break
            }
            return parts(title, schoolText(state))
        case .holiday:
            let name = state.holiday.map { $0.title ?? L10n.text("Summer holidays") } ?? L10n.text("Holidays")
            return parts(name, state.holiday.map { until(dateShort($0.to)) })
        case .noData:
            break
        }
        return L10n.text("No schedule")
    }

    /// The lesson name; a changed one reads "Chemistry (changed)".
    private func intentName(_ lesson: ScheduledLesson) -> String {
        let title = lesson.title
        return lesson.change.isMarked ? L10n.text("\(title) (changed)") : title
    }

    private func parts(_ items: String?...) -> String {
        items.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
