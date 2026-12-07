import XCTest

/// Spec §9: ScheduleEngine — the state at different moments.
/// Mon 2026-12-07 … Sun 2026-12-13 — a regular week.
final class ScheduleEngineTests: XCTestCase {
    private let engine = Fixtures.engine()

    private func at(_ text: String) -> ScheduleState {
        engine.state(at: Fixtures.date(text))
    }

    func testNoDataWithoutImport() {
        let state = ScheduleEngine.state(at: Date(), bells: nil, lessons: Fixtures.lessons(), calendar: Fixtures.calendar)
        XCTAssertEqual(state.kind, .noData)
    }

    func testBeforeSchoolCountsToZeroLesson() {
        let state = at("2026-12-07 07:00")
        XCTAssertEqual(state.kind, .beforeSchool)
        XCTAssertEqual(state.lesson?.n, 0)
        XCTAssertEqual(state.lesson?.start, ClockTime(string: "08:10"))
        XCTAssertEqual(state.nextLesson?.n, 1)
        XCTAssertEqual(state.minutesLeft, 70)
        XCTAssertEqual(state.progress, 0)
    }

    func testAtStartIsAlreadyLessonAndAtEndIsAlreadyBreak() {
        let atStart = at("2026-12-07 09:50")
        XCTAssertEqual(atStart.kind, .lesson)
        XCTAssertEqual(atStart.lesson?.n, 2)
        XCTAssertEqual(atStart.minutesLeft, 40)
        XCTAssertEqual(atStart.nextLesson?.n, 3)

        let atEnd = at("2026-12-07 10:30")
        XCTAssertEqual(atEnd.kind, .breakTime)
        XCTAssertEqual(atEnd.lesson?.n, 3)
        XCTAssertEqual(atEnd.nextLesson?.n, 4)
        XCTAssertEqual(atEnd.minutesLeft, 20)
    }

    func testMiddleOfLessonAndBreak() {
        let lesson = at("2026-12-07 10:10")
        XCTAssertEqual(lesson.kind, .lesson)
        XCTAssertEqual(lesson.progress, 0.5, accuracy: 0.0001)
        XCTAssertEqual(lesson.minutesLeft, 20)
        XCTAssertEqual(lesson.lessonCounter?.current, 2)
        XCTAssertEqual(lesson.lessonCounter?.total, 6)

        let pause = at("2026-12-07 10:40")
        XCTAssertEqual(pause.kind, .breakTime)
        XCTAssertEqual(pause.progress, 0.5, accuracy: 0.0001)
        XCTAssertEqual(pause.minutesLeft, 10)
        XCTAssertEqual(pause.lesson?.title, "Физика")
    }

    func testGapWithoutLessonIsLongBreak() {
        // Mon: lesson 4 until 12:20, no lesson 5, lesson 6 at 13:20.
        let state = at("2026-12-07 12:25")
        XCTAssertEqual(state.kind, .breakTime)
        XCTAssertEqual(state.lesson?.n, 6)
        XCTAssertEqual(state.minutesLeft, 55)
    }

    func testLastLesson() {
        let state = at("2026-12-07 13:30")
        XCTAssertEqual(state.kind, .lastLesson)
        XCTAssertEqual(state.lesson?.n, 6)
        XCTAssertNil(state.nextLesson)
        XCTAssertEqual(state.lessonCounter?.current, 6)
        XCTAssertEqual(state.lessonCounter?.total, 6)
    }

    func testAfterSchool() {
        let state = at("2026-12-07 14:30")
        XCTAssertEqual(state.kind, .afterSchool)
        XCTAssertEqual(state.progress, 1)
        XCTAssertEqual(state.minutesLeft, 0)
        XCTAssertEqual(state.nextSchoolDay?.date, Fixtures.day("2026-12-08"))
        XCTAssertEqual(state.daysUntilNextSchoolDay, 1)
        XCTAssertEqual(state.nextLesson?.title, "Алгебра")
        XCTAssertEqual(state.nextLesson?.n, 1)
    }

    func testDayOff() {
        let wednesday = at("2026-12-09 10:00")
        XCTAssertEqual(wednesday.kind, .dayOff)
        XCTAssertEqual(wednesday.nextSchoolDay?.date, Fixtures.day("2026-12-10"))
        XCTAssertEqual(wednesday.daysUntilNextSchoolDay, 1)
        XCTAssertEqual(wednesday.progress, 0)

        // Sunday is not in the file — also a day off.
        let sunday = at("2026-12-13 12:00")
        XCTAssertEqual(sunday.kind, .dayOff)
        XCTAssertEqual(sunday.nextSchoolDay?.date, Fixtures.day("2026-12-14"))
    }

    func testSingleHolidayIsDayOffWithTitle() {
        let state = at("2027-02-23 10:00")
        XCTAssertEqual(state.kind, .dayOff)
        XCTAssertEqual(state.day?.kind, .publicHoliday(title: "День защитника Отечества"))
        XCTAssertEqual(state.nextSchoolDay?.date, Fixtures.day("2027-02-25"))
    }

    func testFirstAndLastDayOfHolidays() {
        let first = at("2026-12-29 10:00")
        XCTAssertEqual(first.kind, .holiday)
        XCTAssertEqual(first.holiday?.title, "Зимние каникулы")
        XCTAssertEqual(first.holidayDaysLeft, 14)
        XCTAssertEqual(first.progress, 0)
        XCTAssertEqual(first.nextSchoolDay?.date, Fixtures.day("2027-01-12"))

        let last = at("2027-01-11 10:00")
        XCTAssertEqual(last.kind, .holiday)
        XCTAssertEqual(last.holidayDaysLeft, 1)
        XCTAssertEqual(last.progress, 13.0 / 14.0, accuracy: 0.0001)
        XCTAssertEqual(last.nextSchoolDay?.date, Fixtures.day("2027-01-12"))

        // Right after the holidays — school.
        XCTAssertEqual(at("2027-01-12 09:10").kind, .lesson)
    }

    func testOutsideSchoolYearIsSummerHolidays() {
        let june = at("2027-06-15 10:00")
        XCTAssertEqual(june.kind, .holiday)
        XCTAssertEqual(june.holiday?.isSummer, true)

        let august = at("2026-08-20 10:00")
        XCTAssertEqual(august.kind, .holiday)
        XCTAssertEqual(august.holiday?.to, Fixtures.day("2026-08-31"))
        XCTAssertEqual(august.nextSchoolDay?.date, Fixtures.day("2026-09-01"))
    }

    func testWindowShiftsNumbering() {
        let day = engine.day(Fixtures.day("2026-12-08"))
        XCTAssertEqual(day.lessons.map(\.n), [1, 2, 3, 5])
        XCTAssertEqual(day.lessons.last?.title, "Физ-ра")
        XCTAssertEqual(day.lessons.last?.room, "спортзал")

        // During a free period (bell 4) — a break until lesson 5.
        let state = at("2026-12-08 11:45")
        XCTAssertEqual(state.kind, .breakTime)
        XCTAssertEqual(state.lesson?.n, 5)
    }

    func testZeroLessonOnlyOnDaysThatHaveIt() {
        let monday = engine.day(Fixtures.day("2026-12-07"))
        XCTAssertEqual(monday.firstLesson?.n, 0)
        XCTAssertEqual(monday.firstLesson?.start, ClockTime(string: "08:10"))
        XCTAssertEqual(monday.firstLesson?.isZero, true)

        // Tuesday without a zero period: the day starts at 9:00, "Up next" counts to 9:00.
        let tuesday = at("2026-12-08 08:30")
        XCTAssertEqual(tuesday.kind, .beforeSchool)
        XCTAssertEqual(tuesday.lesson?.n, 1)
        XCTAssertEqual(tuesday.minutesLeft, 30)
    }

    func testWeekdayOverrides() {
        let saturday = engine.day(Fixtures.day("2026-12-12"))
        XCTAssertEqual(saturday.lessons.map(\.end), [ClockTime(string: "09:35")!, ClockTime(string: "10:20")!])
        XCTAssertFalse(saturday.bellsChanged)

        let state = at("2026-12-12 09:36")
        XCTAssertEqual(state.kind, .breakTime)
        XCTAssertEqual(state.lesson?.n, 2)
        XCTAssertEqual(state.minutesLeft, 9)
    }

    func testNextSchoolDaySkipsHolidays() {
        let state = at("2026-12-28 15:00")
        XCTAssertEqual(state.kind, .afterSchool)
        XCTAssertEqual(state.nextSchoolDay?.date, Fixtures.day("2027-01-12"))
        XCTAssertEqual(state.daysUntilNextSchoolDay, 15)
    }

    func testCrossingMidnight() {
        let late = at("2026-12-07 23:59:59")
        XCTAssertEqual(late.kind, .afterSchool)
        XCTAssertEqual(late.day?.date, Fixtures.day("2026-12-07"))

        let midnight = at("2026-12-08 00:00:00")
        XCTAssertEqual(midnight.kind, .beforeSchool)
        XCTAssertEqual(midnight.day?.date, Fixtures.day("2026-12-08"))
        XCTAssertEqual(midnight.lesson?.n, 1)
        XCTAssertEqual(midnight.minutesLeft, 540)
    }

    /// Spec §9: 10:29:01 → 1, 10:29:00 → 1, 9:50:00 → 40.
    func testMinuteRounding() {
        XCTAssertEqual(at("2026-12-07 10:29:01").minutesLeft, 1)
        XCTAssertEqual(at("2026-12-07 10:29:00").minutesLeft, 1)
        XCTAssertEqual(at("2026-12-07 09:50:00").minutesLeft, 40)
        XCTAssertEqual(ScheduleEngine.minutes(fromSeconds: 0.2), 1)
        XCTAssertEqual(ScheduleEngine.minutes(fromSeconds: 3600), 60)
    }

    func testNextSchoolDaySearchIsLimitedTo120Days() {
        let empty = LessonSchedule(week: [:])
        let engine = ScheduleEngine(bells: Fixtures.bells, lessons: empty, calendar: Fixtures.calendar)
        XCTAssertNil(engine.nextSchoolDay(after: Fixtures.day("2026-12-07")))
        XCTAssertEqual(engine.state(at: Fixtures.date("2026-12-07 10:00")).kind, .dayOff)
    }
}
