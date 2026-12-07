import Foundation
import UserNotifications

/// Schedules local bell notifications (spec §8) with `NotificationPlanner`.
///
/// Before each scheduling all our requests are removed by the identifier prefix.
/// Calls run strictly in sequence, so quick edits in a row don't mix up the requests.
@MainActor
final class NotificationScheduler {
    static let shared = NotificationScheduler()

    /// The result of the last scheduling — for the row in Settings.
    struct Summary: Equatable {
        enum Status: Equatable {
            case off
            case noData
            /// Notifications are turned off in iOS Settings.
            case denied
            case scheduled
        }

        var status: Status
        var count = 0
        var lastDate: Date?
    }

    private let center = UNUserNotificationCenter.current()
    private var queue: Task<Summary, Never>?

    /// Permission is requested only when the toggle is turned on for the first time (spec §8).
    func requestAuthorization() async -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        @unknown default:
            return false
        }
    }

    func isDenied() async -> Bool {
        await center.notificationSettings().authorizationStatus == .denied
    }

    /// Remove our requests and schedule again for 7 days ahead.
    @discardableResult
    func reschedule(bells: BellSchedule?, lessons: LessonSchedule?, settings: AppSettings, now: Date = .now) async -> Summary {
        let previous = queue
        let task = Task { @MainActor () -> Summary in
            _ = await previous?.value
            return await self.perform(bells: bells, lessons: lessons, settings: settings, now: now)
        }
        queue = task
        return await task.value
    }

    private func perform(bells: BellSchedule?, lessons: LessonSchedule?, settings: AppSettings, now: Date) async -> Summary {
        let pending = await center.pendingNotificationRequests()
        let ours = pending.map(\.identifier).filter { $0.hasPrefix(NotificationPlanner.idPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: ours)

        guard settings.notificationsEnabled else { return Summary(status: .off) }
        guard let bells, let lessons else { return Summary(status: .noData) }
        let authorization = await center.notificationSettings().authorizationStatus
        switch authorization {
        case .authorized, .provisional, .ephemeral:
            break
        default:
            return Summary(status: .denied)
        }

        let calendar = Calendar.autoupdatingCurrent
        let planner = NotificationPlanner(
            engine: ScheduleEngine(bells: bells, lessons: lessons, calendar: calendar),
            settings: settings
        )
        let others = pending.count - ours.count
        let plan = planner.plan(now: now, limit: NotificationPlanner.systemLimit - others)
        var added = 0
        for item in plan {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            content.threadIdentifier = "zvonok.lessons"
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: item.date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let request = UNNotificationRequest(identifier: item.id, content: content, trigger: trigger)
            do {
                try await center.add(request)
                added += 1
            } catch {
                continue
            }
        }
        return Summary(status: .scheduled, count: added, lastDate: plan.last?.date)
    }
}

/// Shows notifications even while the app is open (otherwise iOS hides them).
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationPresenter()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}
