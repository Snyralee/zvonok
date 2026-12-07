import ActivityKit
import SwiftUI
import WidgetKit

// Live Activity in the widget extension (spec §1.3, §7): version checks live only here.

/// Live Activity widgets for `WidgetBundle`: there are none on iOS 16.0.
struct AdaptiveLiveActivityWidgets: WidgetBundle {
    var body: some Widget {
        if #available(iOS 16.1, *) {
            LessonActivityWidget()
        }
    }
}

@available(iOS 16.1, *)
extension ActivityViewContext {
    /// `isStale` exists since iOS 16.2; on 16.1 an activity never goes stale.
    var adaptiveIsStale: Bool {
        if #available(iOS 16.2, *) {
            return isStale
        }
        return false
    }
}
