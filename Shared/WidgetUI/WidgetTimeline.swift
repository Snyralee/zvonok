import Foundation

/// Moments of the widget's timeline entries (spec §6.4).
///
/// - During school time (before lessons, lesson, break, last lesson) — an entry every minute
///   and exactly at every bell, until the end of the school day.
/// - Outside school time — the current entry and an entry at 00:00.
/// - Reload — after the end of the day (at midnight) or after the last entry.
///
/// Per-minute entries are built no further than `minuteHorizon` ahead: WidgetKit handles hundreds
/// of entries at once badly (extension memory). When the horizon ends before the school day does,
/// the `.after(horizon)` policy asks for a new timeline — 3–5 reloads per school day,
/// well within WidgetKit's daily budget.
enum WidgetTimeline {
    static let minuteHorizon: TimeInterval = 3 * 60 * 60

    struct Plan: Equatable {
        var dates: [Date]
        var reloadAt: Date
    }

    static func plan(now: Date, engine: ScheduleEngine?, horizon: TimeInterval = minuteHorizon) -> Plan {
        let calendar = engine?.calendar ?? .autoupdatingCurrent
        let startOfToday = calendar.startOfDay(for: now)
        let midnight = calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? now.addingTimeInterval(24 * 60 * 60)

        guard let engine else {
            return Plan(dates: [now], reloadAt: midnight)
        }

        let state = engine.state(at: now)
        switch state.kind {
        case .beforeSchool, .lesson, .breakTime, .lastLesson:
            guard let day = state.day, let lastEnd = day.activeLessons.map(\.end).max() else {
                return Plan(dates: [now, midnight], reloadAt: midnight)
            }
            let today = LocalDay(now, calendar: calendar)
            let dayEnd = lastEnd.date(on: today, calendar: calendar)
            let horizonEnd = now.addingTimeInterval(horizon)
            let limit = min(dayEnd, horizonEnd)

            var dates: Set<Date> = [now]
            var mark = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60 + 60)
            while mark <= limit {
                dates.insert(mark)
                mark = mark.addingTimeInterval(60)
            }
            for lesson in day.activeLessons {
                for bell in [lesson.start.date(on: today, calendar: calendar), lesson.end.date(on: today, calendar: calendar)]
                where bell > now && bell <= limit {
                    dates.insert(bell)
                }
            }

            if dayEnd <= horizonEnd {
                // The day ends inside the horizon: "Done" until midnight, then a new timeline.
                dates.insert(dayEnd)
                dates.insert(midnight)
                return Plan(dates: dates.sorted(), reloadAt: midnight)
            }
            return Plan(dates: dates.sorted(), reloadAt: limit)

        case .afterSchool, .dayOff, .holiday, .noData:
            return Plan(dates: [now, midnight], reloadAt: midnight)
        }
    }

    /// A timeline entry with the large widget's day shift (spec §6.1, ‹ › buttons).
    struct DayEntry: Equatable {
        var date: Date
        /// 0 — "today", otherwise the day chosen with the buttons.
        var dayOffset: Int
        /// Direction of the last move — for the animation.
        var step: Int
    }

    /// While the day choice applies, entries carry the shift; at the reset moment (10 minutes or midnight)
    /// an entry of its own is placed, and from it the widget shows "today" again.
    static func dayEntries(_ plan: Plan, selection: WidgetDaySelection?, calendar: Calendar) -> [DayEntry] {
        var dates = plan.dates
        if let selection, let first = dates.first, selection.offset(at: first, calendar: calendar) != 0 {
            let reset = selection.resetDate(calendar: calendar)
            if reset > first && reset < plan.reloadAt && !dates.contains(reset) {
                dates.append(reset)
                dates.sort()
            }
        }
        return dates.map { (date: Date) -> DayEntry in
            guard let selection else { return DayEntry(date: date, dayOffset: 0, step: 1) }
            let offset = selection.offset(at: date, calendar: calendar)
            if offset != 0 {
                return DayEntry(date: date, dayOffset: offset, step: selection.step)
            }
            // Returning to "today" — in the direction opposite to the chosen day.
            return DayEntry(date: date, dayOffset: 0, step: selection.offset > 0 ? -1 : 1)
        }
    }
}
