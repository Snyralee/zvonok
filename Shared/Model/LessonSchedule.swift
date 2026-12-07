import Foundation

/// A subject from the `subjects` dictionary.
struct Subject: Hashable, Codable {
    var name: String
    var short: String?
    var symbol: String?
    var room: String?
    var teacher: String?

    /// Tile label: `short` or the first grapheme cluster of the name (spec §10.1).
    var displayShort: String {
        if let short, !short.isEmpty { return short }
        return name.first.map(String.init) ?? ""
    }
}

/// A lesson in the regular weekly timetable.
struct WeekLesson: Hashable, Codable {
    /// Lesson number (already computed if the file had none).
    var n: Int
    /// `n` was written explicitly in the file.
    var hasExplicitNumber: Bool
    /// A key from `subjects` or just a name.
    var subject: String
    var room: String?
    var teacher: String?
    var note: String?
}

/// A day item: a lesson or a free period (`null`).
enum WeekItem: Hashable, Codable {
    case lesson(WeekLesson)
    case window

    var lesson: WeekLesson? {
        if case let .lesson(lesson) = self { return lesson }
        return nil
    }
}

/// A lesson edit in a one-day change (spec §3.2.1).
struct LessonEdit: Hashable, Codable {
    enum Action: String, Codable, CaseIterable {
        case replace, room, cancel, add
    }

    var action: Action
    var n: Int
    var subject: String?
    var room: String?
    var teacher: String?
    var start: ClockTime?
    var end: ClockTime?
}

/// A one-day change for a single date.
struct DayChange: Hashable, Codable {
    var date: LocalDay
    var cancelDay: Bool = false
    var bellsPreset: String?
    var bells: [Bell]?
    var lessons: [LessonEdit] = []

    /// Whether the entry has anything besides the date.
    var isEmpty: Bool {
        !cancelDay && bellsPreset == nil && bells == nil && lessons.isEmpty
    }
}

/// `lessons.json` — the subject timetable (spec §3.2).
struct LessonSchedule: Hashable {
    static let fileType = "lessons"
    static let currentVersion = 1

    var title: String?
    var subjects: [String: Subject] = [:]
    var week: [Weekday: [WeekItem]] = [:]
    var changes: [DayChange] = []

    func items(for weekday: Weekday) -> [WeekItem] {
        week[weekday] ?? []
    }

    func change(on day: LocalDay) -> DayChange? {
        changes.first { $0.date == day }
    }

    /// Subject by dictionary key; `nil` if there is no such key (so it is a name).
    func subject(for reference: String) -> Subject? {
        subjects[reference]
    }

    /// Name to display: the dictionary name or the string itself.
    func subjectName(for reference: String) -> String {
        subjects[reference]?.name ?? reference
    }

    /// Lesson numbers of the day in order (spec §3.2): an item without `n` gets the next number, `null` shifts the numbering.
    static func numberItems(_ items: [WeekItem]) -> [WeekItem] {
        var next = 1
        return items.map { (item: WeekItem) -> WeekItem in
            switch item {
            case .window:
                next += 1
                return .window
            case var .lesson(lesson):
                if !lesson.hasExplicitNumber {
                    lesson.n = next
                }
                next = lesson.n + 1
                return .lesson(lesson)
            }
        }
    }
}

extension LessonSchedule {
    var jsonValue: JSONValue {
        var root = JSONObjectBuilder()
        root.set("type", Self.fileType)
        root.set("version", Self.currentVersion)
        root.set("title", title)
        if !subjects.isEmpty {
            let keys = subjects.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            root.set("subjects", .object(keys.map { (key: String) -> (String, JSONValue) in
                let subject = subjects[key]!
                var item = JSONObjectBuilder()
                item.set("name", subject.name)
                item.set("short", subject.short)
                item.set("symbol", subject.symbol)
                item.set("room", subject.room)
                item.set("teacher", subject.teacher)
                return (key, item.value)
            }))
        }
        let days = Weekday.allCases.compactMap { (day: Weekday) -> (String, JSONValue)? in
            week[day].map { (day.rawValue, Self.encode($0)) }
        }
        root.set("week", .object(days))
        if !changes.isEmpty {
            root.set("changes", .array(changes.map(Self.encode)))
        }
        return root.value
    }

    static func encode(_ items: [WeekItem]) -> JSONValue {
        var next = 1
        return .array(numberItems(items).map { (item: WeekItem) -> JSONValue in
            switch item {
            case .window:
                next += 1
                return .null
            case let .lesson(lesson):
                // `n` is written if it was in the file or differs from the position.
                let needsNumber = lesson.hasExplicitNumber || lesson.n != next
                next = lesson.n + 1
                if !needsNumber, lesson.room == nil, lesson.teacher == nil, lesson.note == nil {
                    return .string(lesson.subject)
                }
                var object = JSONObjectBuilder()
                if needsNumber { object.set("n", lesson.n) }
                object.set("subject", lesson.subject)
                object.set("room", lesson.room)
                object.set("teacher", lesson.teacher)
                object.set("note", lesson.note)
                return object.value
            }
        })
    }

    static func encode(_ change: DayChange) -> JSONValue {
        var object = JSONObjectBuilder()
        object.set("date", change.date.description)
        if change.cancelDay {
            object.set("cancelDay", .bool(true))
        }
        object.set("bellsPreset", change.bellsPreset)
        if let bells = change.bells {
            object.set("bells", BellSchedule.encode(bells))
        }
        if !change.lessons.isEmpty {
            object.set("lessons", .array(change.lessons.map { (edit: LessonEdit) -> JSONValue in
                var item = JSONObjectBuilder()
                item.set("n", edit.n)
                item.set("action", edit.action.rawValue)
                item.set("subject", edit.subject)
                item.set("room", edit.room)
                item.set("teacher", edit.teacher)
                item.set("start", edit.start?.description)
                item.set("end", edit.end?.description)
                return item.value
            }))
        }
        return object.value
    }
}
