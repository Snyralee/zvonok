import Foundation

/// Access to the String Catalog from shared code (app, widget, tests).
///
/// In the app and the widget strings come from their own bundle (`.main`).
/// Tests swap `bundle` for the test bundle's `ru.lproj`/`en.lproj`
/// and `locale` to check both languages and plural forms.
enum L10n {
    static var bundle: Bundle = .main
    static var locale: Locale = .autoupdatingCurrent

    static func text(_ value: String.LocalizationValue) -> String {
        String(localized: value, table: nil, bundle: bundle, locale: locale)
    }

    // MARK: - Plurals (plural variations in the String Catalog)

    static func minutes(_ count: Int) -> String { text("\(count) minutes") }
    static func days(_ count: Int) -> String { text("\(count) days") }
    static func lessons(_ count: Int) -> String { text("\(count) lessons") }
    static func bells(_ count: Int) -> String { text("\(count) bells") }
    static func holidayPeriods(_ count: Int) -> String { text("\(count) holiday periods") }
    static func singleHolidays(_ count: Int) -> String { text("\(count) public holidays") }
    static func presets(_ count: Int) -> String { text("\(count) bell presets") }
    static func schoolDays(_ count: Int) -> String { text("\(count) school days") }
    static func subjects(_ count: Int) -> String { text("\(count) subjects") }
    static func changes(_ count: Int) -> String { text("\(count) changes") }

    /// The caption under the number of days in the ring, without the number: "день / дня / дней", "day / days".
    /// Taken from the plural string "%lld days" (the catalog requires the number inside a plural variant).
    static func dayUnit(_ count: Int) -> String {
        let full = days(count)
        let number = "\(count)"
        guard full.hasPrefix(number) else { return full }
        return String(full.dropFirst(number.count)).trimmingCharacters(in: .whitespaces)
    }

    /// Locale for weekdays and months: the interface language (bundle localization)
    /// and the system region. Time is formatted with `Locale.autoupdatingCurrent` (12/24 h).
    static var dateLocale: Locale {
        let current = Locale.autoupdatingCurrent
        guard let language = bundle.preferredLocalizations.first, language != "Base" else { return current }
        if current.language.languageCode?.identifier == language { return current }
        if let region = current.region?.identifier {
            return Locale(identifier: "\(language)_\(region)")
        }
        return Locale(identifier: language)
    }
}
