import Foundation

/// The clock of the app and widgets.
///
/// Usually the real time. Demo mode for CI screenshots (launch argument `-ZvonokDemo`,
/// see App/Demo) shifts the clock to a given moment, e.g. "Mon Dec 14, 11:13", and writes the offset
/// to the App Group so widgets show the same moment. Without demo mode there is no file and the offset is 0.
enum AppClock {
    static let fileName = "demo-clock.json"

    struct Stored: Codable, Hashable {
        var offset: TimeInterval
    }

    /// Clock offset in seconds (0 — real time).
    static var offset: TimeInterval = AppGroupStore.shared.read(Stored.self, from: fileName)?.offset ?? 0

    static func now() -> Date {
        Date().addingTimeInterval(offset)
    }

    /// Real time → app time (for `TimelineView` and the like).
    static func shifted(_ date: Date) -> Date {
        date.addingTimeInterval(offset)
    }
}
