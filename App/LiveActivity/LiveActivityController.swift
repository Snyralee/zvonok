import Foundation
import WidgetKit

/// Live Activity in the app (spec §7): start, update and end.
///
/// Push updates are unavailable with free signing, so the state is recalculated
/// whenever the app gets time: opening, `BGAppRefreshTask`, any intent,
/// saving a change. The schedule is read straight from the App Group — so it works without screens too.
@MainActor
enum LiveActivityController {
    enum StartResult: Equatable {
        case started
        case updated
        case noSchedule
        case notSchoolDay
        case lessonsOver
        case unavailable
        case disabled
        case failed(String)

        var message: String {
            switch self {
            case .started: return L10n.text("Live Activity started")
            case .updated: return L10n.text("Live Activity is already on the Lock Screen and has been updated")
            case .noSchedule: return L10n.text("No schedule")
            case .notSchoolDay: return L10n.text("No lessons today: Live Activity was not started")
            case .lessonsOver: return L10n.text("Lessons are over for today: Live Activity was not started")
            case .unavailable: return L10n.text("Live Activity needs iOS 16.1 or later")
            case .disabled: return L10n.text("Live Activities are turned off for the app in iOS Settings")
            case let .failed(reason): return L10n.text("Couldn't start Live Activity: \(reason)")
            }
        }
    }

    /// A start deferred until the app opens: on iOS 16 a Live Activity can be started
    /// only while the app is on screen, and an intent from an automation may have run earlier.
    private static let pendingStartKey = "liveActivityPendingStart"

    static func plan(now: Date = .now) -> LessonActivityPlan {
        let store = ScheduleStore.shared
        var engine: ScheduleEngine?
        if let bells = store.loadBells(), let lessons = store.loadLessons() {
            engine = ScheduleEngine(bells: bells, lessons: lessons, calendar: .autoupdatingCurrent)
        }
        return LessonActivityPlanner.plan(engine: engine, settings: AppSettings.load(), now: now)
    }

    static var isRunning: Bool { LiveActivityCompat.isRunning }

    /// The "Start Live Activity" button and `StartLessonActivityIntent`.
    @discardableResult
    static func start(now: Date = .now) async -> StartResult {
        guard LiveActivityCompat.isAvailable else { return .unavailable }
        let current = plan(now: now)
        guard let update = current.update else {
            await apply(current)
            switch current {
            case .noSchedule: return .noSchedule
            case .lessonsOver: return .lessonsOver
            default: return .notSchoolDay
            }
        }
        if isRunning {
            await LiveActivityCompat.update(update)
            return .updated
        }
        do {
            try LiveActivityCompat.start(update)
            UserDefaults.standard.removeObject(forKey: pendingStartKey)
            return .started
        } catch LiveActivityCompat.StartError.disabled {
            return .disabled
        } catch LiveActivityCompat.StartError.unavailable {
            return .unavailable
        } catch LiveActivityCompat.StartError.failed(let reason) {
            // Most likely the app is not on screen yet: start when it opens.
            UserDefaults.standard.set(true, forKey: pendingStartKey)
            return .failed(reason)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Recalculate and send the state to the running activity (or end it).
    static func refresh(now: Date = .now) async {
        guard isRunning else { return }
        await apply(plan(now: now))
    }

    static func stop() async {
        UserDefaults.standard.removeObject(forKey: pendingStartKey)
        await LiveActivityCompat.endAll()
    }

    /// When the app opens: a deferred start from Shortcuts, "Start from the app", an update.
    static func appBecameActive(settings: AppSettings, now: Date = .now) async {
        let pending = UserDefaults.standard.bool(forKey: pendingStartKey)
        UserDefaults.standard.removeObject(forKey: pendingStartKey)
        if isRunning {
            await refresh(now: now)
        } else if pending || settings.liveActivityAutoStart, plan(now: now).update != nil {
            await start(now: now)
        }
    }

    private static func apply(_ plan: LessonActivityPlan) async {
        switch plan {
        case let .show(update):
            await LiveActivityCompat.update(update)
        case let .lessonsOver(dismissalDate):
            await LiveActivityCompat.endAll(dismissAt: dismissalDate)
        case .notSchoolDay, .noSchedule:
            await LiveActivityCompat.endAll()
        }
    }
}

/// Recalculate everything that depends on the schedule and time (`RefreshIntent`, `BGAppRefreshTask`):
/// widgets, notifications for 7 days and the Live Activity.
@MainActor
enum AppRefresh {
    static func run(now: Date = .now) async {
        let store = ScheduleStore.shared
        let today = LocalDay(now, calendar: .autoupdatingCurrent)
        _ = try? store.pruneOldChanges(today: today)
        WidgetCenter.shared.reloadAllTimelines()
        await NotificationScheduler.shared.reschedule(
            bells: store.loadBells(),
            lessons: store.loadLessons(),
            settings: AppSettings.load(),
            now: now
        )
        await LiveActivityController.refresh(now: now)
    }
}
