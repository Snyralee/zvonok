import BackgroundTasks
import Foundation
import WidgetKit

/// `BGAppRefreshTask` (spec §6.4, §8): when iOS gives the app time in the background,
/// reschedule notifications 7 days ahead and redraw the widgets.
/// Without this, notifications would run out after a week without opening the app.
enum BackgroundRefresh {
    /// Matches `BGTaskSchedulerPermittedIdentifiers` in Info.plist.
    static let identifier = "com.snyralee.zvonok.refresh"

    /// Request the next run. iOS decides when; it won't run earlier than the given time.
    /// While a Live Activity is on the lock screen we ask for time more often: it's its only way
    /// to update on a bell without opening the app (iOS still decides by itself).
    static func schedule(now: Date = .now) {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        let interval: TimeInterval = LiveActivityCompat.isRunning ? 15 * 60 : 6 * 60 * 60
        request.earliestBeginDate = now.addingTimeInterval(interval)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Notifications, widgets and Live Activity (spec §7: updating without push — here too).
    @MainActor
    static func run() async {
        schedule()
        await AppRefresh.run()
    }
}
