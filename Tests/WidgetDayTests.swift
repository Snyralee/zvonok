import SwiftUI
import XCTest

/// Spec §6.1, §5.1: the large widget's ‹ › buttons (iOS 17+) — choosing a day, reset after 10 minutes
/// and at midnight, timeline entries, the chosen day's title and list in RU and EN.
/// The week from `Fixtures`: Mon 2026-12-07 — 6 lessons, Tue — 4, Wed — day off, Thu — 2;
/// winter holidays 2026-12-29 … 2027-01-11, a public holiday 2027-02-23.
final class WidgetDaySelectionTests: XCTestCase {
    private let calendar = Fixtures.calendar

    func testShiftForwardAndBack() {
        let now = Fixtures.date("2026-12-07 11:00")
        var selection = WidgetDaySelection.shifted(nil, by: 1, now: now, calendar: calendar)
        XCTAssertEqual(selection.offset(at: now, calendar: calendar), 1)
        XCTAssertEqual(selection.step, 1)
        XCTAssertEqual(selection.day(at: now, calendar: calendar), Fixtures.day("2026-12-08"))

        let later = Fixtures.date("2026-12-07 11:02")
        selection = WidgetDaySelection.shifted(selection, by: 1, now: later, calendar: calendar)
        XCTAssertEqual(selection.offset(at: later, calendar: calendar), 2)
        selection = WidgetDaySelection.shifted(selection, by: -1, now: later, calendar: calendar)
        XCTAssertEqual(selection.offset(at: later, calendar: calendar), 1)
        XCTAssertEqual(selection.step, -1)
        selection = WidgetDaySelection.shifted(selection, by: -1, now: later, calendar: calendar)
        XCTAssertEqual(selection.offset(at: later, calendar: calendar), 0)
        XCTAssertNil(selection.day(at: later, calendar: calendar), "сдвиг 0 — «сегодня»")
        // Back from "today" — yesterday.
        selection = WidgetDaySelection.shifted(selection, by: -1, now: later, calendar: calendar)
        XCTAssertEqual(selection.day(at: later, calendar: calendar), Fixtures.day("2026-12-06"))
    }

    func testShiftIsClampedToRange() {
        let now = Fixtures.date("2026-12-07 11:00")
        var selection: WidgetDaySelection?
        for _ in 0..<40 {
            selection = WidgetDaySelection.shifted(selection, by: 1, now: now, calendar: calendar)
        }
        XCTAssertEqual(selection?.offset(at: now, calendar: calendar), WidgetDaySelection.range.upperBound)
        for _ in 0..<50 {
            selection = WidgetDaySelection.shifted(selection, by: -1, now: now, calendar: calendar)
        }
        XCTAssertEqual(selection?.offset(at: now, calendar: calendar), WidgetDaySelection.range.lowerBound)
    }

    func testResetsAfterTenMinutesWithoutTaps() {
        let pressed = Fixtures.date("2026-12-07 11:00")
        let selection = WidgetDaySelection.shifted(nil, by: 2, now: pressed, calendar: calendar)
        XCTAssertEqual(selection.resetDate(calendar: calendar), Fixtures.date("2026-12-07 11:10"))
        XCTAssertEqual(selection.offset(at: Fixtures.date("2026-12-07 11:09:59"), calendar: calendar), 2)
        XCTAssertEqual(selection.offset(at: Fixtures.date("2026-12-07 11:10"), calendar: calendar), 0)
        XCTAssertEqual(selection.offset(at: Fixtures.date("2026-12-07 15:00"), calendar: calendar), 0)

        // A new tap after the reset — again from "today".
        let next = WidgetDaySelection.shifted(selection, by: 1, now: Fixtures.date("2026-12-07 11:20"), calendar: calendar)
        XCTAssertEqual(next.offset(at: Fixtures.date("2026-12-07 11:20"), calendar: calendar), 1)
    }

    func testEachTapRestartsTheTenMinutes() {
        var selection = WidgetDaySelection.shifted(nil, by: 1, now: Fixtures.date("2026-12-07 11:00"), calendar: calendar)
        selection = WidgetDaySelection.shifted(selection, by: 1, now: Fixtures.date("2026-12-07 11:08"), calendar: calendar)
        XCTAssertEqual(selection.offset(at: Fixtures.date("2026-12-07 11:15"), calendar: calendar), 2)
        XCTAssertEqual(selection.offset(at: Fixtures.date("2026-12-07 11:18"), calendar: calendar), 0)
    }

    func testResetsAtMidnight() {
        let pressed = Fixtures.date("2026-12-07 23:55")
        let selection = WidgetDaySelection.shifted(nil, by: 1, now: pressed, calendar: calendar)
        XCTAssertEqual(selection.resetDate(calendar: calendar), Fixtures.date("2026-12-08 00:00"))
        XCTAssertEqual(selection.day(at: Fixtures.date("2026-12-07 23:59:59"), calendar: calendar), Fixtures.day("2026-12-08"))
        XCTAssertEqual(selection.offset(at: Fixtures.date("2026-12-08 00:00"), calendar: calendar), 0)
        XCTAssertNil(selection.day(at: Fixtures.date("2026-12-08 00:03"), calendar: calendar))
    }

    func testClockMovedBackIsToday() {
        let selection = WidgetDaySelection.shifted(nil, by: 1, now: Fixtures.date("2026-12-07 11:00"), calendar: calendar)
        XCTAssertEqual(selection.offset(at: Fixtures.date("2026-12-07 10:59"), calendar: calendar), 0)
    }

    func testResetButton() {
        let now = Fixtures.date("2026-12-07 11:00")
        let selection = WidgetDaySelection.shifted(nil, by: 3, now: now, calendar: calendar)
        let reset = WidgetDaySelection.reset(selection, now: Fixtures.date("2026-12-07 11:01"), calendar: calendar)
        XCTAssertEqual(reset.offset(at: Fixtures.date("2026-12-07 11:01"), calendar: calendar), 0)
        XCTAssertEqual(reset.step, -1, "возврат из будущего — анимация назад")
    }

    func testStoredInAppGroupFile() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AppGroupStore(baseURL: directory)
        XCTAssertNil(WidgetDaySelection.load(from: store))
        let selection = WidgetDaySelection.shifted(nil, by: 1, now: Fixtures.date("2026-12-07 11:00"), calendar: calendar)
        try selection.save(to: store)
        XCTAssertEqual(WidgetDaySelection.load(from: store), selection)
    }

    // MARK: - Timeline

    func testTimelineReturnsToTodayAfterTenMinutes() {
        let engine = Fixtures.engine()
        let now = Fixtures.date("2026-12-07 11:13")
        let plan = WidgetTimeline.plan(now: now, engine: engine)
        let selection = WidgetDaySelection.shifted(nil, by: 1, now: now, calendar: calendar)
        let entries = WidgetTimeline.dayEntries(plan, selection: selection, calendar: calendar)

        XCTAssertEqual(entries.first?.dayOffset, 1)
        let reset = Fixtures.date("2026-12-07 11:23")
        XCTAssertTrue(entries.contains { $0.date == reset })
        XCTAssertTrue(entries.filter { $0.date < reset }.allSatisfy { $0.dayOffset == 1 })
        XCTAssertTrue(entries.filter { $0.date >= reset }.allSatisfy { $0.dayOffset == 0 })
        XCTAssertEqual(entries.first { $0.date == reset }?.step, -1, "возврат на «сегодня» — назад")
        // Per-minute entries for the small and medium widgets are still there.
        XCTAssertEqual(entries.count, plan.dates.count)
    }

    func testTimelineOutsideSchoolAddsResetEntry() {
        let engine = Fixtures.engine()
        let now = Fixtures.date("2026-12-09 20:00")
        let plan = WidgetTimeline.plan(now: now, engine: engine)
        XCTAssertEqual(plan.dates, [now, Fixtures.date("2026-12-10 00:00")])
        let selection = WidgetDaySelection.shifted(nil, by: 1, now: now, calendar: calendar)
        let entries = WidgetTimeline.dayEntries(plan, selection: selection, calendar: calendar)
        XCTAssertEqual(entries.map(\.date), [now, Fixtures.date("2026-12-09 20:10"), Fixtures.date("2026-12-10 00:00")])
        XCTAssertEqual(entries.map(\.dayOffset), [1, 0, 0])
    }

    func testTimelineAtMidnightResetsWithoutExtraEntry() {
        let engine = Fixtures.engine()
        let now = Fixtures.date("2026-12-09 23:55")
        let plan = WidgetTimeline.plan(now: now, engine: engine)
        let selection = WidgetDaySelection.shifted(nil, by: 1, now: now, calendar: calendar)
        let entries = WidgetTimeline.dayEntries(plan, selection: selection, calendar: calendar)
        XCTAssertEqual(entries.map(\.date), [now, Fixtures.date("2026-12-10 00:00")])
        XCTAssertEqual(entries.map(\.dayOffset), [1, 0])
    }

    func testTimelineWithoutSelection() {
        let engine = Fixtures.engine()
        let now = Fixtures.date("2026-12-07 11:13")
        let plan = WidgetTimeline.plan(now: now, engine: engine)
        let expired = WidgetDaySelection.shifted(nil, by: 1, now: Fixtures.date("2026-12-07 10:00"), calendar: calendar)
        for selection in [nil, expired] {
            let entries = WidgetTimeline.dayEntries(plan, selection: selection, calendar: calendar)
            XCTAssertEqual(entries.map(\.date), plan.dates)
            XCTAssertTrue(entries.allSatisfy { $0.dayOffset == 0 })
        }
    }
}

/// Texts of the large widget for a chosen day.
final class WidgetDayContentTests: XCTestCase {
    override func tearDown() {
        TestLanguage.reset()
        super.tearDown()
    }

    private func content(_ day: String, offset: Int, language: String = "ru") -> WidgetDayContentResult {
        TestLanguage.use(language)
        let locale = language == "ru" ? "ru_RU" : "en_US"
        let builder = WidgetContentBuilder(
            settings: AppSettings(theme: .dark, accent: .ice, showRooms: true),
            calendar: Fixtures.calendar,
            timeLocale: Locale(identifier: locale),
            dateLocale: Locale(identifier: locale)
        )
        let schedule = Fixtures.engine().day(Fixtures.day(day))
        return WidgetDayContentResult(content: builder.dayContent(for: schedule, offset: offset))
    }

    func testSchoolDayRussian() {
        let c = content("2026-12-10", offset: 3).content
        XCTAssertTrue(c.isDayView)
        XCTAssertEqual(c.headline, "Четверг, 10 дек.")
        XCTAssertEqual(c.largeCaption, WidgetCaption(lead: nil, rest: "2 урока"))
        XCTAssertEqual(c.largeSubtitle, "\(t("09:00"))–\(t("10:30"))")
        XCTAssertEqual(c.rows.map(\.title), ["Физика", "Алгебра"])
        XCTAssertEqual(c.rows.map(\.start), [t("09:00"), t("09:50")])
        XCTAssertTrue(c.rows.allSatisfy { !$0.isNearest }, "на другой день ближайшего урока нет")
        XCTAssertNil(c.message)
    }

    func testTomorrowAndYesterday() {
        let tomorrow = content("2026-12-08", offset: 1).content
        XCTAssertEqual(tomorrow.headline, "Вторник, 8 дек.")
        XCTAssertEqual(tomorrow.largeCaption, WidgetCaption(lead: "Завтра", rest: "4 урока"))
        XCTAssertEqual(tomorrow.rows.map(\.title), ["Алгебра", "Алгебра", "Физика", "Физ-ра"])
        XCTAssertEqual(tomorrow.rows.last?.room, "спортзал")

        let yesterday = content("2026-12-07", offset: -1).content
        XCTAssertEqual(yesterday.largeCaption, WidgetCaption(lead: "Вчера", rest: "6 уроков"))
        XCTAssertEqual(yesterday.rows.count, 6)
    }

    func testWeekend() {
        let c = content("2026-12-09", offset: 2).content
        XCTAssertEqual(c.kind, .dayOff)
        XCTAssertEqual(c.headline, "Среда, 9 дек.")
        XCTAssertEqual(c.largeCaption, WidgetCaption(lead: nil, rest: "Выходной"))
        XCTAssertEqual(c.message, "Уроков нет")
        XCTAssertTrue(c.rows.isEmpty)
    }

    func testHolidayBoundaries() {
        let before = content("2026-12-28", offset: 21).content
        XCTAssertEqual(before.kind, .beforeSchool, "28 дек — ещё учёба")
        XCTAssertFalse(before.rows.isEmpty)

        let first = content("2026-12-29", offset: 22).content
        XCTAssertEqual(first.kind, .holiday)
        XCTAssertEqual(first.largeCaption.rest, "Каникулы")
        XCTAssertTrue(first.largeSubtitle?.hasPrefix("Зимние каникулы · до 11") == true, first.largeSubtitle ?? "nil")
        XCTAssertEqual(first.message, "Уроков нет")

        let last = content("2027-01-11", offset: 30).content
        XCTAssertEqual(last.kind, .holiday)

        let back = content("2027-01-12", offset: 30).content
        XCTAssertEqual(back.kind, .beforeSchool, "12 янв — снова учёба")
        XCTAssertEqual(back.largeCaption.rest, "4 урока")
    }

    func testPublicHoliday() {
        let c = content("2027-02-23", offset: 5).content
        XCTAssertEqual(c.kind, .dayOff)
        XCTAssertEqual(c.largeCaption.rest, "Выходной")
        XCTAssertEqual(c.largeSubtitle, "День защитника Отечества")
    }

    func testCancelledLessonStaysInTheList() {
        TestLanguage.use("ru")
        let changes = #"[{ "date": "2026-12-10", "lessons": [{ "n": 1, "action": "cancel" }] }]"#
        let builder = WidgetContentBuilder(
            settings: AppSettings(),
            calendar: Fixtures.calendar,
            timeLocale: Locale(identifier: "ru_RU"),
            dateLocale: Locale(identifier: "ru_RU")
        )
        let c = builder.dayContent(for: Fixtures.engine(changes: changes).day(Fixtures.day("2026-12-10")), offset: 3)
        XCTAssertEqual(c.largeCaption.rest, "1 урок")
        XCTAssertEqual(c.rows.map(\.isCancelled), [true, false])
        XCTAssertEqual(c.largeSubtitle, "\(t("09:50"))–\(t("10:30"))")
    }

    func testEnglish() {
        let c = content("2026-12-10", offset: 3, language: "en").content
        XCTAssertEqual(c.headline, "Thursday, Dec 10")
        XCTAssertEqual(c.largeCaption, WidgetCaption(lead: nil, rest: "2 lessons"))
        // 12-hour format: "9:00 AM–10:30 AM" (the space before AM is a narrow no-break space).
        XCTAssertEqual(c.largeSubtitle?.hasPrefix("9:00"), true, c.largeSubtitle ?? "nil")
        XCTAssertEqual(c.largeSubtitle?.hasSuffix("AM"), true, c.largeSubtitle ?? "nil")

        let tomorrow = content("2026-12-08", offset: 1, language: "en").content
        XCTAssertEqual(tomorrow.largeCaption, WidgetCaption(lead: "Tomorrow", rest: "4 lessons"))
        XCTAssertEqual(content("2026-12-07", offset: -1, language: "en").content.largeCaption.lead, "Yesterday")

        let weekend = content("2026-12-09", offset: 2, language: "en").content
        XCTAssertEqual(weekend.headline, "Wednesday, Dec 9")
        XCTAssertEqual(weekend.largeCaption.rest, "Day off")
        XCTAssertEqual(weekend.message, "No lessons")
    }
}

/// Time in the test locale's format (as the widget will show it).
private func t(_ text: String, _ locale: String = "ru_RU") -> String {
    ClockTime(string: text)!.formatted(locale: Locale(identifier: locale), calendar: Fixtures.calendar)
}

private struct WidgetDayContentResult {
    let content: WidgetContent
}

/// Spec §5.5, §6.2: tinted/clear modes and Increase Contrast.
final class WidgetLookTests: XCTestCase {
    func testSolidColorsInTintedAndWithoutBackground() {
        XCTAssertFalse(WidgetLook.standard.usesSolidColors)
        XCTAssertTrue(WidgetLook(isTinted: true, hasBackground: true).usesSolidColors)
        XCTAssertTrue(WidgetLook(isTinted: false, hasBackground: false).usesSolidColors)
    }

    func testBlend() {
        XCTAssertEqual(Color.blend(0x000000, with: 0xFFFFFF, amount: 0), 0x000000)
        XCTAssertEqual(Color.blend(0x000000, with: 0xFFFFFF, amount: 1), 0xFFFFFF)
        XCTAssertEqual(Color.blend(0x4B39D6, with: 0x000000, amount: 0.5), 0x261D6B)
    }

    func testIncreasedContrastPalette() {
        let normal = WidgetPalette(theme: .light, accent: .mint, system: .light)
        let strong = WidgetPalette(theme: .light, accent: .mint, system: .light, increasedContrast: true)
        XCTAssertFalse(normal.increasedContrast)
        XCTAssertTrue(strong.increasedContrast)
        XCTAssertNotEqual(normal.accentText, strong.accentText)
        XCTAssertEqual(normal.accentText, AccentPreset.mint.text(dark: false), "без контраста — цвета макета")
    }
}
