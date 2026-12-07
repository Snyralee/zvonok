import Foundation
import SwiftUI
import WidgetKit

/// The schedule state in the app: the loaded files and operations on them.
@MainActor
final class ScheduleModel: ObservableObject {
    @Published private(set) var bells: BellSchedule?
    @Published private(set) var lessons: LessonSchedule?
    @Published private(set) var meta = ScheduleMeta()
    /// Theme, accent, rooms — shared with the widgets (`settings.json` in the App Group).
    @Published private(set) var settings = AppSettings.load()
    /// A file opened via "Open in Bell" that waits for the preview.
    @Published var pendingImport: PendingImport?
    /// The selected tab and the path in the Editor tab — to open the editor from other screens.
    @Published var tab: AppTab = .today
    @Published var editorPath: [EditorRoute] = []
    /// The result of the last notification scheduling (a row in Settings).
    @Published private(set) var notificationSummary: NotificationScheduler.Summary?
    /// The Live Activity on the lock screen (spec §7).
    @Published private(set) var liveActivityRunning = LiveActivityCompat.isRunning
    /// The start result for the alert on Today.
    @Published var liveActivityMessage: LiveActivityMessage?

    let store: ScheduleStore

    init(store: ScheduleStore = .shared) {
        self.store = store
        reload()
    }

    var hasData: Bool { bells != nil && lessons != nil }

    func reload() {
        bells = store.loadBells()
        lessons = store.loadLessons()
        meta = store.meta
        settings = AppSettings.load()
    }

    /// Saves the settings and redraws the widgets at once (spec §6.4).
    func update(settings newValue: AppSettings) {
        guard newValue != settings else { return }
        settings = newValue
        try? newValue.save()
        WidgetCenter.shared.reloadAllTimelines()
        rescheduleNotifications()
    }

    /// Remove our notifications and schedule them again from the current files and settings (spec §8).
    func rescheduleNotifications() {
        let bells = bells
        let lessons = lessons
        let settings = settings
        Task { @MainActor in
            let summary = await NotificationScheduler.shared.reschedule(bells: bells, lessons: lessons, settings: settings)
            self.notificationSummary = summary
        }
    }

    /// At launch: remove changes older than 30 days (spec §3.2.1).
    func launchMaintenance(now: Date = AppClock.now()) {
        let today = LocalDay(now, calendar: .autoupdatingCurrent)
        if (try? store.pruneOldChanges(today: today)) ?? 0 > 0 {
            reload()
            refreshDependents()
        }
    }

    func analyze(_ data: Data) -> ImportResult {
        ScheduleImporter.analyze(data, currentBells: bells, currentLessons: lessons)
    }

    /// Whether there are changes to ask about when importing `lessons.json`.
    var hasExistingChanges: Bool { !(lessons?.changes.isEmpty ?? true) }

    func apply(_ file: ImportedFile, strategy: ChangesMergeStrategy = .keepMine) throws {
        switch file {
        case let .bells(bells):
            try store.save(bells, source: .import)
        case let .lessons(lessons):
            try store.importLessons(lessons, strategy: strategy)
        }
        reload()
        refreshDependents()
    }

    /// After an import and any save (changes included): widgets, notifications and Live Activity.
    /// A saved change for today goes into the running Live Activity at once (spec §7).
    func refreshDependents() {
        WidgetCenter.shared.reloadAllTimelines()
        rescheduleNotifications()
        refreshLiveActivity()
    }

    // MARK: - Live Activity (spec §7)

    func startLiveActivity() {
        Task { @MainActor in
            let result = await LiveActivityController.start()
            self.liveActivityRunning = LiveActivityCompat.isRunning
            self.liveActivityMessage = LiveActivityMessage(text: result.message)
        }
    }

    func stopLiveActivity() {
        Task { @MainActor in
            await LiveActivityController.stop()
            self.liveActivityRunning = LiveActivityCompat.isRunning
        }
    }

    func refreshLiveActivity() {
        Task { @MainActor in
            await LiveActivityController.refresh()
            self.liveActivityRunning = LiveActivityCompat.isRunning
        }
    }

    func liveActivityAppBecameActive() {
        let settings = settings
        Task { @MainActor in
            await LiveActivityController.appBecameActive(settings: settings)
            self.liveActivityRunning = LiveActivityCompat.isRunning
        }
    }

    // MARK: - Editor (spec §5.2)

    /// Saving from the editor: previous versions go to the history, the status says "edited in the editor".
    /// Only changed files are passed, already normalized and checked.
    func saveFromEditor(bells newBells: BellSchedule? = nil, lessons newLessons: LessonSchedule? = nil) throws {
        if let newBells {
            try store.save(newBells, source: .editor)
        }
        if let newLessons {
            try store.save(newLessons, source: .editor)
        }
        reload()
        refreshDependents()
    }

    /// Editing a change for one date with an immediate save (the lesson sheet from Week and Today).
    /// Returns this change's validation errors; with errors nothing is saved.
    func updateChange(on date: LocalDay, _ update: (inout DayChange) -> Void) throws -> [ImportIssue] {
        guard var edited = lessons else { return [] }
        var change = edited.change(on: date) ?? DayChange(date: date)
        update(&change)
        edited.setChange(change)
        let normalized = edited.normalizedForSaving()
        let errors = Self.changeErrors(on: date, lessons: normalized, bells: bells)
        guard errors.isEmpty else { return errors }
        try saveFromEditor(lessons: normalized)
        return []
    }

    /// Errors of the change entry for a date in the normalized lessons file.
    static func changeErrors(on date: LocalDay, lessons: LessonSchedule, bells: BellSchedule?) -> [ImportIssue] {
        guard let path = EditorValidation.changePath(for: date, in: lessons) else { return [] }
        return EditorValidation.issues(lessons: lessons, bells: bells).at(path).errorsOnly
    }

    func openEditor(_ route: EditorRoute? = nil) {
        tab = .editor
        editorPath = route.map { [$0] } ?? []
    }

    // MARK: - Data: export, history, deletion (spec §3.3, §5 "Data")

    /// The current files for "Share".
    var exportURLs: [URL] {
        var urls: [URL] = []
        if bells != nil, let url = store.url(for: .bells) { urls.append(url) }
        if lessons != nil, let url = store.url(for: .lessons) { urls.append(url) }
        return urls
    }

    func history(_ kind: ScheduleFileKind) -> [HistoryItem] {
        store.history(kind)
    }

    func restore(_ item: HistoryItem) throws {
        try store.restore(item)
        reload()
        refreshDependents()
    }

    /// Deletes both files; before that they go into the history.
    func deleteSchedule() throws {
        try store.deleteAll()
        reload()
        refreshDependents()
    }

    /// The app's accent color for the current scheme (spec §5.3, `.tint`).
    func tint(for scheme: ColorScheme) -> Color {
        settings.accent.text(dark: scheme == .dark)
    }

    func engine(calendar: Calendar = .autoupdatingCurrent) -> ScheduleEngine? {
        guard let bells, let lessons else { return nil }
        return ScheduleEngine(bells: bells, lessons: lessons, calendar: calendar)
    }

    // MARK: - Opening a file from outside

    func open(url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            pendingImport = PendingImport(fileName: url.lastPathComponent, data: data)
        } catch {
            pendingImport = PendingImport(fileName: url.lastPathComponent, data: Data(), readError: error.localizedDescription)
        }
    }
}

enum AppTab: Hashable {
    case today, week, editor, settings
}

/// Screens of the Editor tab (spec §5.2, designs/editor.html).
enum EditorRoute: Hashable {
    case subjects
    /// The weekday and lesson to open right away (from the lesson menu in Week).
    case week(Weekday?, lesson: Int?)
    case bells
    case changes
    case change(LocalDay)
    case history
}

struct LiveActivityMessage: Identifiable {
    let id = UUID()
    var text: String
}

struct PendingImport: Identifiable {
    let id = UUID()
    var fileName: String
    var data: Data
    var readError: String?
}

/// Templates from `Examples/` in the interface language (spec §10.1).
enum ExampleFiles {
    static var languageCode: String {
        Bundle.main.preferredLocalizations.first?.hasPrefix("ru") == true ? "ru" : "en"
    }

    static func url(_ kind: ScheduleFileKind, language: String = languageCode) -> URL? {
        Bundle.main.url(forResource: "\(kind.rawValue).example.\(language)", withExtension: "json")
    }
}
