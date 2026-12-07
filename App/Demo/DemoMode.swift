import Foundation

/// Demo mode for CI screenshots (UI tests, spec §1.3 item 5, section 11 stage 8).
///
/// Turned on only by launch arguments passed by the UI test; a normal launch
/// (including from AltStore) has none, and the app works as always.
/// - `-ZvonokDemo 2026-12-14T11:13` — example schedules in the interface language and the clock
///   of the app and widgets set to this moment (`AppClock`, the offset is written to the App Group);
/// - `-ZvonokDemoTheme light|dark|auto` — the theme;
/// - `-ZvonokDemoScreen today|week|editor|settings|widgets` — the open screen;
/// - `-ZvonokDemoWidgetDay 1` — the large widget in the preview on another day (‹ › buttons).
enum DemoMode {
    private static let defaults = UserDefaults.standard

    static var isActive: Bool { defaults.string(forKey: "ZvonokDemo") != nil }

    static var screen: String? { isActive ? defaults.string(forKey: "ZvonokDemoScreen") : nil }

    static var widgetDayOffset: Int { isActive ? defaults.integer(forKey: "ZvonokDemoWidgetDay") : 0 }

    /// The tab for `-ZvonokDemoScreen`.
    static var tab: AppTab? {
        switch screen {
        case "today"?: return .today
        case "week"?: return .week
        case "editor"?: return .editor
        case "settings"?: return .settings
        default: return nil
        }
    }

    /// Called at launch before the model is created.
    static func applyIfRequested() {
        guard let text = defaults.string(forKey: "ZvonokDemo"), let target = parse(text) else { return }
        let store = ScheduleStore.shared
        AppClock.offset = target.timeIntervalSinceNow
        try? AppGroupStore.shared.write(AppClock.Stored(offset: AppClock.offset), to: AppClock.fileName)

        if let url = ExampleFiles.url(.bells), let data = try? Data(contentsOf: url), let bells = ScheduleImporter.loadBells(data) {
            try? store.save(bells, source: .import)
        }
        if let url = ExampleFiles.url(.lessons), let data = try? Data(contentsOf: url), let lessons = ScheduleImporter.loadLessons(data) {
            try? store.save(lessons, source: .import)
        }
        var settings = AppSettings.load()
        switch defaults.string(forKey: "ZvonokDemoTheme") {
        case "light"?: settings.theme = .light
        case "dark"?: settings.theme = .dark
        default: settings.theme = .auto
        }
        settings.accent = .ice
        settings.showRooms = true
        try? settings.save()
        // The widget shows "today".
        try? WidgetDaySelection(offset: 0, changedAt: AppClock.now()).save()
    }

    private static func parse(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return formatter.date(from: text)
    }
}
