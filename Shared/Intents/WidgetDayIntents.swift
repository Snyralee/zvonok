import AppIntents
import Foundation

// The ‹ › buttons of the large widget (spec §5.1, §6.1; `Button(intent:)` — iOS 17+, via Shared/Compat).
//
// This file is in both the app and the widget extension: `Button(intent:)` requires
// the intent to be in the extension (that's where it runs), and the app needs it
// for the widget previews. These intents are not shown in Shortcuts (`isDiscoverable = false`):
// only the buttons need them, so there are no duplicates there in any form.
// After `perform` WidgetKit reloads the widget timeline itself.

/// "Show another day in the widget": ‹ (−1) and › (+1).
struct ShiftWidgetDayIntent: AppIntent {
    static var title: LocalizedStringResource = "Show Another Day in the Widget"
    static var description = IntentDescription("Switches the large widget to the previous or next day. After 10 minutes or at midnight it returns to today.")
    static var isDiscoverable: Bool = false

    @Parameter(title: "Days")
    var offset: Int

    init() {}

    init(offset: Int) {
        self.offset = offset
    }

    func perform() async throws -> some IntentResult {
        let calendar = Calendar.autoupdatingCurrent
        let selection = WidgetDaySelection.shifted(WidgetDaySelection.load(), by: offset, now: AppClock.now(), calendar: calendar)
        try? selection.save()
        return .result()
    }
}

/// "Return the widget to today".
struct ResetWidgetDayIntent: AppIntent {
    static var title: LocalizedStringResource = "Show Today in the Widget"
    static var description = IntentDescription("Returns the large widget to today.")
    static var isDiscoverable: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        let calendar = Calendar.autoupdatingCurrent
        let selection = WidgetDaySelection.reset(WidgetDaySelection.load(), now: AppClock.now(), calendar: calendar)
        try? selection.save()
        return .result()
    }
}
