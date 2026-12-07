import XCTest

/// Spec §7 and §5.1: Live Activity ContentState by state, end time and staleDate,
/// the GetCurrentLessonIntent text in RU and EN.
/// Mon 2026-12-07: 0 Разговоры о важном 8:10 (105), 1 Русский, 2 Литература 9:50–10:30,
/// 3 Физика 10:50–11:30 (312), 4 Алгебра 11:40–12:20 (214), 6 Английский 13:20–14:00 (194/260).
final class LiveActivityTests: XCTestCase {
    override func setUp() {
        super.setUp()
        TestLanguage.use("ru")
    }

    override func tearDown() {
        TestLanguage.reset()
        super.tearDown()
    }

    private func plan(_ time: String, changes: String = "[]", showRooms: Bool = true) -> LessonActivityPlan {
        LessonActivityPlanner.plan(
            engine: Fixtures.engine(changes: changes),
            settings: AppSettings(showRooms: showRooms),
            now: Fixtures.date(time)
        )
    }

    private func update(_ time: String, changes: String = "[]", showRooms: Bool = true, file: StaticString = #filePath, line: UInt = #line) -> LessonActivityUpdate? {
        let result = plan(time, changes: changes, showRooms: showRooms).update
        XCTAssertNotNil(result, "ожидалась активность в \(time)", file: file, line: line)
        return result
    }

    private func d(_ text: String) -> Date { Fixtures.date(text) }

    // MARK: - ContentState

    func testLesson() throws {
        let u = try XCTUnwrap(update("2026-12-07 11:13"))
        XCTAssertEqual(u.dayDate, Fixtures.day("2026-12-07"))
        let s = u.state.segment
        XCTAssertEqual(s.kind, .lesson)
        XCTAssertEqual(s.title, "Физика")
        XCTAssertEqual(s.room, "312")
        XCTAssertEqual(s.start, d("2026-12-07 10:50"))
        XCTAssertEqual(s.end, d("2026-12-07 11:30"))
        XCTAssertEqual(s.index, 3)
        XCTAssertEqual(s.total, 6)
        XCTAssertFalse(s.isChanged)
        XCTAssertEqual(u.state.next, LessonActivityNext(title: "Алгебра", room: "214", start: d("2026-12-07 11:40"), isChanged: false))
        XCTAssertEqual(u.staleDate, d("2026-12-07 11:30"))
        XCTAssertEqual(u.dismissalDate, d("2026-12-07 14:05"))
        XCTAssertFalse(u.isFinal)
    }

    func testBreak() throws {
        let u = try XCTUnwrap(update("2026-12-07 10:40"))
        let s = u.state.segment
        XCTAssertEqual(s.kind, .breakTime)
        XCTAssertEqual(s.title, "Физика", "на перемене — урок после неё")
        XCTAssertEqual(s.room, "312")
        XCTAssertEqual(s.start, d("2026-12-07 10:30"))
        XCTAssertEqual(s.end, d("2026-12-07 10:50"))
        XCTAssertEqual(u.state.next?.title, "Алгебра")
        XCTAssertEqual(u.staleDate, d("2026-12-07 10:50"))
        XCTAssertFalse(u.isFinal)
    }

    func testBeforeSchoolCountsDownToTheFirstLesson() throws {
        let early = try XCTUnwrap(update("2026-12-07 07:30"))
        XCTAssertEqual(early.state.segment.kind, .beforeSchool)
        XCTAssertEqual(early.state.segment.title, "Разговоры о важном")
        XCTAssertEqual(early.state.segment.index, 0)
        XCTAssertEqual(early.state.segment.end, d("2026-12-07 08:10"))
        XCTAssertEqual(early.state.segment.start, d("2026-12-07 07:10"), "полоса — за последний час")
        XCTAssertEqual(early.state.next?.title, "Русский")
        XCTAssertEqual(early.staleDate, d("2026-12-07 08:10"))

        let veryEarly = try XCTUnwrap(update("2026-12-07 05:00"))
        XCTAssertEqual(veryEarly.state.segment.start, d("2026-12-07 05:00"), "таймер не начинается в будущем")
    }

    func testLastLessonEndsWithDismissalAfterFiveMinutes() throws {
        let u = try XCTUnwrap(update("2026-12-07 13:30"))
        XCTAssertEqual(u.state.segment.kind, .lesson)
        XCTAssertEqual(u.state.segment.title, "Английский")
        XCTAssertEqual(u.state.segment.room, "194/260")
        XCTAssertNil(u.state.next)
        XCTAssertTrue(u.isFinal)
        XCTAssertEqual(u.staleDate, d("2026-12-07 14:00"))
        XCTAssertEqual(u.dismissalDate, d("2026-12-07 14:05"))
    }

    func testBreakBeforeTheLastLesson() throws {
        let u = try XCTUnwrap(update("2026-12-07 12:50"))
        XCTAssertEqual(u.state.segment.kind, .breakTime)
        XCTAssertEqual(u.state.segment.title, "Английский")
        XCTAssertNil(u.state.next)
        XCTAssertFalse(u.isFinal, "последний урок ещё не начался")
        XCTAssertEqual(u.staleDate, d("2026-12-07 13:20"))
    }

    func testChangedLessonIsFlagged() throws {
        let replace = #"[ { "date": "2026-12-07", "lessons": [ { "n": 3, "action": "replace", "subject": "Химия", "room": "301" } ] } ]"#
        let u = try XCTUnwrap(update("2026-12-07 11:13", changes: replace))
        XCTAssertEqual(u.state.segment.title, "Химия")
        XCTAssertEqual(u.state.segment.room, "301")
        XCTAssertTrue(u.state.segment.isChanged)
        XCTAssertEqual(u.state.next?.isChanged, false)

        let room = #"[ { "date": "2026-12-07", "lessons": [ { "n": 4, "action": "room", "room": "999" } ] } ]"#
        let next = try XCTUnwrap(update("2026-12-07 11:13", changes: room))
        XCTAssertFalse(next.state.segment.isChanged)
        XCTAssertEqual(next.state.next, LessonActivityNext(title: "Алгебра", room: "999", start: d("2026-12-07 11:40"), isChanged: true))
    }

    func testCancelledLessonBecomesPartOfTheBreak() throws {
        let cancel = #"[ { "date": "2026-12-07", "lessons": [ { "n": 3, "action": "cancel" } ] } ]"#
        let u = try XCTUnwrap(update("2026-12-07 11:13", changes: cancel))
        XCTAssertEqual(u.state.segment.kind, .breakTime)
        XCTAssertEqual(u.state.segment.title, "Алгебра")
        XCTAssertEqual(u.state.segment.start, d("2026-12-07 10:30"))
        XCTAssertEqual(u.state.segment.end, d("2026-12-07 11:40"))
        XCTAssertEqual(u.staleDate, d("2026-12-07 11:40"))
    }

    func testWithoutRooms() throws {
        let u = try XCTUnwrap(update("2026-12-07 11:13", showRooms: false))
        XCTAssertNil(u.state.segment.room)
        XCTAssertNil(u.state.next?.room)
    }

    func testNoActivityWhenThereIsNothingToShow() {
        XCTAssertEqual(plan("2026-12-07 15:00"), .lessonsOver(dismissalDate: d("2026-12-07 14:05")))
        XCTAssertEqual(plan("2026-12-09 10:00"), .notSchoolDay, "выходной")
        XCTAssertEqual(plan("2026-12-10 10:00", changes: #"[ { "date": "2026-12-10", "cancelDay": true } ]"#), .notSchoolDay, "отмена дня")
        XCTAssertEqual(plan("2026-12-30 12:00"), .notSchoolDay, "каникулы")
        XCTAssertEqual(plan("2027-02-23 10:00"), .notSchoolDay, "праздник")
        XCTAssertEqual(LessonActivityPlanner.plan(engine: nil, settings: AppSettings(), now: Date()), .noSchedule)
    }

    func testContentStateRoundTripsThroughJSON() throws {
        let u = try XCTUnwrap(update("2026-12-07 11:13"))
        let data = try JSONEncoder().encode(u.state)
        XCTAssertEqual(try JSONDecoder().decode(LessonActivityState.self, from: data), u.state)
    }

    // MARK: - Banner texts

    private let ruText = LessonActivityText(timeLocale: Locale(identifier: "ru_RU"), timeZone: Fixtures.calendar.timeZone)

    func testBannerTextsRU() throws {
        let lesson = try XCTUnwrap(update("2026-12-07 11:13"))
        XCTAssertEqual(ruText.subtitle(lesson.state.segment), "каб. 312 · Урок 3 из 6")
        XCTAssertEqual(ruText.timerCaption(lesson.state.segment), "до звонка")
        XCTAssertEqual(ruText.nextLine(lesson.state, isStale: false), "Далее: Алгебра · 214 в 11:40")
        XCTAssertEqual(ruText.time(lesson.state.segment.start), "10:50")

        let pause = try XCTUnwrap(update("2026-12-07 10:40"))
        XCTAssertEqual(ruText.subtitle(pause.state.segment), "Перемена · каб. 312")
        XCTAssertEqual(ruText.timerCaption(pause.state.segment), "до урока")

        let soon = try XCTUnwrap(update("2026-12-07 07:30"))
        XCTAssertEqual(ruText.subtitle(soon.state.segment), "Скоро · каб. 105")

        let last = try XCTUnwrap(update("2026-12-07 13:30"))
        XCTAssertEqual(ruText.nextLine(last.state, isStale: false), "Последний урок")
        XCTAssertEqual(ruText.nextLine(last.state, isStale: true), "Уроки закончились")
    }

    func testBannerTextsEN() throws {
        TestLanguage.use("en")
        let text = LessonActivityText(timeLocale: Locale(identifier: "en_US"), timeZone: Fixtures.calendar.timeZone)
        let lesson = try XCTUnwrap(update("2026-12-07 11:13"))
        XCTAssertEqual(text.subtitle(lesson.state.segment), "Room 312 · Lesson 3 of 6")
        XCTAssertEqual(text.timerCaption(lesson.state.segment), "until the bell")
        XCTAssertTrue(text.nextLine(lesson.state, isStale: false).hasPrefix("Next: Алгебра · 214 at 11:40"))
        let pause = try XCTUnwrap(update("2026-12-07 10:40"))
        XCTAssertEqual(text.timerCaption(pause.state.segment), "until the lesson")
        XCTAssertEqual(text.subtitle(pause.state.segment), "Break · Room 312")
        let last = try XCTUnwrap(update("2026-12-07 13:30"))
        XCTAssertEqual(text.nextLine(last.state, isStale: true), "Lessons are over")
    }

    /// Preview at a chosen time: the timer and bar at that moment, not on the real clock.
    func testFrozenTimerAndProgressForPreview() throws {
        let u = try XCTUnwrap(update("2026-12-07 10:08"))
        let s = u.state.segment
        XCTAssertEqual(LessonActivityText.remaining(until: s.end, from: d("2026-12-07 10:08")), "22:00")
        XCTAssertEqual(LessonActivityText.remaining(until: s.end, from: d("2026-12-07 10:29:55")), "0:05")
        XCTAssertEqual(LessonActivityText.remaining(until: s.end, from: d("2026-12-07 11:00")), "0:00")
        XCTAssertEqual(LessonActivityText.remaining(until: d("2026-12-07 08:10"), from: d("2026-12-07 07:04:30")), "1:05:30")
        XCTAssertEqual(LessonActivityText.progress(s, at: d("2026-12-07 10:10")), 0.5, accuracy: 0.0001)
        XCTAssertEqual(LessonActivityText.progress(s, at: d("2026-12-07 09:00")), 0)
        XCTAssertEqual(LessonActivityText.progress(s, at: d("2026-12-07 12:00")), 1)
    }

    // MARK: - GetCurrentLessonIntent

    private func current(_ time: String, changes: String = "[]", showRooms: Bool = true, locale: String = "ru_RU") -> String {
        let state = Fixtures.engine(changes: changes).state(at: Fixtures.date(time))
        return WidgetContentBuilder(
            settings: AppSettings(showRooms: showRooms),
            calendar: Fixtures.calendar,
            timeLocale: Locale(identifier: locale),
            dateLocale: Locale(identifier: locale)
        ).currentLessonText(for: state)
    }

    private func t(_ value: String, _ locale: String = "ru_RU") -> String {
        ClockTime(string: value)!.formatted(locale: Locale(identifier: locale), calendar: Fixtures.calendar)
    }

    func testCurrentLessonTextRU() {
        XCTAssertEqual(current("2026-12-07 11:13"), "Физика, каб. 312, до 11:30")
        XCTAssertEqual(current("2026-12-07 11:13", showRooms: false), "Физика, до 11:30")
        let replace = #"[ { "date": "2026-12-07", "lessons": [ { "n": 3, "action": "replace", "subject": "Химия", "room": "301" } ] } ]"#
        XCTAssertEqual(current("2026-12-07 11:13", changes: replace), "Химия (замена), каб. 301, до 11:30")
        XCTAssertEqual(current("2026-12-07 10:40"), "Перемена, далее Физика, каб. 312, в 10:50")
        XCTAssertEqual(current("2026-12-07 07:00"), "Скоро: Разговоры о важном, каб. 105, в \(t("08:10"))")
        XCTAssertEqual(current("2026-12-07 13:30"), "Английский, каб. 194/260, до 14:00")
        XCTAssertEqual(current("2026-12-07 15:00"), "Уроки закончились")
        XCTAssertEqual(current("2026-12-09 10:00"), "Выходной, учёба завтра")
        XCTAssertEqual(current("2026-12-10 10:00", changes: #"[ { "date": "2026-12-10", "cancelDay": true } ]"#), "Уроков нет, учёба завтра")
        XCTAssertTrue(current("2026-12-30 12:00").hasPrefix("Зимние каникулы, до 11"), current("2026-12-30 12:00"))

        let builder = WidgetContentBuilder(settings: AppSettings(), calendar: Fixtures.calendar)
        XCTAssertEqual(builder.currentLessonText(for: ScheduleState(kind: .noData, date: Date())), "Нет расписания")
    }

    func testCurrentLessonTextEN() {
        TestLanguage.use("en")
        XCTAssertEqual(current("2026-12-07 11:13", locale: "en_US"), "Физика, Room 312, until \(t("11:30", "en_US"))")
        let replace = #"[ { "date": "2026-12-07", "lessons": [ { "n": 3, "action": "replace", "subject": "Химия", "room": "301" } ] } ]"#
        XCTAssertEqual(current("2026-12-07 11:13", changes: replace, locale: "en_US"), "Химия (changed), Room 301, until \(t("11:30", "en_US"))")
        XCTAssertEqual(current("2026-12-07 10:40", locale: "en_US"), "Break, next Физика, Room 312, at \(t("10:50", "en_US"))")
        XCTAssertEqual(current("2026-12-07 07:00", locale: "en_US"), "Up next: Разговоры о важном, Room 105, at \(t("08:10", "en_US"))")
        XCTAssertEqual(current("2026-12-07 15:00", locale: "en_US"), "Lessons are over")
        XCTAssertEqual(current("2026-12-09 10:00", locale: "en_US"), "Day off, school tomorrow")
        let builder = WidgetContentBuilder(settings: AppSettings(), calendar: Fixtures.calendar)
        XCTAssertEqual(builder.currentLessonText(for: ScheduleState(kind: .noData, date: Date())), "No schedule")
    }
}
