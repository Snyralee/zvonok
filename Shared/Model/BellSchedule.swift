import Foundation

/// One bell: lesson `n` (0 — zero period) from `start` to `end`.
struct Bell: Hashable, Codable {
    var n: Int
    var start: ClockTime
    var end: ClockTime
}

/// A holiday period or a single holiday (`bells.json → holidays`).
struct Holiday: Hashable, Codable {
    var title: String
    var from: LocalDay
    var to: LocalDay
    /// Written in the file as `date` (a single date), not `from`/`to`.
    var isSingleDate: Bool

    init(title: String, date: LocalDay) {
        self.title = title
        self.from = date
        self.to = date
        self.isSingleDate = true
    }

    init(title: String, from: LocalDay, to: LocalDay) {
        self.title = title
        self.from = from
        self.to = to
        self.isSingleDate = false
    }

    func contains(_ day: LocalDay) -> Bool { from <= day && day <= to }

    /// Length in days, inclusive.
    var length: Int { from.days(to: to) + 1 }
}

struct SchoolYear: Hashable, Codable {
    var start: LocalDay
    var end: LocalDay
}

/// `bells.json` — bell schedule and school calendar (spec §3.1).
struct BellSchedule: Hashable {
    static let fileType = "bells"
    static let currentVersion = 1

    var title: String?
    var bells: [Bell]
    var weekdayOverrides: [Weekday: [Bell]] = [:]
    var presets: [String: [Bell]] = [:]
    var schoolYear: SchoolYear?
    var holidays: [Holiday] = []

    /// Preset names in display order.
    var presetNames: [String] {
        presets.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Bells for a weekday, without changes.
    func grid(for weekday: Weekday) -> [Bell] {
        weekdayOverrides[weekday] ?? bells
    }
}

extension BellSchedule {
    var jsonValue: JSONValue {
        var root = JSONObjectBuilder()
        root.set("type", Self.fileType)
        root.set("version", Self.currentVersion)
        root.set("title", title)
        root.set("bells", Self.encode(bells))
        if !weekdayOverrides.isEmpty {
            let pairs = Weekday.allCases.compactMap { (day: Weekday) -> (String, JSONValue)? in
                weekdayOverrides[day].map { (day.rawValue, Self.encode($0)) }
            }
            root.set("weekdayOverrides", .object(pairs))
        }
        if !presets.isEmpty {
            root.set("presets", .object(presetNames.map { ($0, Self.encode(presets[$0] ?? [])) }))
        }
        if let schoolYear {
            root.set("schoolYear", .object([
                ("start", .string(schoolYear.start.description)),
                ("end", .string(schoolYear.end.description)),
            ]))
        }
        if !holidays.isEmpty {
            root.set("holidays", .array(holidays.map { (holiday: Holiday) -> JSONValue in
                var item = JSONObjectBuilder()
                if holiday.isSingleDate {
                    item.set("date", holiday.from.description)
                } else {
                    item.set("from", holiday.from.description)
                    item.set("to", holiday.to.description)
                }
                item.set("title", holiday.title)
                return item.value
            }))
        }
        return root.value
    }

    static func encode(_ bells: [Bell]) -> JSONValue {
        .array(bells.map { (bell: Bell) -> JSONValue in
            .object([
                ("n", .int(bell.n)),
                ("start", .string(bell.start.description)),
                ("end", .string(bell.end.description)),
            ])
        })
    }
}
