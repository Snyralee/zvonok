import XCTest

/// Shared data and helpers for the tests.
enum Fixtures {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow")!
        calendar.locale = Locale(identifier: "ru_RU")
        calendar.firstWeekday = 2
        return calendar
    }()

    /// `"2026-12-07 09:50"` or `"2026-12-07 10:29:01"` in the test calendar's time zone.
    static func date(_ text: String) -> Date {
        let parts = text.split(separator: " ")
        let day = LocalDay(string: String(parts[0]))!
        let time = parts[1].split(separator: ":").map { Int($0)! }
        var components = DateComponents()
        components.year = day.year
        components.month = day.month
        components.day = day.day
        components.hour = time[0]
        components.minute = time[1]
        components.second = time.count > 2 ? time[2] : 0
        return calendar.date(from: components)!
    }

    static func day(_ text: String) -> LocalDay { LocalDay(string: text)! }

    static let bellsJSON = """
    {
      "type": "bells",
      "version": 1,
      "title": "Школа 57, 1 смена",
      "bells": [
        { "n": 0, "start": "08:10", "end": "08:50" },
        { "n": 1, "start": "09:00", "end": "09:40" },
        { "n": 2, "start": "09:50", "end": "10:30" },
        { "n": 3, "start": "10:50", "end": "11:30" },
        { "n": 4, "start": "11:40", "end": "12:20" },
        { "n": 5, "start": "12:30", "end": "13:10" },
        { "n": 6, "start": "13:20", "end": "14:00" },
        { "n": 7, "start": "14:10", "end": "14:50" }
      ],
      "weekdayOverrides": {
        "sat": [
          { "n": 1, "start": "09:00", "end": "09:35" },
          { "n": 2, "start": "09:45", "end": "10:20" }
        ]
      },
      "presets": {
        "Сокращённый": [
          { "n": 0, "start": "08:10", "end": "08:40" },
          { "n": 1, "start": "09:00", "end": "09:30" },
          { "n": 2, "start": "09:40", "end": "10:10" },
          { "n": 3, "start": "10:20", "end": "10:50" },
          { "n": 4, "start": "11:00", "end": "11:30" },
          { "n": 5, "start": "11:40", "end": "12:10" },
          { "n": 6, "start": "12:20", "end": "12:50" },
          { "n": 7, "start": "13:00", "end": "13:30" }
        ]
      },
      "schoolYear": { "start": "2026-09-01", "end": "2027-05-26" },
      "holidays": [
        { "from": "2026-12-29", "to": "2027-01-11", "title": "Зимние каникулы" },
        { "date": "2027-02-23", "title": "День защитника Отечества" }
      ]
    }
    """

    /// Week: Mon with a zero period and a "gap" at lesson 5, Tue with `null`, Wed a day off,
    /// Sat with its own grid (`weekdayOverrides`), Sun not in the file.
    static func lessonsJSON(changes: String = "[]") -> String {
        """
        {
          "type": "lessons",
          "version": 1,
          "title": "10Б",
          "subjects": {
            "phys": { "name": "Физика", "short": "Ф", "symbol": "atom" },
            "alg": { "name": "Алгебра", "short": "А" },
            "eng": { "name": "Английский", "short": "En", "room": "194/260" },
            "pe": { "name": "Физ-ра", "room": "спортзал" }
          },
          "week": {
            "mon": [
              { "n": 0, "subject": "Разговоры о важном", "room": "105" },
              { "n": 1, "subject": "Русский", "room": "105" },
              { "n": 2, "subject": "Литература", "room": "105" },
              { "n": 3, "subject": "phys", "room": "312" },
              { "n": 4, "subject": "alg", "room": "214", "note": "контрольная" },
              { "n": 6, "subject": "eng" }
            ],
            "tue": [ "alg", "alg", "phys", null, "pe" ],
            "wed": [],
            "thu": [ "phys", "alg" ],
            "fri": [ "alg", "phys", "eng" ],
            "sat": [ "pe", "alg" ]
          },
          "changes": \(changes)
        }
        """
    }

    static var bells: BellSchedule {
        let result = ScheduleImporter.analyze(Data(bellsJSON.utf8), currentBells: nil, currentLessons: nil, symbolExists: { _ in true })
        guard case let .bells(bells)? = result.file, result.errors.isEmpty else {
            fatalError("fixture bells invalid: \(result.errors.map(\.text))")
        }
        return bells
    }

    static func lessons(changes: String = "[]", file: StaticString = #filePath, line: UInt = #line) -> LessonSchedule {
        let result = ScheduleImporter.analyze(Data(lessonsJSON(changes: changes).utf8), currentBells: bells, currentLessons: nil, symbolExists: { _ in true })
        XCTAssertEqual(result.errors.map(\.text), [], file: file, line: line)
        guard case let .lessons(lessons)? = result.file else {
            fatalError("fixture lessons invalid")
        }
        return lessons
    }

    static func engine(changes: String = "[]") -> ScheduleEngine {
        ScheduleEngine(bells: bells, lessons: lessons(changes: changes), calendar: calendar)
    }

    static func analyze(_ json: String, bells: BellSchedule? = Fixtures.bells, lessons: LessonSchedule? = nil) -> ImportResult {
        ScheduleImporter.analyze(Data(json.utf8), currentBells: bells, currentLessons: lessons, symbolExists: { _ in true })
    }

    // MARK: - Examples from Examples/

    static func exampleData(_ name: String) throws -> Data {
        let bundle = Bundle(for: BundleToken.self)
        let url = try XCTUnwrap(bundle.url(forResource: name, withExtension: "json"), "\(name).json is not in the test bundle")
        return try Data(contentsOf: url)
    }
}

final class BundleToken {}

/// Switches the `L10n` string language to `ru`/`en` from the test bundle.
enum TestLanguage {
    static func use(_ code: String, file: StaticString = #filePath, line: UInt = #line) {
        let base = Bundle(for: BundleToken.self)
        guard let path = base.path(forResource: code, ofType: "lproj"), let bundle = Bundle(path: path) else {
            XCTFail("\(code).lproj not found in the test bundle", file: file, line: line)
            return
        }
        L10n.bundle = bundle
        L10n.locale = Locale(identifier: code)
    }

    static func reset() {
        L10n.bundle = .main
        L10n.locale = .autoupdatingCurrent
    }
}
