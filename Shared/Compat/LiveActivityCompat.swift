import ActivityKit
import Foundation

// Live Activity (spec §1.3, §7). All ActivityKit version checks live only here:
// - iOS 16.0: no Live Activity, the start button is hidden;
// - iOS 16.1: ActivityKit without `staleDate` (after the bell the timer just stays at 0:00);
// - iOS 16.2+: `ActivityContent` with `staleDate`, the view follows `isStale`.
// Starting and updating happen only in the app: this file is not part of the widget extension (project.yml).
// The extension parts (the widget in `WidgetBundle`, `isStale`) are in LiveActivityWidgetCompat.swift.

enum LiveActivityCompat {
    enum StartError: Error, Equatable {
        case unavailable
        case disabled
        case failed(String)
    }

    /// Whether ActivityKit exists on this iOS version.
    static var isAvailable: Bool {
        if #available(iOS 16.1, *) {
            return true
        }
        return false
    }

    /// Live Activities are allowed for the app in iOS Settings.
    static var areEnabled: Bool {
        if #available(iOS 16.1, *) {
            return ActivityAuthorizationInfo().areActivitiesEnabled
        }
        return false
    }

    /// Whether there is an activity that has not ended (running, or stale without an update).
    static var isRunning: Bool {
        if #available(iOS 16.1, *) {
            return !liveActivities().isEmpty
        }
        return false
    }

    /// Start. Works only while the app is on screen (an iOS 16 limitation).
    static func start(_ update: LessonActivityUpdate) throws {
        guard #available(iOS 16.1, *) else { throw StartError.unavailable }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { throw StartError.disabled }
        let attributes = LessonActivityAttributes(dayDate: update.dayDate)
        do {
            let activity: Activity<LessonActivityAttributes>
            if #available(iOS 16.2, *) {
                activity = try Activity<LessonActivityAttributes>.request(
                    attributes: attributes,
                    content: ActivityContent(state: update.state, staleDate: update.staleDate),
                    pushType: nil
                )
            } else {
                activity = try Activity<LessonActivityAttributes>.request(
                    attributes: attributes,
                    contentState: update.state,
                    pushType: nil
                )
            }
            if update.isFinal {
                // Last lesson: set the scheduled end right away.
                Task {
                    await end(activity, state: update.state, staleDate: update.staleDate, dismissAt: update.dismissalDate)
                }
            }
        } catch {
            throw StartError.failed(error.localizedDescription)
        }
    }

    /// Sends the recalculated state to every running activity (spec §7, "Updating on bells").
    /// An activity for another day ends at once; during the last lesson it ends with `dismissalPolicy`.
    static func update(_ update: LessonActivityUpdate) async {
        guard #available(iOS 16.1, *) else { return }
        for activity in liveActivities() {
            if activity.attributes.dayDate != update.dayDate {
                await end(activity, state: nil, staleDate: nil, dismissAt: nil)
            } else if update.isFinal {
                await end(activity, state: update.state, staleDate: update.staleDate, dismissAt: update.dismissalDate)
            } else if #available(iOS 16.2, *) {
                await activity.update(ActivityContent(state: update.state, staleDate: update.staleDate))
            } else {
                await activity.update(using: update.state)
            }
        }
    }

    /// End all: with the last content until `dismissAt` (`nil` or already past — remove at once).
    static func endAll(dismissAt: Date? = nil) async {
        guard #available(iOS 16.1, *) else { return }
        for activity in liveActivities() {
            await end(activity, state: nil, staleDate: nil, dismissAt: dismissAt)
        }
    }

    @available(iOS 16.1, *)
    private static func liveActivities() -> [Activity<LessonActivityAttributes>] {
        Activity<LessonActivityAttributes>.activities.filter { (activity: Activity<LessonActivityAttributes>) -> Bool in
            activity.activityState != .ended && activity.activityState != .dismissed
        }
    }

    @available(iOS 16.1, *)
    private static func end(
        _ activity: Activity<LessonActivityAttributes>,
        state: LessonActivityState?,
        staleDate: Date?,
        dismissAt: Date?
    ) async {
        let policy: ActivityUIDismissalPolicy
        if let dismissAt, dismissAt > Date() {
            policy = .after(dismissAt)
        } else {
            policy = .immediate
        }
        if #available(iOS 16.2, *) {
            let content = state.map { (value: LessonActivityState) -> ActivityContent<LessonActivityState> in
                ActivityContent(state: value, staleDate: staleDate)
            }
            await activity.end(content, dismissalPolicy: policy)
        } else {
            await activity.end(using: state, dismissalPolicy: policy)
        }
    }
}
