import XCTest

/// Spec §9: import, broken JSON with clear messages (RU/EN), the short form, round trip.
final class ImportTests: XCTestCase {
    override func tearDown() {
        TestLanguage.reset()
        super.tearDown()
    }

    private func onlyIssue(_ result: ImportResult, file: StaticString = #filePath, line: UInt = #line) -> ImportIssue? {
        XCTAssertEqual(result.issues.count, 1, result.issues.map(\.text).joined(separator: "\n"), file: file, line: line)
        return result.issues.first
    }

    // MARK: - Examples

    func testAllExamplesImportWithoutErrorsOrWarnings() throws {
        for language in ["ru", "en"] {
            let bellsResult = ScheduleImporter.analyze(try Fixtures.exampleData("bells.example.\(language)"), currentBells: nil, currentLessons: nil)
            XCTAssertEqual(bellsResult.issues.map(\.text), [], "bells.example.\(language)")
            guard case let .bells(bells)? = bellsResult.file else { return XCTFail("bells.example.\(language) is not bells") }
            XCTAssertNotNil(bells.bells.first { $0.n == 0 }, "в примере есть нулевой урок")

            let lessonsResult = ScheduleImporter.analyze(try Fixtures.exampleData("lessons.example.\(language)"), currentBells: bells, currentLessons: nil)
            XCTAssertEqual(lessonsResult.issues.map(\.text), [], "lessons.example.\(language)")
            guard case let .lessons(lessons)? = lessonsResult.file else { return XCTFail("lessons.example.\(language) is not lessons") }
            XCTAssertFalse(lessons.changes.isEmpty, "в примере есть замены")

            // Importing bells with lessons already loaded also gives no warnings.
            let again = ScheduleImporter.analyze(try Fixtures.exampleData("bells.example.\(language)"), currentBells: bells, currentLessons: lessons)
            XCTAssertEqual(again.issues.map(\.text), [])
        }
    }

    func testTypeIsDetectedByContentNotFileName() throws {
        let result = ScheduleImporter.analyze(try Fixtures.exampleData("lessons.example.ru"), currentBells: nil, currentLessons: nil)
        guard case .lessons? = result.file else { return XCTFail("expected lessons") }
        // Without bells — one warning, the import is allowed.
        XCTAssertTrue(result.canImport)
        XCTAssertEqual(result.warnings.map(\.kind), [.bellsNotImported])
    }

    func testSummary() throws {
        TestLanguage.use("ru")
        let bells = ScheduleImporter.analyze(try Fixtures.exampleData("bells.example.ru"), currentBells: nil, currentLessons: nil)
        XCTAssertEqual(ScheduleImporter.summary(of: try XCTUnwrap(bells.file)), [
            "8 звонков", "2 периода каникул", "1 праздник", "1 пресет",
        ])
        TestLanguage.use("en")
        XCTAssertEqual(ScheduleImporter.summary(of: try XCTUnwrap(bells.file)), [
            "8 bells", "2 holiday periods", "1 public holiday", "1 bell preset",
        ])
    }

    // MARK: - Broken files

    func testOverlappingBells() {
        let json = Fixtures.bellsJSON.replacingOccurrences(
            of: #"{ "n": 2, "start": "09:50", "end": "10:30" }"#,
            with: #"{ "n": 2, "start": "09:50", "end": "10:30" }, { "n": 3, "start": "10:00", "end": "10:40" }"#
        ).replacingOccurrences(of: #"{ "n": 3, "start": "10:50""#, with: #"{ "n": 4, "start": "10:50""#)
            .replacingOccurrences(of: #"{ "n": 4, "start": "11:40""#, with: #"{ "n": 5, "start": "11:40""#)
            .replacingOccurrences(of: #"{ "n": 5, "start": "12:30""#, with: #"{ "n": 6, "start": "12:30""#)
            .replacingOccurrences(of: #"{ "n": 6, "start": "13:20""#, with: #"{ "n": 7, "start": "13:20""#)
            .replacingOccurrences(of: #"{ "n": 7, "start": "14:10""#, with: #"{ "n": 8, "start": "14:10""#)
        let result = Fixtures.analyze(json)
        XCTAssertFalse(result.canImport)
        let issue = onlyIssue(result)
        XCTAssertEqual(issue?.path, "bells[3]")
        XCTAssertEqual(issue?.kind, .bellOverlap(start: "10:00", previousEnd: "10:30"))

        TestLanguage.use("ru")
        XCTAssertEqual(issue?.text, "bells[3]: время начала 10:00 раньше конца предыдущего урока 10:30")
        TestLanguage.use("en")
        XCTAssertEqual(issue?.text, "bells[3]: Start time 10:00 is earlier than the end of the previous lesson 10:30")
    }

    func testOverlapExampleFromSpec() {
        // Spec §3.3: `bells[2]: время начала 09:50 раньше конца предыдущего урока 10:00`.
        let json = #"""
        { "type": "bells", "version": 1, "bells": [
          { "n": 1, "start": "09:00", "end": "09:40" },
          { "n": 2, "start": "09:20", "end": "10:00" },
          { "n": 3, "start": "09:50", "end": "10:30" }
        ] }
        """#
        let result = Fixtures.analyze(json)
        TestLanguage.use("ru")
        XCTAssertTrue(result.errors.map(\.text).contains("bells[2]: время начала 09:50 раньше конца предыдущего урока 10:00"),
                      result.errors.map(\.text).joined(separator: "\n"))
    }

    func testBadTimeFormat() {
        let json = Fixtures.bellsJSON.replacingOccurrences(of: #""end": "08:50""#, with: #""end": "08:5""#)
        let issue = onlyIssue(Fixtures.analyze(json))
        XCTAssertEqual(issue?.path, "bells[0].end")
        XCTAssertEqual(issue?.kind, .invalidTime("08:5"))
        XCTAssertEqual(issue?.severity, .error)
        TestLanguage.use("ru")
        XCTAssertEqual(issue?.text, "bells[0].end: неверный формат времени «08:5»: нужно ЧЧ:ММ, например 08:50")
    }

    func testUnknownSubjectKey() {
        let json = Fixtures.lessonsJSON().replacingOccurrences(
            of: #""tue": [ "alg", "alg", "phys", null, "pe" ]"#,
            with: #""tue": [ "alg", "alg", "phys", "phys2", "pe" ]"#
        )
        let result = Fixtures.analyze(json)
        let issue = onlyIssue(result)
        XCTAssertEqual(issue?.path, "week.tue[3]")
        XCTAssertEqual(issue?.kind, .unknownSubject("phys2"))
        XCTAssertEqual(issue?.severity, .warning)
        TestLanguage.use("ru")
        XCTAssertEqual(issue?.text.hasPrefix("week.tue[3]: предмет «phys2» не найден в subjects"), true, issue?.text ?? "")
    }

    func testPlainSubjectNamesAreNotKeys() {
        // "Русский", "Physics", "Классный час" are names, not keys.
        let json = Fixtures.lessonsJSON().replacingOccurrences(
            of: #""thu": [ "phys", "alg" ]"#,
            with: #""thu": [ "Physics", "Русский", "Art & Design" ]"#
        )
        XCTAssertEqual(Fixtures.analyze(json).issues.map(\.text), [])
    }

    func testWrongAndMissingType() {
        let wrong = onlyIssue(Fixtures.analyze(#"{ "type": "schedule", "version": 1 }"#))
        XCTAssertEqual(wrong?.kind, .unknownType("schedule"))
        XCTAssertEqual(wrong?.path, "type")
        TestLanguage.use("ru")
        XCTAssertEqual(wrong?.text, "type: неизвестный тип файла «schedule»: должно быть «bells» или «lessons»")

        let missing = onlyIssue(Fixtures.analyze(#"{ "version": 1, "bells": [] }"#))
        XCTAssertEqual(missing?.kind, .missingType)
        XCTAssertFalse(Fixtures.analyze(#"{ "version": 1 }"#).canImport)
    }

    func testInvalidJSONShowsLineAndColumn() {
        let result = Fixtures.analyze("{\n  \"type\": \"bells\",\n  \"version\": 1,\n}")
        let issue = onlyIssue(result)
        XCTAssertEqual(issue?.kind, .invalidJSON(line: 4, column: 1, reason: .unexpectedCharacter("}")))
        TestLanguage.use("ru")
        XCTAssertEqual(issue?.text, "Невалидный JSON, строка 4, столбец 1: неожиданный символ «}»")
        XCTAssertFalse(result.canImport)
    }

    func testDuplicateChangeDate() {
        let result = Fixtures.analyze(Fixtures.lessonsJSON(changes: #"""
        [ { "date": "2026-12-14", "cancelDay": true }, { "date": "2026-12-14", "bellsPreset": "Сокращённый" } ]
        """#))
        let issue = onlyIssue(result)
        XCTAssertEqual(issue?.path, "changes[1].date")
        XCTAssertEqual(issue?.kind, .duplicateChangeDate("2026-12-14"))
        TestLanguage.use("ru")
        XCTAssertEqual(issue?.text, "changes[1].date: на дату 2026-12-14 уже есть замена: на одну дату — одна запись")
    }

    func testUnknownBellsPreset() {
        let issue = onlyIssue(Fixtures.analyze(Fixtures.lessonsJSON(changes: #"[ { "date": "2026-12-15", "bellsPreset": "Праздничный" } ]"#)))
        XCTAssertEqual(issue?.path, "changes[0].bellsPreset")
        XCTAssertEqual(issue?.kind, .unknownPreset("Праздничный"))
        XCTAssertEqual(issue?.severity, .error)
    }

    func testReplaceForLessonMissingThatDay() {
        // 2026-12-16 is a Wednesday, no lessons.
        let issue = onlyIssue(Fixtures.analyze(Fixtures.lessonsJSON(changes: #"""
        [ { "date": "2026-12-16", "lessons": [ { "n": 2, "action": "replace", "subject": "Химия" } ] } ]
        """#)))
        XCTAssertEqual(issue?.path, "changes[0].lessons[0]")
        XCTAssertEqual(issue?.kind, .lessonNotInDay(2))
        TestLanguage.use("ru")
        XCTAssertEqual(issue?.text, "changes[0].lessons[0]: в основном расписании этого дня нет урока 2")
    }

    func testAddWithoutBellNeedsTime() {
        let issue = onlyIssue(Fixtures.analyze(Fixtures.lessonsJSON(changes: #"""
        [ { "date": "2026-12-14", "lessons": [ { "n": 9, "action": "add", "subject": "Классный час" } ] } ]
        """#)))
        XCTAssertEqual(issue?.kind, .addNeedsTime(9))
    }

    func testAddedLessonMustNotOverlap() {
        let issue = onlyIssue(Fixtures.analyze(Fixtures.lessonsJSON(changes: #"""
        [ { "date": "2026-12-14", "lessons": [ { "n": 9, "action": "add", "subject": "Кружок", "start": "09:10", "end": "09:30" } ] } ]
        """#)))
        XCTAssertEqual(issue?.path, "changes[0].lessons[0]")
        XCTAssertEqual(issue?.kind, .addOverlaps(n: 9, other: 1))
    }

    func testNoteInChangesIsIgnoredWithWarning() {
        let result = Fixtures.analyze(Fixtures.lessonsJSON(changes: #"[ { "date": "2026-12-18", "cancelDay": true, "note": "болезнь" } ]"#))
        let issue = onlyIssue(result)
        XCTAssertEqual(issue?.severity, .warning)
        XCTAssertTrue(result.canImport)
        TestLanguage.use("ru")
        XCTAssertEqual(issue?.text, "changes[0].note: поле note в changes не используется")
        guard case let .lessons(lessons)? = result.file else { return XCTFail() }
        XCTAssertFalse(JSONWriter.write(lessons.jsonValue).contains("болезнь"), "причины замен не хранятся")
    }

    func testLessonWithoutBellAndUnknownSymbolAreWarnings() {
        let json = Fixtures.lessonsJSON()
            .replacingOccurrences(of: #""thu": [ "phys", "alg" ]"#, with: #""thu": [ "phys", { "n": 12, "subject": "alg" } ]"#)
            .replacingOccurrences(of: #""symbol": "atom""#, with: #""symbol": "not.a.symbol""#)
        let result = ScheduleImporter.analyze(Data(json.utf8), currentBells: Fixtures.bells, currentLessons: nil, symbolExists: { $0 == "atom" })
        XCTAssertTrue(result.canImport)
        XCTAssertEqual(Set(result.warnings.map(\.kind)), [.lessonWithoutBell(12), .unknownSymbol("not.a.symbol")])
        XCTAssertEqual(result.warnings.first { $0.kind == .lessonWithoutBell(12) }?.path, "week.thu[1]")
    }

    func testBellsImportWarnsAboutCurrentLessons() {
        let lessons = Fixtures.lessons(changes: #"[ { "date": "2026-12-15", "bellsPreset": "Сокращённый" } ]"#)
        let bellsWithoutPreset = #"{ "type": "bells", "version": 1, "bells": [ { "n": 1, "start": "09:00", "end": "09:40" } ] }"#
        let result = ScheduleImporter.analyze(Data(bellsWithoutPreset.utf8), currentBells: nil, currentLessons: lessons)
        XCTAssertTrue(result.canImport)
        XCTAssertTrue(result.warnings.contains { $0.path == "lessons.json → changes[0].bellsPreset" })
    }

    // MARK: - Short form

    func testShorthandStringsAndNull() throws {
        let lessons = Fixtures.lessons()
        let tuesday = LessonSchedule.numberItems(lessons.items(for: .tue))
        XCTAssertEqual(tuesday.map { $0.lesson?.n }, [1, 2, 3, nil, 5])
        XCTAssertEqual(tuesday.map { $0.lesson?.subject }, ["alg", "alg", "phys", nil, "pe"])

        // The short form is kept on export.
        let text = JSONWriter.write(lessons.jsonValue)
        XCTAssertTrue(text.contains(#""tue": [ "alg", "alg", "phys", null, "pe" ]"#), text)
    }

    func testNumberingContinuesAfterExplicitNumber() {
        let json = Fixtures.lessonsJSON().replacingOccurrences(
            of: #""thu": [ "phys", "alg" ]"#,
            with: #""thu": [ { "n": 0, "subject": "Кружок" }, "phys", { "n": 4, "subject": "alg" }, "eng" ]"#
        )
        let result = Fixtures.analyze(json)
        guard case let .lessons(lessons)? = result.file else { return XCTFail() }
        XCTAssertEqual(LessonSchedule.numberItems(lessons.items(for: .thu)).compactMap { $0.lesson?.n }, [0, 1, 4, 5])
    }

    // MARK: - Round trip (editor: save → export → import)

    func testRoundTripWithoutLoss() throws {
        for name in ["bells.example.ru", "bells.example.en", "lessons.example.ru", "lessons.example.en"] {
            let first = ScheduleImporter.analyze(try Fixtures.exampleData(name), currentBells: nil, currentLessons: nil)
            let file = try XCTUnwrap(first.file, name)
            let exported = export(file)
            let second = ScheduleImporter.analyze(Data(exported.utf8), currentBells: nil, currentLessons: nil)
            XCTAssertEqual(second.errors.map(\.text), [], name)
            XCTAssertEqual(second.file, file, name)
            XCTAssertEqual(export(try XCTUnwrap(second.file)), exported, name)
        }
    }

    func testExportLooksLikeTheSpec() throws {
        let file = try XCTUnwrap(Fixtures.analyze(Fixtures.bellsJSON).file)
        let text = export(file)
        XCTAssertTrue(text.hasPrefix("{\n  \"type\": \"bells\",\n  \"version\": 1,"), text)
        XCTAssertTrue(text.contains(#"    { "n": 0, "start": "08:10", "end": "08:50" },"#), text)
        XCTAssertTrue(text.contains("Зимние каникулы"), "кириллица не экранируется")
    }

    private func export(_ file: ImportedFile) -> String {
        switch file {
        case let .bells(bells): return JSONWriter.write(bells.jsonValue)
        case let .lessons(lessons): return JSONWriter.write(lessons.jsonValue)
        }
    }
}
