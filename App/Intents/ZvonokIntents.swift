import AppIntents
import Foundation

// App Intents (spec §5.1): visible in Shortcuts, automations included.
// Every intent also updates the Live Activity (spec §7: updating without push).
// ShiftWidgetDayIntent and ResetWidgetDayIntent (iOS 17+) — stage 8.

/// "Start the timetable on the lock screen".
struct StartLessonActivityIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Schedule on Lock Screen"
    static var description = IntentDescription("Shows the current lesson and the time to the bell on the Lock Screen (Live Activity). Not started on days without lessons.")
    /// On iOS 16 a Live Activity starts only while the app is on screen.
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let result = await LiveActivityController.start()
        return .result(dialog: IntentDialog(stringLiteral: result.message))
    }
}

/// "Stop the timetable on the lock screen".
struct StopLessonActivityIntent: AppIntent {
    static var title: LocalizedStringResource = "Stop Schedule on Lock Screen"
    static var description = IntentDescription("Removes the Live Activity from the Lock Screen.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        await LiveActivityController.stop()
        return .result(dialog: IntentDialog(stringLiteral: L10n.text("Live Activity stopped")))
    }
}

/// "Current lesson": "Physics, room 312, until 10:30".
struct GetCurrentLessonIntent: AppIntent {
    static var title: LocalizedStringResource = "Current Lesson"
    static var description = IntentDescription("Returns the current lesson as text, for example “Physics, Room 312, until 10:30”.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let now = Date()
        let store = ScheduleStore.shared
        let state = ScheduleEngine.state(
            at: now,
            bells: store.loadBells(),
            lessons: store.loadLessons(),
            calendar: .autoupdatingCurrent
        )
        let text = WidgetContentBuilder(settings: AppSettings.load()).currentLessonText(for: state)
        await LiveActivityController.refresh(now: now)
        return .result(value: text, dialog: IntentDialog(stringLiteral: text))
    }
}

/// "Refresh widgets and Live Activity": widgets, notifications for 7 days and the Live Activity.
/// An automation with it on key bells replaces push updates (README).
struct RefreshIntent: AppIntent {
    static var title: LocalizedStringResource = "Update Widgets and Live Activity"
    static var description = IntentDescription("Recalculates widgets, lesson notifications and the Live Activity. Run it from an automation at the bells.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        await AppRefresh.run()
        return .result(dialog: IntentDialog(stringLiteral: L10n.text("Updated")))
    }
}
