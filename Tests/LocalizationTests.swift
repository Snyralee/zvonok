import XCTest

/// Spec §9, "Languages": plural forms, 12/24 h, a schedule in any language.
final class LocalizationTests: XCTestCase {
    override func tearDown() {
        TestLanguage.reset()
        super.tearDown()
    }

    func testRussianPlurals() {
        TestLanguage.use("ru")
        XCTAssertEqual(L10n.minutes(1), "1 минута")
        XCTAssertEqual(L10n.minutes(2), "2 минуты")
        XCTAssertEqual(L10n.minutes(5), "5 минут")
        XCTAssertEqual(L10n.minutes(11), "11 минут")
        XCTAssertEqual(L10n.minutes(21), "21 минута")
        XCTAssertEqual(L10n.minutes(22), "22 минуты")
        XCTAssertEqual(L10n.days(1), "1 день")
        XCTAssertEqual(L10n.days(3), "3 дня")
        XCTAssertEqual(L10n.days(5), "5 дней")
        XCTAssertEqual(L10n.lessons(1), "1 урок")
        XCTAssertEqual(L10n.lessons(3), "3 урока")
        XCTAssertEqual(L10n.lessons(6), "6 уроков")
    }

    func testEnglishPlurals() {
        TestLanguage.use("en")
        XCTAssertEqual(L10n.minutes(1), "1 minute")
        XCTAssertEqual(L10n.minutes(5), "5 minutes")
        XCTAssertEqual(L10n.days(1), "1 day")
        XCTAssertEqual(L10n.lessons(31), "31 lessons")
    }

    func testTimeFormat12And24Hours() {
        let time = ClockTime(string: "14:55")!
        let twelve = time.formatted(locale: Locale(identifier: "en_US"), calendar: Fixtures.calendar)
        XCTAssertTrue(twelve.contains("2:55"), twelve)
        XCTAssertTrue(twelve.contains("PM"), twelve)

        XCTAssertEqual(time.formatted(locale: Locale(identifier: "ru_RU"), calendar: Fixtures.calendar), "14:55")
        XCTAssertEqual(time.formatted(locale: Locale(identifier: "en_GB"), calendar: Fixtures.calendar), "14:55")

        // JSON is always 24 h.
        XCTAssertEqual(time.description, "14:55")
    }

    func testClockTimeParsing() {
        XCTAssertEqual(ClockTime(string: "08:50")?.minutes, 530)
        XCTAssertEqual(ClockTime(string: "8:50")?.minutes, 530)
        XCTAssertNil(ClockTime(string: "08:5"))
        XCTAssertNil(ClockTime(string: "24:00"))
        XCTAssertNil(ClockTime(string: "12:60"))
        XCTAssertNil(ClockTime(string: "ab:cd"))
        XCTAssertNil(LocalDay(string: "2026-02-30"))
        XCTAssertEqual(LocalDay(string: "2028-02-29")?.description, "2028-02-29")
    }

    private let unicodeJSON = #"""
    {
      "type": "lessons",
      "version": 1,
      "title": "班级 10Б · الصف",
      "subjects": {
        "数学": { "name": "数学", "room": "三楼" },
        "math_ar": { "name": "الرياضيات", "teacher": "أحمد" },
        "chem": { "name": "🧪 Химия" },
        "lab": { "name": "👩‍🔬 Lab" },
        "flag": { "name": "🇯🇵 日本語" },
        "accent": { "name": "Éducation" }
      },
      "week": {
        "mon": [ "数学", "math_ar", "chem", "lab", "flag", "accent" ],
        "tue": [ { "subject": "עברית", "note": "שיעורי בית 📚", "room": "ב׳ 12" } ]
      },
      "changes": [
        { "date": "2026-12-14", "lessons": [ { "n": 1, "action": "replace", "subject": "Русский язык 🇷🇺" } ] }
      ]
    }
    """#

    func testAnyLanguageIsPreservedAndShortTakesFirstGrapheme() throws {
        let result = Fixtures.analyze(unicodeJSON)
        XCTAssertEqual(result.issues.map(\.text), [])
        guard case let .lessons(lessons)? = result.file else { return XCTFail() }

        XCTAssertEqual(lessons.title, "班级 10Б · الصف")
        XCTAssertEqual(lessons.subjects["数学"]?.room, "三楼")
        XCTAssertEqual(lessons.subjects["math_ar"]?.name, "الرياضيات")
        XCTAssertEqual(lessons.subjects["数学"]?.displayShort, "数")
        XCTAssertEqual(lessons.subjects["math_ar"]?.displayShort, "ا")
        XCTAssertEqual(lessons.subjects["chem"]?.displayShort, "🧪")
        XCTAssertEqual(lessons.subjects["lab"]?.displayShort, "👩‍🔬")
        XCTAssertEqual(lessons.subjects["flag"]?.displayShort, "🇯🇵")
        XCTAssertEqual(lessons.subjects["accent"]?.displayShort, "É")

        let engine = ScheduleEngine(bells: Fixtures.bells, lessons: lessons, calendar: Fixtures.calendar)
        let monday = engine.day(Fixtures.day("2026-12-14"))
        XCTAssertEqual(monday.lessons.first?.title, "Русский язык 🇷🇺")
        XCTAssertEqual(monday.lessons.first?.originalTitle, "数学")
        let tuesday = engine.day(Fixtures.day("2026-12-15"))
        XCTAssertEqual(tuesday.lessons.first?.note, "שיעורי בית 📚")
        XCTAssertEqual(tuesday.lessons.first?.room, "ב׳ 12")
    }

    func testUnicodeExportImportGivesSameJSON() throws {
        let first = Fixtures.analyze(unicodeJSON)
        guard case let .lessons(lessons)? = first.file else { return XCTFail() }
        let exported = JSONWriter.write(lessons.jsonValue)
        XCTAssertTrue(exported.contains("👩‍🔬 Lab"), "эмодзи пишутся как есть, без \\u")
        XCTAssertTrue(exported.contains("الرياضيات"))

        let second = Fixtures.analyze(exported)
        guard case let .lessons(again)? = second.file else { return XCTFail() }
        XCTAssertEqual(again, lessons)
        XCTAssertEqual(JSONWriter.write(again.jsonValue), exported)
    }

    func testJSONEscapesAreDecoded() throws {
        let value = try JSONParser.parse(#"{ "a": "Физика 🧪", "b": "line\nnext \"q\"" }"#)
        XCTAssertEqual(value["a"], .string("Физика 🧪"))
        XCTAssertEqual(value["b"], .string("line\nnext \"q\""))
        XCTAssertEqual(try JSONParser.parse(JSONWriter.write(value)), value)
    }
}
