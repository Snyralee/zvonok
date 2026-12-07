import XCTest

/// The editor (spec §9): model edits, validation as on import and a lossless round trip
/// "save → export → import".
final class EditorTests: XCTestCase {
    private var directory: URL!
    private var store: ScheduleStore!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("zvonok-editor-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        store = ScheduleStore(baseURL: directory)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private let anySymbol: ScheduleImporter.SymbolCheck = { _ in true }

    // MARK: - Round-trip

    /// Save → export → import gives the same JSON and the same model.
    func testEditedScheduleRoundTripsThroughExportAndImport() throws {
        var bells = Fixtures.bells
        bells.title = "Школа 57 🏫"
        bells.presets["Короткий"] = BellGenerator(start: ClockTime(minutes: 9 * 60), lessonMinutes: 30, breakMinutes: 5, count: 6).make()
        bells.weekdayOverrides[.fri] = BellGridEditing.addingZero(bells.bells.filter { $0.n > 0 })
        bells.holidays.append(Holiday(title: "春节 · Весенние", from: Fixtures.day("2027-03-23"), to: Fixtures.day("2027-03-31")))
        bells.holidays.append(Holiday(title: "يوم", date: Fixtures.day("2027-03-08")))

        var lessons = Fixtures.lessons()
        lessons.title = "10Б"
        let chem = lessons.newSubjectKey(for: "Химия 🧪")
        lessons.subjects[chem] = Subject(name: "Химия 🧪", short: "Х", symbol: "flask", room: "301", teacher: "  ")
        // Mon: a free period at the end, a moved lesson, a new lesson; Tue → Thu as a copy.
        var monday = WeekDayEditing.appendingLesson(lessons.items(for: .mon), subject: chem)
        monday = WeekDayEditing.moved(monday, from: IndexSet(integer: 1), to: 3)
        monday = WeekDayEditing.appendingWindow(monday)
        lessons.week[.mon] = monday
        lessons.week[.thu] = lessons.items(for: .tue)
        lessons.week[.wed] = []

        var change = DayChange(date: Fixtures.day("2026-12-14"))
        change.apply(.replace(subject: chem, room: nil), toLesson: 3, added: false)
        change.apply(.room("214а"), toLesson: 2, added: false)
        change.apply(.cancel, toLesson: 6, added: false)
        change.addLesson(n: 8, subject: "Классный час", room: "105", start: ClockTime(string: "14:55"), end: ClockTime(string: "15:35"))
        change.setBellsChoice(.preset("Короткий"), presets: bells.presets, regularGrid: bells.grid(for: .mon))
        lessons.setChange(change)
        var shortened = DayChange(date: Fixtures.day("2026-12-15"))
        shortened.setBellsChoice(.custom, presets: bells.presets, regularGrid: bells.grid(for: .tue))
        lessons.setChange(shortened)
        lessons.setChange(DayChange(date: Fixtures.day("2026-12-18"), cancelDay: true))

        let savedBells = bells.normalizedForSaving()
        let savedLessons = lessons.normalizedForSaving()
        XCTAssertEqual(EditorValidation.issues(bells: savedBells, symbolExists: anySymbol).errorsOnly.map(\.text), [])
        XCTAssertEqual(EditorValidation.issues(lessons: savedLessons, bells: savedBells, symbolExists: anySymbol).errorsOnly.map(\.text), [])

        try store.save(savedBells, source: .editor)
        try store.save(savedLessons, source: .editor)
        XCTAssertNotNil(store.meta.lessons.editedAt)

        // Export returns the saved files as they are.
        let exportedBells = try XCTUnwrap(store.data(for: .bells))
        let exportedLessons = try XCTUnwrap(store.data(for: .lessons))

        let bellsImport = ScheduleImporter.analyze(exportedBells, currentBells: nil, currentLessons: nil, symbolExists: anySymbol)
        XCTAssertEqual(bellsImport.errors.map(\.text), [])
        guard case let .bells(importedBells)? = bellsImport.file else { return XCTFail("bells not imported") }

        let lessonsImport = ScheduleImporter.analyze(exportedLessons, currentBells: importedBells, currentLessons: nil, symbolExists: anySymbol)
        XCTAssertEqual(lessonsImport.errors.map(\.text), [])
        guard case let .lessons(importedLessons)? = lessonsImport.file else { return XCTFail("lessons not imported") }

        XCTAssertEqual(JSONWriter.write(importedBells.jsonValue), String(decoding: exportedBells, as: UTF8.self))
        XCTAssertEqual(JSONWriter.write(importedLessons.jsonValue), String(decoding: exportedLessons, as: UTF8.self))
        XCTAssertEqual(importedBells, savedBells)
        XCTAssertEqual(importedLessons, savedLessons)

        // Text in any language is unchanged, an empty teacher is not written.
        XCTAssertEqual(importedLessons.subjects[chem]?.name, "Химия 🧪")
        XCTAssertNil(importedLessons.subjects[chem]?.teacher)
        XCTAssertEqual(Array(importedBells.holidays.map(\.title).suffix(2)), ["春节 · Весенние", "يوم"])
    }

    /// An empty "create manually" template: the generator + subjects give valid files.
    func testScheduleFromScratchIsValid() throws {
        var bells = BellSchedule(title: nil, bells: [])
        XCTAssertTrue(EditorValidation.issues(bells: bells).hasErrors, "пустая сетка — ошибка")
        bells.bells = BellGenerator(start: ClockTime(minutes: 8 * 60 + 30), lessonMinutes: 45, breakMinutes: 10, count: 6, firstNumber: 1, longBreaks: [.init(after: 2, minutes: 20)]).make()
        XCTAssertEqual(bells.bells.map(\.start.description), ["08:30", "09:25", "10:30", "11:25", "12:20", "13:15"])
        XCTAssertFalse(EditorValidation.issues(bells: bells.normalizedForSaving(), symbolExists: anySymbol).hasErrors)

        var lessons = LessonSchedule()
        let math = lessons.newSubjectKey(for: "Математика")
        lessons.subjects[math] = Subject(name: "Математика")
        lessons.week[.mon] = WeekDayEditing.appendingLesson([], subject: math)
        let saved = lessons.normalizedForSaving()
        XCTAssertEqual(EditorValidation.issues(lessons: saved, bells: bells, symbolExists: anySymbol).map(\.text), [])
        XCTAssertEqual(JSONWriter.write(saved.jsonValue).contains(#""mon": [ "Математика" ]"#), true)
    }

    // MARK: - Validation as on import, with field paths

    func testValidationReportsFieldPaths() {
        var bells = Fixtures.bells
        bells.bells[2].start = ClockTime(string: "09:30")!
        let bellIssues = EditorValidation.issues(bells: bells.normalizedForSaving(), symbolExists: anySymbol)
        XCTAssertEqual(bellIssues.at("bells[2]").errorsOnly.count, 1)
        XCTAssertTrue(bellIssues.at("bells[3]").isEmpty)

        var lessons = Fixtures.lessons()
        var items = LessonSchedule.numberItems(lessons.items(for: .mon))
        if case var .lesson(lesson) = items[2] {
            lesson.n = 1
            lesson.hasExplicitNumber = true
            items[2] = .lesson(lesson)
        }
        lessons.week[.mon] = items
        lessons.subjects["phys"]?.name = "   "
        let issues = EditorValidation.issues(lessons: lessons.normalizedForSaving(), bells: Fixtures.bells, symbolExists: anySymbol)
        XCTAssertFalse(issues.at("week.mon").errorsOnly.isEmpty, "дубль номера урока")
        XCTAssertFalse(issues.at("subjects.phys").errorsOnly.isEmpty, "пустое название предмета")

        var change = DayChange(date: Fixtures.day("2026-12-14"))
        change.apply(.room("   "), toLesson: 3, added: false)
        lessons = Fixtures.lessons()
        lessons.setChange(change)
        let normalized = lessons.normalizedForSaving()
        let path = EditorValidation.changePath(for: change.date, in: normalized)
        XCTAssertEqual(path, "changes[0]")
        XCTAssertTrue(EditorValidation.issues(lessons: normalized, bells: Fixtures.bells, symbolExists: anySymbol).at("changes[0]").hasErrors)
    }

    // MARK: - Regular timetable

    func testMovingLessonsKeepsTimesInPlace() {
        let lessons = Fixtures.lessons()
        // Mon: 0 Разговоры, 1 Русский, 2 Литература, 3 phys, 4 alg, 6 eng.
        let moved = WeekDayEditing.moved(lessons.items(for: .mon), from: IndexSet(integer: 3), to: 1)
        let pairs = LessonSchedule.numberItems(moved).compactMap { $0.lesson }.map { "\($0.n):\($0.subject)" }
        XCTAssertEqual(pairs, ["0:Разговоры о важном", "1:phys", "2:Русский", "3:Литература", "4:alg", "6:eng"])
        XCTAssertEqual(lessons.items(for: .mon).count, moved.count)
    }

    func testWindowsAndImplicitNumbersEncodeCompactly() {
        var lessons = LessonSchedule()
        var day = WeekDayEditing.appendingLesson([], subject: "A")
        day = WeekDayEditing.appendingWindow(day)
        day = WeekDayEditing.appendingLesson(day, subject: "B")
        lessons.week[.tue] = day
        let json = JSONWriter.write(lessons.normalizedForSaving().jsonValue)
        XCTAssertTrue(json.contains(#""tue": [ "A", null, "B" ]"#), json)
    }

    // MARK: - Subjects

    func testDeletingSubjectKeepsItsNameInLessons() {
        var lessons = Fixtures.lessons(changes: #"[ { "date": "2026-12-14", "lessons": [ { "n": 4, "action": "replace", "subject": "phys" } ] } ]"#)
        XCTAssertEqual(lessons.usages(ofSubject: "phys"), [
            .week(.mon, n: 3), .week(.tue, n: 3), .week(.thu, n: 1), .week(.fri, n: 2),
            .change(Fixtures.day("2026-12-14"), n: 4),
        ])
        lessons.deleteSubject("phys")
        XCTAssertNil(lessons.subjects["phys"])
        XCTAssertTrue(lessons.usages(ofSubject: "phys").isEmpty)
        XCTAssertEqual(lessons.usages(ofSubject: "Физика").count, 5)
        XCTAssertEqual(lessons.newSubjectKey(for: "Физика"), "Физика")
        lessons.subjects["Физика"] = Subject(name: "Физика")
        XCTAssertEqual(lessons.newSubjectKey(for: "Физика"), "Физика 2")
    }

    // MARK: - Changes

    func testChangeCommandsAndRevert() {
        var change = DayChange(date: Fixtures.day("2026-12-14"))
        change.apply(.replace(subject: "alg", room: "301"), toLesson: 3, added: false)
        change.apply(.room("410"), toLesson: 3, added: false)
        XCTAssertEqual(change.lessons, [LessonEdit(action: .replace, n: 3, subject: "alg", room: "410")])

        change.addLesson(n: 8, subject: "Классный час", room: nil, start: ClockTime(string: "14:55"), end: ClockTime(string: "15:35"))
        change.apply(.room("105"), toLesson: 8, added: true)
        XCTAssertEqual(change.lessons.last?.room, "105")
        change.apply(.cancel, toLesson: 8, added: true)
        XCTAssertEqual(change.summary.added, 0, "отмена добавленного урока убирает его")

        change.apply(.cancel, toLesson: 6, added: false)
        XCTAssertEqual(change.summary.cancelled, 1)
        change.revert(lesson: 6, added: false)
        change.revert(lesson: 3, added: false)
        XCTAssertTrue(change.isEmpty)

        var lessons = Fixtures.lessons()
        lessons.setChange(change)
        XCTAssertTrue(lessons.changes.isEmpty, "пустая замена не хранится")
    }

    /// A change for tomorrow applies only to its date (the widget takes it from the same engine).
    func testChangeForTomorrowAppliesOnlyToThatDate() throws {
        var lessons = Fixtures.lessons()
        var change = DayChange(date: Fixtures.day("2026-12-08"))
        change.apply(.replace(subject: "eng", room: nil), toLesson: 1, added: false)
        lessons.setChange(change)
        try store.save(lessons.normalizedForSaving(), source: .editor)

        let engine = ScheduleEngine(bells: Fixtures.bells, lessons: try XCTUnwrap(store.loadLessons()), calendar: Fixtures.calendar)
        let first = try XCTUnwrap(engine.day(Fixtures.day("2026-12-08")).lessons.first)
        XCTAssertEqual(first.title, "Английский")
        XCTAssertEqual(first.change, .replaced)
        XCTAssertEqual(first.room, "194/260", "кабинет берётся из предмета")
        XCTAssertEqual(engine.day(Fixtures.day("2026-12-15")).lessons.first?.title, "Алгебра")
    }

    func testCancelDayDropsOtherFieldsOnSave() {
        var change = DayChange(date: Fixtures.day("2026-12-14"))
        change.apply(.cancel, toLesson: 3, added: false)
        change.bellsPreset = "Сокращённый"
        change.cancelDay = true
        XCTAssertEqual(change.normalizedForSaving(), DayChange(date: Fixtures.day("2026-12-14"), cancelDay: true))
    }

    func testPresetRenameAndDelete() {
        var lessons = Fixtures.lessons(changes: #"[ { "date": "2026-12-15", "bellsPreset": "Сокращённый" } ]"#)
        lessons.renamePresetReferences(from: "Сокращённый", to: "Короткий")
        XCTAssertEqual(lessons.changes.first?.bellsPreset, "Короткий")
        XCTAssertEqual(lessons.changesUsingPreset("Короткий"), [Fixtures.day("2026-12-15")])
        let grid = Fixtures.bells.presets["Сокращённый"] ?? []
        lessons.detachPreset("Короткий", grid: grid)
        XCTAssertNil(lessons.changes.first?.bellsPreset)
        XCTAssertEqual(lessons.changes.first?.bells, grid)
    }

    func testGridHelpers() {
        let grid = BellGridEditing.appending(Fixtures.bells.bells)
        XCTAssertEqual(grid.last, Bell(n: 8, start: ClockTime(string: "15:00")!, end: ClockTime(string: "15:40")!))
        let noZero = Fixtures.bells.bells.filter { $0.n > 0 }
        XCTAssertEqual(BellGridEditing.addingZero(noZero).first, Bell(n: 0, start: ClockTime(string: "08:10")!, end: ClockTime(string: "08:50")!))
    }

    // MARK: - Generator: several long breaks (stage 5.1)

    func testGeneratorWithSeveralLongBreaks() {
        let generator = BellGenerator(
            start: ClockTime(minutes: 8 * 60 + 30),
            lessonMinutes: 45,
            breakMinutes: 10,
            count: 6,
            firstNumber: 1,
            longBreaks: [.init(after: 4, minutes: 30), .init(after: 2, minutes: 20)]
        )
        let grid = generator.make()
        XCTAssertEqual(grid.map(\.n), [1, 2, 3, 4, 5, 6])
        XCTAssertEqual(grid.map(\.start.description), ["08:30", "09:25", "10:30", "11:25", "12:40", "13:35"])
        XCTAssertEqual(grid.last?.end.description, "14:20")
        XCTAssertFalse(EditorValidation.issues(bells: BellSchedule(title: nil, bells: grid), symbolExists: anySymbol).hasErrors)

        // With a zero period the numbers are the same: a break "after lesson 2" is after the lesson with n = 2.
        var zero = generator
        zero.firstNumber = 0
        XCTAssertEqual(zero.longBreaks.map(\.after), [4, 2])
        let zeroGrid = zero.make()
        XCTAssertEqual(zeroGrid.map(\.n), [0, 1, 2, 3, 4, 5])
        XCTAssertEqual(zeroGrid.map(\.start.description), ["08:30", "09:25", "10:20", "11:25", "12:20", "13:35"])
    }

    func testGeneratorLongBreaksAreUniqueAndEditable() {
        var generator = BellGenerator(count: 7)
        XCTAssertEqual(generator.breakableLessons, [1, 2, 3, 4, 5, 6], "после последнего урока перемена не нужна")
        XCTAssertTrue(generator.canAddLongBreak)

        generator.addLongBreak()
        generator.addLongBreak()
        generator.addLongBreak()
        XCTAssertEqual(generator.longBreaks.map(\.after), [2, 4, 6])
        XCTAssertEqual(generator.longBreaks.map(\.minutes), [20, 20, 20])
        generator.addLongBreak()
        generator.addLongBreak()
        generator.addLongBreak()
        XCTAssertEqual(generator.longBreaks.map(\.after), [2, 4, 6, 5, 3, 1])
        XCTAssertEqual(Set(generator.longBreaks.map(\.after)).count, generator.longBreaks.count)
        XCTAssertFalse(generator.canAddLongBreak)
        generator.addLongBreak()
        XCTAssertEqual(generator.longBreaks.count, 6, "свободных уроков нет — ничего не добавляется")

        // Choosing a lesson: only free ones and its own; a taken number is rejected.
        generator.removeLongBreaks(atOffsets: IndexSet([3, 4, 5]))
        XCTAssertEqual(generator.longBreaks.map(\.after), [2, 4, 6])
        XCTAssertEqual(generator.availableLessons(forBreakAt: 0), [1, 2, 3, 5])
        generator.setLongBreak(at: 0, after: 4)
        XCTAssertEqual(generator.longBreaks.map(\.after), [2, 4, 6])
        generator.setLongBreak(at: 0, after: 3)
        generator.setLongBreak(at: 1, minutes: 35)
        XCTAssertEqual(generator.longBreaks, [.init(after: 3, minutes: 20), .init(after: 4, minutes: 35), .init(after: 6, minutes: 20)])
        generator.setLongBreak(at: 7, after: 1)
        XCTAssertEqual(generator.longBreaks.count, 3, "несуществующий индекс игнорируется")

        // Fewer lessons: breaks after lessons that disappeared are removed.
        generator.count = 5
        XCTAssertEqual(generator.longBreaks.map(\.after), [3, 4])
        generator.count = 4
        XCTAssertEqual(generator.longBreaks.map(\.after), [3])
        generator.count = 1
        XCTAssertTrue(generator.longBreaks.isEmpty)
        XCTAssertFalse(generator.canAddLongBreak)
    }
}
