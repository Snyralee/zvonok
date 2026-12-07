import XCTest

/// Spec §9: one-day changes. Mon 2026-12-14, Tue 2026-12-15 and so on.
final class ChangesTests: XCTestCase {
    private func monday(_ edits: String) -> DaySchedule {
        Fixtures.engine(changes: #"[ { "date": "2026-12-14", "lessons": \#(edits) } ]"#)
            .day(Fixtures.day("2026-12-14"))
    }

    private func lesson(_ n: Int, in day: DaySchedule) -> ScheduledLesson? {
        day.lessons.first { $0.n == n }
    }

    func testReplaceTakesFieldsFromNewSubjectNotOldLesson() {
        let day = monday(#"""
        [
          { "n": 3, "action": "replace", "subject": "Химия", "room": "301" },
          { "n": 4, "action": "replace", "subject": "phys" }
        ]
        """#)
        let third = try? XCTUnwrap(lesson(3, in: day))
        XCTAssertEqual(third?.title, "Химия")
        XCTAssertEqual(third?.room, "301")
        XCTAssertEqual(third?.change, .replaced)
        XCTAssertEqual(third?.originalTitle, "Физика")

        let fourth = lesson(4, in: day)
        XCTAssertEqual(fourth?.title, "Физика")
        XCTAssertNil(fourth?.room, "старый кабинет 214 не переносится")
        XCTAssertNil(fourth?.note, "заметка старого урока не переносится")
        XCTAssertTrue(day.hasChanges)
    }

    func testRoomChange() {
        let day = monday(#"[ { "n": 4, "action": "room", "room": "999" } ]"#)
        XCTAssertEqual(lesson(4, in: day)?.title, "Алгебра")
        XCTAssertEqual(lesson(4, in: day)?.room, "999")
        XCTAssertEqual(lesson(4, in: day)?.change, .roomChanged)
        XCTAssertEqual(lesson(3, in: day)?.change, LessonChangeKind.none)
    }

    func testCancel() {
        let day = monday(#"[ { "n": 6, "action": "cancel" } ]"#)
        XCTAssertEqual(lesson(6, in: day)?.change, .cancelled)
        XCTAssertEqual(day.lessons.count, 6, "отменённый урок остаётся в списке")
        XCTAssertEqual(day.activeLessons.count, 5)
        XCTAssertEqual(day.lastLesson?.n, 4)
        XCTAssertEqual(day.maxLessonNumber, 4)
    }

    func testAddWithBell() {
        let day = monday(#"[ { "n": 5, "action": "add", "subject": "pe" } ]"#)
        let added = lesson(5, in: day)
        XCTAssertEqual(added?.change, .added)
        XCTAssertEqual(added?.start, ClockTime(string: "12:30"))
        XCTAssertEqual(added?.room, "спортзал")
    }

    func testAllEditsTogetherInOneDay() {
        let day = monday(#"""
        [
          { "n": 3, "action": "replace", "subject": "Химия", "room": "301" },
          { "n": 4, "action": "room", "room": "215" },
          { "n": 6, "action": "cancel" },
          { "n": 8, "action": "add", "subject": "Классный час", "start": "14:55", "end": "15:35", "room": "105" }
        ]
        """#)
        XCTAssertEqual(day.lessons.map(\.n), [0, 1, 2, 3, 4, 6, 8])
        XCTAssertEqual(day.lessons.map(\.change), [.none, .none, .none, .replaced, .roomChanged, .cancelled, .added])
        XCTAssertEqual(lesson(8, in: day)?.title, "Классный час")
        XCTAssertEqual(day.lastLesson?.n, 8)
    }

    func testCancellingCurrentLessonTurnsItIntoBreak() {
        let engine = Fixtures.engine(changes: #"[ { "date": "2026-12-14", "lessons": [ { "n": 2, "action": "cancel" } ] } ]"#)
        let state = engine.state(at: Fixtures.date("2026-12-14 10:00"))
        XCTAssertEqual(state.kind, .breakTime)
        XCTAssertEqual(state.lesson?.n, 3)
        XCTAssertEqual(state.intervalStart, Fixtures.date("2026-12-14 09:40"))
        XCTAssertEqual(state.intervalEnd, Fixtures.date("2026-12-14 10:50"))
        XCTAssertEqual(state.minutesLeft, 50)
    }

    func testCancellingEverythingAfterCurrentMakesItLast() {
        let engine = Fixtures.engine(changes: #"""
        [ { "date": "2026-12-14", "lessons": [
            { "n": 3, "action": "cancel" }, { "n": 4, "action": "cancel" }, { "n": 6, "action": "cancel" }
        ] } ]
        """#)
        let state = engine.state(at: Fixtures.date("2026-12-14 10:00"))
        XCTAssertEqual(state.kind, .lastLesson)
        XCTAssertEqual(state.lesson?.n, 2)
        XCTAssertEqual(state.lessonCounter?.total, 2)
    }

    func testAddWithNumberMissingFromGridUsesOwnTime() {
        let engine = Fixtures.engine(changes: #"""
        [ { "date": "2026-12-14", "lessons": [
            { "n": 8, "action": "add", "subject": "Классный час", "start": "14:55", "end": "15:35" }
        ] } ]
        """#)
        let pause = engine.state(at: Fixtures.date("2026-12-14 14:30"))
        XCTAssertEqual(pause.kind, .breakTime)
        XCTAssertEqual(pause.lesson?.n, 8)

        let last = engine.state(at: Fixtures.date("2026-12-14 15:00"))
        XCTAssertEqual(last.kind, .lastLesson)
        XCTAssertEqual(last.lesson?.title, "Классный час")
        XCTAssertEqual(last.lesson?.change, .added)
        XCTAssertEqual(last.minutesLeft, 35)
    }

    func testBellsPresetAndOwnBellsWithPriority() {
        let engine = Fixtures.engine(changes: #"""
        [
          { "date": "2026-12-15", "bellsPreset": "Сокращённый" },
          { "date": "2026-12-22", "bells": [ { "n": 1, "start": "10:00", "end": "10:40" }, { "n": 2, "start": "10:50", "end": "11:30" } ] },
          { "date": "2026-12-29", "bellsPreset": "Сокращённый" },
          { "date": "2026-12-10", "bellsPreset": "Сокращённый", "bells": [ { "n": 1, "start": "11:00", "end": "11:40" }, { "n": 2, "start": "11:50", "end": "12:30" } ] }
        ]
        """#)
        let preset = engine.day(Fixtures.day("2026-12-15"))
        XCTAssertTrue(preset.bellsChanged)
        XCTAssertEqual(preset.firstLesson?.end, ClockTime(string: "09:30"))

        let own = engine.day(Fixtures.day("2026-12-22"))
        XCTAssertTrue(own.bellsChanged)
        XCTAssertEqual(own.firstLesson?.start, ClockTime(string: "10:00"))
        XCTAssertEqual(own.lessons.map(\.n), [1, 2], "уроков без звонка в своей сетке нет в расписании")

        // `bells` wins over `bellsPreset`.
        let both = engine.day(Fixtures.day("2026-12-10"))
        XCTAssertEqual(both.firstLesson?.start, ClockTime(string: "11:00"))

        // The regular grid on other days.
        XCTAssertFalse(engine.day(Fixtures.day("2026-12-08")).bellsChanged)
    }

    func testCancelDayAndNextSchoolDaySkipsIt() {
        let engine = Fixtures.engine(changes: #"[ { "date": "2026-12-18", "cancelDay": true } ]"#)
        let friday = engine.state(at: Fixtures.date("2026-12-18 10:00"))
        XCTAssertEqual(friday.kind, .dayOff)
        XCTAssertEqual(friday.day?.kind, .cancelled)

        let thursday = engine.state(at: Fixtures.date("2026-12-17 15:00"))
        XCTAssertEqual(thursday.kind, .afterSchool)
        XCTAssertEqual(thursday.nextSchoolDay?.date, Fixtures.day("2026-12-19"))
    }

    func testChangeAffectsOnlyItsDate() {
        let engine = Fixtures.engine(changes: #"[ { "date": "2026-12-14", "lessons": [ { "n": 3, "action": "replace", "subject": "Химия" } ] } ]"#)
        XCTAssertEqual(engine.day(Fixtures.day("2026-12-14")).lessons.first { $0.n == 3 }?.title, "Химия")
        let nextWeek = engine.day(Fixtures.day("2026-12-21"))
        XCTAssertEqual(nextWeek.lessons.first { $0.n == 3 }?.title, "Физика")
        XCTAssertEqual(nextWeek.lessons.first { $0.n == 3 }?.change, LessonChangeKind.none)
        XCTAssertNil(nextWeek.change)
    }

    func testCancelledLessonsDoNotCountButAreShown() {
        let engine = Fixtures.engine(changes: #"[ { "date": "2026-12-14", "lessons": [ { "n": 0, "action": "cancel" } ] } ]"#)
        let state = engine.state(at: Fixtures.date("2026-12-14 08:00"))
        XCTAssertEqual(state.kind, .beforeSchool)
        XCTAssertEqual(state.lesson?.n, 1, "отменённый нулевой урок не первый")
        XCTAssertEqual(state.day?.lessons.first?.change, .cancelled)
    }

    func testAllLessonsCancelledMeansDayOff() {
        let engine = Fixtures.engine(changes: #"""
        [ { "date": "2026-12-17", "lessons": [ { "n": 1, "action": "cancel" }, { "n": 2, "action": "cancel" } ] } ]
        """#)
        let state = engine.state(at: Fixtures.date("2026-12-17 10:00"))
        XCTAssertEqual(state.kind, .dayOff)
        XCTAssertFalse(state.day?.isSchoolDay ?? true)
    }

    // MARK: - Removing old ones and merging

    func testPruneChangesOlderThan30Days() {
        let lessons = Fixtures.lessons(changes: #"""
        [
          { "date": "2026-11-02", "cancelDay": true },
          { "date": "2026-11-05", "cancelDay": true },
          { "date": "2026-12-14", "cancelDay": true }
        ]
        """#)
        let kept = ChangesMerge.pruned(lessons.changes, today: Fixtures.day("2026-12-05"))
        XCTAssertEqual(kept.map(\.date.description), ["2026-11-05", "2026-12-14"])
    }

    func testMergeStrategies() {
        let mine = [
            DayChange(date: Fixtures.day("2026-12-14"), cancelDay: true),
            DayChange(date: Fixtures.day("2026-12-15"), bellsPreset: "Сокращённый"),
        ]
        let file = [
            DayChange(date: Fixtures.day("2026-12-15"), cancelDay: true),
            DayChange(date: Fixtures.day("2026-12-16"), cancelDay: true),
        ]

        let keepMine = ChangesMerge.merge(mine: mine, file: file, strategy: .keepMine)
        XCTAssertEqual(keepMine.map(\.date.description), ["2026-12-14", "2026-12-15", "2026-12-16"])
        XCTAssertEqual(keepMine[1].bellsPreset, "Сокращённый", "при совпадении дат побеждают мои")
        XCTAssertFalse(keepMine[1].cancelDay)

        XCTAssertEqual(ChangesMerge.merge(mine: mine, file: file, strategy: .takeFromFile), file)
        XCTAssertEqual(ChangesMerge.merge(mine: mine, file: file, strategy: .deleteAll), [])
    }
}
