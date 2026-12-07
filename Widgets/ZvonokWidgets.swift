import AppIntents
import SwiftUI
import WidgetKit

@main
struct ZvonokWidgetsBundle: WidgetBundle {
    var body: some Widget {
        HomeWidget()
        LockWidget()
        // The Live Activity (spec §7) lives in this same extension: since iOS 16.1, the version check is in Shared/Compat.
        AdaptiveLiveActivityWidgets().body
    }
}

// MARK: - Home screen widget S/M/L (spec §6.1)

struct HomeEntry: TimelineEntry {
    let date: Date
    let state: ScheduleState
    let settings: AppSettings
    let problem: WidgetProblem?
    /// The large widget's day chosen with ‹ › (iOS 17+); `nil` — "today".
    var selectedDay: DaySchedule?
    var dayOffset = 0
    /// Direction of the last move — for the day change animation.
    var dayStep = 1
}

struct HomeProvider: TimelineProvider {
    func placeholder(in context: Context) -> HomeEntry {
        HomeEntry(date: .now, state: ScheduleState(kind: .noData, date: .now), settings: AppSettings(), problem: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (HomeEntry) -> Void) {
        let data = WidgetData.load()
        let now = AppClock.now()
        let offset = data.selection?.offset(at: now, calendar: data.calendar) ?? 0
        completion(data.entry(at: now, dayOffset: offset, step: data.selection?.step ?? 1))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HomeEntry>) -> Void) {
        let realNow = Date()
        // App time: real, except in the screenshot demo mode (AppClock).
        let shift = AppClock.offset
        let now = realNow.addingTimeInterval(shift)
        let data = WidgetData.load()
        let plan = WidgetTimeline.plan(now: now, engine: data.engine)
        let days = WidgetTimeline.dayEntries(plan, selection: data.selection, calendar: data.calendar)
        let entries = days.map { (day: WidgetTimeline.DayEntry) -> HomeEntry in
            data.entry(at: day.date, dayOffset: day.dayOffset, step: day.step, shift: shift)
        }

        try? AppGroupStore.shared.write(
            WidgetHeartbeat(date: realNow, sawSchedule: data.engine != nil, entries: entries.count, diagnostics: AppGroup.diagnostics),
            to: WidgetHeartbeat.fileName
        )
        completion(Timeline(entries: entries, policy: .after(plan.reloadAt.addingTimeInterval(-shift))))
    }
}

/// Widget data, read once per timeline.
private struct WidgetData {
    let engine: ScheduleEngine?
    let settings: AppSettings
    let problem: WidgetProblem?
    /// The day chosen with ‹ › (iOS 17+). On iOS 16 there are no buttons, and no file either.
    let selection: WidgetDaySelection?

    var calendar: Calendar { engine?.calendar ?? .autoupdatingCurrent }

    static func load() -> WidgetData {
        let store = ScheduleStore.shared
        guard store.isAvailable else {
            return WidgetData(engine: nil, settings: AppSettings(), problem: .noAppGroup, selection: nil)
        }
        var engine: ScheduleEngine?
        if let bells = store.loadBells(), let lessons = store.loadLessons() {
            engine = ScheduleEngine(bells: bells, lessons: lessons, calendar: .autoupdatingCurrent)
        }
        return WidgetData(engine: engine, settings: AppSettings.load(), problem: nil, selection: WidgetDaySelection.load())
    }

    /// An entry for `date` on the app clock; in the timeline it is placed at `date − shift`.
    func entry(at date: Date, dayOffset: Int = 0, step: Int = 1, shift: TimeInterval = 0) -> HomeEntry {
        let state = engine?.state(at: date) ?? ScheduleState(kind: .noData, date: date)
        var selectedDay: DaySchedule?
        if dayOffset != 0, let engine {
            selectedDay = engine.day(LocalDay(date, calendar: engine.calendar).adding(days: dayOffset))
        }
        return HomeEntry(
            date: date.addingTimeInterval(-shift),
            state: state,
            settings: settings,
            problem: problem,
            selectedDay: selectedDay,
            dayOffset: selectedDay == nil ? 0 : dayOffset,
            dayStep: step
        )
    }
}

struct HomeWidget: Widget {
    let kind = "ZvonokHome"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: HomeProvider()) { entry in
            HomeWidgetEntryView(entry: entry)
        }
        .configurationDisplayName(Text("Schedule"))
        .description(Text("Current lesson, time to the bell and the next lesson."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .adaptiveContentMarginsDisabled()
    }
}

struct HomeWidgetEntryView: View {
    let entry: HomeEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let palette = WidgetPalette(settings: entry.settings, system: colorScheme, contrast: contrast)
        let content = makeContent()
        // The ‹ › buttons — only on the large widget, only since iOS 17 (Button(intent:)), and when there is a schedule.
        let controls: WidgetDayControls? = size == .large && WidgetCompat.supportsInteractiveButtons && entry.problem == nil && content.kind != .noData
            ? WidgetDayControls(isShifted: entry.dayOffset != 0, interactive: true)
            : nil
        HomeWidgetView(size: size, content: content, palette: palette, dayControls: controls)
            .adaptiveDayTransition(id: entry.dayOffset, step: entry.dayStep)
            // The widget theme may be forced: system colors (the orange mark
            // with its increased-contrast variant) are resolved for it.
            .environment(\.colorScheme, palette.colorScheme)
            .adaptiveWidgetLook()
            .adaptiveWidgetBackground(solid: palette.surface) {
                WidgetUnderlay(palette: palette)
            }
    }

    /// The large widget on a day chosen with the buttons — the day view, otherwise the normal state.
    private func makeContent() -> WidgetContent {
        let builder = WidgetContentBuilder(settings: entry.settings)
        if size == .large, let day = entry.selectedDay {
            return builder.dayContent(for: day, offset: entry.dayOffset)
        }
        return builder.content(for: entry.state, problem: entry.problem)
    }

    private var size: HomeWidgetSize {
        switch family {
        case .systemMedium: return .medium
        case .systemLarge: return .large
        default: return .small
        }
    }
}

// MARK: - Lock screen (spec §6.3)

/// The same data and timeline as the home screen widgets (spec §6.4).
struct LockWidget: Widget {
    let kind = "ZvonokLock"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: HomeProvider()) { entry in
            LockWidgetEntryView(entry: entry)
        }
        .configurationDisplayName(Text("Schedule"))
        .description(Text("Lesson and time to the bell on the Lock Screen."))
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct LockWidgetEntryView: View {
    let entry: HomeEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let content = WidgetContentBuilder(settings: entry.settings).lockContent(for: entry.state, problem: entry.problem)
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                LockCircularView(content: content)
            }
            .adaptiveAccessoryBackground()
        case .accessoryRectangular:
            ZStack {
                AccessoryWidgetBackground()
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                LockRectangularView(content: content)
            }
            .adaptiveAccessoryBackground()
        default:
            LockInlineView(content: content)
                .adaptiveAccessoryBackground()
        }
    }
}
