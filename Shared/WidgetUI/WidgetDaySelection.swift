import Foundation

/// The day chosen with the large widget's ‹ › buttons (spec §6.1, iOS 17+). Stored in the App Group.
///
/// The shift counts from the day of the last tap. After 10 minutes without taps or at 00:00
/// (whichever comes first) the widget returns to "today" by itself: the choice simply stops applying,
/// the file needs no rewrite — the timeline puts an entry at the reset moment.
struct WidgetDaySelection: Codable, Hashable {
    static let fileName = "widget-day.json"
    /// Without taps the choice lasts 10 minutes.
    static let timeout: TimeInterval = 10 * 60
    /// How far the buttons go: a week back, a month ahead.
    static let range = -7...30

    /// Shift in days from the day of `changedAt`; 0 — "today".
    var offset: Int
    /// Time of the last tap.
    var changedAt: Date
    /// Direction of the last move (+1 forward, −1 back) — for the day change animation.
    var step: Int

    init(offset: Int, changedAt: Date, step: Int = 1) {
        self.offset = offset
        self.changedAt = changedAt
        self.step = step
    }

    /// The moment of returning to "today": 10 minutes after the tap or at the next midnight.
    func resetDate(calendar: Calendar) -> Date {
        let startOfDay = calendar.startOfDay(for: changedAt)
        let midnight = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? changedAt.addingTimeInterval(24 * 60 * 60)
        return min(changedAt.addingTimeInterval(Self.timeout), midnight)
    }

    /// The effective shift at `now`: 0 after the reset (and if the clock was set back).
    func offset(at now: Date, calendar: Calendar) -> Int {
        guard offset != 0, now >= changedAt, now < resetDate(calendar: calendar) else { return 0 }
        return offset
    }

    /// The chosen day at `now`; `nil` — "today".
    func day(at now: Date, calendar: Calendar) -> LocalDay? {
        let current = offset(at: now, calendar: calendar)
        guard current != 0 else { return nil }
        return LocalDay(now, calendar: calendar).adding(days: current)
    }

    /// A tap on ‹ (−1) or › (+1): from the effective shift, within `range`.
    static func shifted(_ current: WidgetDaySelection?, by delta: Int, now: Date, calendar: Calendar) -> WidgetDaySelection {
        let base = current?.offset(at: now, calendar: calendar) ?? 0
        let next = min(max(base + delta, range.lowerBound), range.upperBound)
        return WidgetDaySelection(offset: next, changedAt: now, step: delta < 0 ? -1 : 1)
    }

    /// The "Today" button.
    static func reset(_ current: WidgetDaySelection?, now: Date, calendar: Calendar) -> WidgetDaySelection {
        let base = current?.offset(at: now, calendar: calendar) ?? 0
        return WidgetDaySelection(offset: 0, changedAt: now, step: base > 0 ? -1 : 1)
    }

    // MARK: - App Group

    static func load(from store: AppGroupStore = .shared) -> WidgetDaySelection? {
        store.read(WidgetDaySelection.self, from: fileName)
    }

    func save(to store: AppGroupStore = .shared) throws {
        try store.write(self, to: Self.fileName)
    }
}
