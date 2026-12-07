import SwiftUI

/// "Week" (spec §5.2): a day picker with arrows to neighbouring weeks and the chosen date's lessons with changes.
struct WeekView: View {
    @EnvironmentObject private var model: ScheduleModel
    @State private var selected = LocalDay(AppClock.now(), calendar: .autoupdatingCurrent)
    @State private var lessonRequest: LessonActionRequest?

    var body: some View {
        NavigationStack {
            Group {
                if let engine = model.engine() {
                    TimelineView(.everyMinute) { context in
                        WeekList(engine: engine, now: AppClock.shifted(context.date), selected: $selected) { (date: LocalDay, lesson: ScheduledLesson, action: LessonMenuAction) in
                            lessonRequest = model.handleLessonMenu(action, lesson: lesson, date: date)
                        }
                    }
                } else {
                    OnboardingView()
                }
            }
            .navigationTitle("Week")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    let today = LocalDay(AppClock.now(), calendar: .autoupdatingCurrent)
                    Button("Today") {
                        withAnimation { selected = today }
                    }
                    .disabled(selected == today || !model.hasData)
                }
            }
            .lessonQuickActions($lessonRequest, model: model)
        }
    }
}

private struct WeekList: View {
    let engine: ScheduleEngine
    let now: Date
    @Binding var selected: LocalDay
    let lessonAction: (LocalDay, ScheduledLesson, LessonMenuAction) -> Void

    @EnvironmentObject private var model: ScheduleModel
    @Environment(\.colorScheme) private var colorScheme

    private var calendar: Calendar { engine.calendar }

    var body: some View {
        let today = LocalDay(now, calendar: calendar)
        let days = weekDays(containing: selected).map { engine.day($0) }
        let tint = model.tint(for: colorScheme)

        List {
            Section {
                DayStrip(
                    days: days,
                    selected: $selected,
                    today: today,
                    calendar: calendar,
                    tint: tint,
                    selectedTextColor: colorScheme == .dark ? .black : .white
                ) { (weeks: Int) in
                    withAnimation { selected = selected.adding(days: 7 * weeks) }
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 6, bottom: 8, trailing: 6))
            } header: {
                Text(verbatim: weekRange(days.map(\.date)))
            }

            DaySection(
                day: engine.day(selected),
                calendar: calendar,
                now: now,
                showRooms: model.settings.showRooms,
                tint: tint,
                onLessonAction: lessonAction
            )
        }
        .listStyle(.insetGrouped)
        .environment(\.defaultMinListRowHeight, 20)
    }

    /// A week starting with the first day of the locale's calendar. Sunday only if it has lessons
    /// or is selected (spec: "Mon–Sat/Sun").
    private func weekDays(containing day: LocalDay) -> [LocalDay] {
        let offset = (day.weekday.calendarWeekday - calendar.firstWeekday + 7) % 7
        let start = day.adding(days: -offset)
        let all = (0..<7).map { start.adding(days: $0) }
        let hasSunday = !engine.lessons.items(for: .sun).isEmpty
        return all.filter { $0.weekday != .sun || hasSunday || $0 == selected || engine.day($0).hasChanges }
    }

    private func weekRange(_ days: [LocalDay]) -> String {
        guard let first = days.first, let last = days.last else { return "" }
        return "\(AppDates.dayMonth(first, calendar: calendar)) – \(AppDates.dayMonth(last, calendar: calendar))"
    }
}

/// A horizontal day picker: ‹ Mon Tue … ›. An orange dot — this day has changes.
private struct DayStrip: View {
    let days: [DaySchedule]
    @Binding var selected: LocalDay
    let today: LocalDay
    let calendar: Calendar
    let tint: Color
    let selectedTextColor: Color
    let shiftWeek: (Int) -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button {
                shiftWeek(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .frame(width: 26, height: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text("Previous week"))

            ForEach(days, id: \.date) { (day: DaySchedule) in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { selected = day.date }
                } label: {
                    chip(day)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: AppDates.dayTitle(day.date, calendar: calendar)))
                .accessibilityAddTraits(day.date == selected ? .isSelected : [])
            }

            Button {
                shiftWeek(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.body.weight(.semibold))
                    .frame(width: 26, height: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text("Next week"))
        }
    }

    private func chip(_ day: DaySchedule) -> some View {
        let isSelected = day.date == selected
        let isToday = day.date == today
        let isSchool = day.isSchoolDay
        return VStack(spacing: 2) {
            Text(verbatim: AppDates.weekdayShort(day.date, calendar: calendar))
                .font(.caption2.weight(.semibold))
            Text(verbatim: AppDates.dayNumber(day.date, calendar: calendar))
                .font(.callout.weight(.bold).monospacedDigit())
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .foregroundStyle(chipText(isSelected: isSelected, isToday: isToday, isSchool: isSchool))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? AnyShapeStyle(tint) : AnyShapeStyle(Color(.tertiarySystemFill)))
        )
        .overlay(alignment: .topTrailing) {
            if day.hasChanges {
                ChangeDot(size: 6)
                    .padding(4)
            }
        }
        .contentShape(Rectangle())
    }

    private func chipText(isSelected: Bool, isToday: Bool, isSchool: Bool) -> AnyShapeStyle {
        if isSelected { return AnyShapeStyle(selectedTextColor) }
        if isToday { return AnyShapeStyle(tint) }
        return isSchool ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary)
    }
}
