import XCTest

/// Spec §8: which notifications are scheduled for a day — a regular day, changes, a cancelled lesson,
/// a cancelled day, a day off, school holidays, a public holiday, the iOS limit, RU and EN.
final class NotificationPlannerTests: XCTestCase {
    override func setUp() {
        super.setUp()
        TestLanguage.use("ru")
    }

    override func tearDown() {
        TestLanguage.reset()
        super.tearDown()
    }

    private func planner(
        changes: String = "[]",
        enabled: Bool = true,
        minutes: Int = 5,
        lessonEnd: Bool = true,
        showRooms: Bool = true,
        locale: String = "ru_RU"
    ) -> NotificationPlanner {
        NotificationPlanner(
            engine: Fixtures.engine(changes: changes),
            settings: AppSettings(
                showRooms: showRooms,
                notificationsEnabled: enabled,
                notifyMinutesBefore: minutes,
                notifyLessonEnd: lessonEnd
            ),
            timeLocale: Locale(identifier: locale)
        )
    }

    private func notifications(_ day: String, _ planner: NotificationPlanner) -> [PlannedNotification] {
        planner.notifications(for: planner.engine.day(Fixtures.day(day)))
    }

    private func t(_ value: String, _ locale: String = "ru_RU") -> String {
        ClockTime(string: value)!.formatted(locale: Locale(identifier: locale), calendar: Fixtures.calendar)
    }

    private func before(_ items: [PlannedNotification]) -> [PlannedNotification] {
        items.filter { $0.kind == .beforeLesson }
    }

    private func ends(_ items: [PlannedNotification]) -> [PlannedNotification] {
        items.filter { $0.kind == .lessonEnd }
    }

    // MARK: - Regular day

    func testRegularDay() {
        let items = notifications("2026-12-07", planner())
        XCTAssertEqual(items.count, 12)
        XCTAssertEqual(items.map(\.date), items.map(\.date).sorted())

        let first = items[0]
        XCTAssertEqual(first.kind, .beforeLesson)
        XCTAssertEqual(first.date, Fixtures.date("2026-12-07 08:05"))
        XCTAssertEqual(first.title, "Через 5 мин — Разговоры о важном")
        XCTAssertEqual(first.body, "каб. 105 · \(t("08:10"))–\(t("08:50"))")

        let physics = before(items)[3]
        XCTAssertEqual(physics.date, Fixtures.date("2026-12-07 10:45"))
        XCTAssertEqual(physics.title, "Через 5 мин — Физика")
        XCTAssertEqual(physics.body, "каб. 312 · 10:50–11:30")

        let endings = ends(items)
        XCTAssertEqual(endings[3].date, Fixtures.date("2026-12-07 11:30"))
        XCTAssertEqual(endings[3].title, "Звонок! Перемена 10 мин")
        XCTAssertEqual(endings[3].body, "Далее: Алгебра · 214")
        // A free period in place of lesson 5: the break before English is 60 minutes.
        XCTAssertEqual(endings[4].title, "Звонок! Перемена 60 мин")
        XCTAssertEqual(endings[4].body, "Далее: Английский · 194/260")
        XCTAssertEqual(endings[5].date, Fixtures.date("2026-12-07 14:00"))
        XCTAssertEqual(endings[5].title, "Звонок! Уроки закончились")
        XCTAssertEqual(endings[5].body, "")

        XCTAssertEqual(Set(items.map(\.id)).count, items.count)
        XCTAssertTrue(items.allSatisfy { $0.id.hasPrefix(NotificationPlanner.idPrefix) })
    }

    func testAtLessonStart() {
        let items = before(notifications("2026-12-07", planner(minutes: 0, lessonEnd: false)))
        XCTAssertEqual(items.count, 6)
        XCTAssertEqual(items[3].date, Fixtures.date("2026-12-07 10:50"))
        XCTAssertEqual(items[3].title, "Урок начался: Физика")
    }

    func testWithoutLessonEndAndRooms() {
        let items = notifications("2026-12-07", planner(minutes: 10, lessonEnd: false, showRooms: false))
        XCTAssertEqual(items.count, 6)
        XCTAssertTrue(items.allSatisfy { $0.kind == .beforeLesson })
        XCTAssertEqual(items[3].date, Fixtures.date("2026-12-07 10:40"))
        XCTAssertEqual(items[3].title, "Через 10 мин — Физика")
        XCTAssertEqual(items[3].body, "10:50–11:30")
    }

    // MARK: - Changes

    func testChanges() {
        let changes = #"""
        [ { "date": "2026-12-07", "lessons": [
            { "n": 3, "action": "replace", "subject": "Химия", "room": "301" },
            { "n": 4, "action": "room", "room": "999" },
            { "n": 6, "action": "cancel" },
            { "n": 8, "action": "add", "subject": "Классный час", "start": "14:55", "end": "15:35", "room": "105" }
        ] } ]
        """#
        let items = notifications("2026-12-07", planner(changes: changes))
        let titles = before(items).map(\.title)
        XCTAssertEqual(titles, [
            "Через 5 мин — Разговоры о важном",
            "Через 5 мин — Русский",
            "Через 5 мин — Литература",
            "Через 5 мин — Химия (замена вместо «Физика»)",
            "Через 5 мин — Алгебра (другой кабинет)",
            "Через 5 мин — Классный час (новый урок)"
        ])
        XCTAssertEqual(before(items)[3].body, "каб. 301 · 10:50–11:30")
        XCTAssertEqual(before(items)[4].body, "каб. 999 · 11:40–12:20")
        XCTAssertEqual(before(items)[5].date, Fixtures.date("2026-12-07 14:50"))

        // Cancelled English: neither "before the lesson" nor "end of lesson".
        XCTAssertFalse(items.contains { $0.title.contains("Английский") || $0.body.contains("Английский") })
        XCTAssertFalse(items.contains { $0.date == Fixtures.date("2026-12-07 13:15") || $0.date == Fixtures.date("2026-12-07 14:00") })

        let endings = ends(items)
        XCTAssertEqual(endings[2].body, "Далее: Химия · 301 (замена)")
        XCTAssertEqual(endings[4].title, "Звонок! Перемена 155 мин")
        XCTAssertEqual(endings[4].body, "Далее: Классный час · 105 (замена)")
        XCTAssertEqual(endings.last?.date, Fixtures.date("2026-12-07 15:35"))
        XCTAssertEqual(endings.last?.title, "Звонок! Уроки закончились")
    }

    func testCancelledLastLessonEndsDayEarlier() {
        let items = notifications("2026-12-07", planner(changes: #"[ { "date": "2026-12-07", "lessons": [ { "n": 6, "action": "cancel" } ] } ]"#))
        XCTAssertEqual(items.count, 10)
        XCTAssertEqual(ends(items).last?.date, Fixtures.date("2026-12-07 12:20"))
        XCTAssertEqual(ends(items).last?.title, "Звонок! Уроки закончились")
    }

    func testBellsPresetChangesTimes() {
        let items = before(notifications("2026-12-07", planner(changes: #"[ { "date": "2026-12-07", "bellsPreset": "Сокращённый" } ]"#)))
        XCTAssertEqual(items[3].date, Fixtures.date("2026-12-07 10:15"))
        XCTAssertEqual(items[3].body, "каб. 312 · 10:20–10:50")
    }

    func testChangeOnlyAffectsItsDate() {
        let changes = #"[ { "date": "2026-12-07", "lessons": [ { "n": 3, "action": "replace", "subject": "Химия" } ] } ]"#
        let nextMonday = before(notifications("2026-12-14", planner(changes: changes)))
        XCTAssertEqual(nextMonday[3].title, "Через 5 мин — Физика")
    }

    // MARK: - Days without lessons

    func testNoNotificationsOnDaysWithoutLessons() {
        let cancelDay = #"[ { "date": "2026-12-10", "cancelDay": true } ]"#
        XCTAssertEqual(notifications("2026-12-10", planner(changes: cancelDay)), [])
        XCTAssertEqual(notifications("2026-12-09", planner()), [], "среда — выходной")
        XCTAssertEqual(notifications("2026-12-13", planner()), [], "воскресенья нет в файле")
        XCTAssertEqual(notifications("2026-12-30", planner()), [], "зимние каникулы")
        XCTAssertEqual(notifications("2027-02-23", planner()), [], "праздник")
        XCTAssertEqual(notifications("2027-07-01", planner()), [], "вне учебного года")
    }

    func testHolidaysInPlan() {
        // Mon 28.12 after lessons: a week of holidays follows — nothing to schedule.
        XCTAssertEqual(planner().plan(now: Fixtures.date("2026-12-28 15:00")), [])
    }

    // MARK: - Horizon and limit

    func testPlanCoversSevenDaysFromNow() {
        let now = Fixtures.date("2026-12-07 11:00")
        let plan = planner().plan(now: now)
        XCTAssertTrue(plan.allSatisfy { $0.date > now })
        XCTAssertEqual(plan.first?.date, Fixtures.date("2026-12-07 11:30"))
        XCTAssertLessThan(plan.last!.date, Fixtures.date("2026-12-14 00:00"))
        // Mon 5 remaining, Tue 8, Wed 0, Thu 4, Fri 6, Sat 4, Sun 0.
        XCTAssertEqual(plan.count, 27)
        XCTAssertLessThanOrEqual(plan.count, NotificationPlanner.systemLimit)
    }

    func testPlanSkipsCancelledDay() {
        let now = Fixtures.date("2026-12-07 11:00")
        let plan = planner(changes: #"[ { "date": "2026-12-10", "cancelDay": true } ]"#).plan(now: now)
        XCTAssertEqual(plan.count, 23)
        XCTAssertFalse(plan.contains { $0.id.contains("2026-12-10") })
    }

    func testLimitShortensHorizonByWholeDays() {
        let now = Fixtures.date("2026-12-07 11:00")
        let plan = planner().plan(now: now, limit: 10)
        XCTAssertEqual(plan.count, 5)
        XCTAssertTrue(plan.allSatisfy { $0.id.contains("2026-12-07") })
        XCTAssertEqual(planner().plan(now: now, limit: 3).count, 3)
    }

    func testDisabled() {
        XCTAssertEqual(planner(enabled: false).plan(now: Fixtures.date("2026-12-07 07:00")), [])
    }

    // MARK: - EN

    func testEnglish() {
        TestLanguage.use("en")
        let changes = #"[ { "date": "2026-12-07", "lessons": [ { "n": 3, "action": "replace", "subject": "Химия", "room": "301" } ] } ]"#
        let items = notifications("2026-12-07", planner(changes: changes, locale: "en_US"))
        let lessons = before(items)
        XCTAssertEqual(lessons[0].title, "In 5 min — Разговоры о важном")
        XCTAssertEqual(lessons[0].body, "Room 105 · \(t("08:10", "en_US"))–\(t("08:50", "en_US"))")
        XCTAssertEqual(lessons[3].title, "In 5 min — Химия (changed, instead of Физика)")

        let endings = ends(items)
        XCTAssertEqual(endings[2].title, "Bell! Break 20 min")
        XCTAssertEqual(endings[2].body, "Next: Химия · 301 (changed)")
        XCTAssertEqual(endings.last?.title, "Bell! Lessons are over")

        let start = before(notifications("2026-12-07", planner(minutes: 0, locale: "en_US")))
        XCTAssertEqual(start[3].title, "Lesson started: Физика")

        let added = #"[ { "date": "2026-12-07", "lessons": [ { "n": 4, "action": "room", "room": "999" }, { "n": 7, "action": "add", "subject": "Кружок" } ] } ]"#
        let more = before(notifications("2026-12-07", planner(changes: added, locale: "en_US")))
        XCTAssertEqual(more[4].title, "In 5 min — Алгебра (room changed)")
        XCTAssertEqual(more.last?.title, "In 5 min — Кружок (added lesson)")
    }
}
