import UIKit
import XCTest

/// Spec §6.3: lock screen widgets by state, with changes, in RU and EN.
/// Mon 2026-12-07: 0 Разговоры о важном 8:10 (105), 1 Русский, 2 Литература, 3 Физика 10:50–11:30 (312),
/// 4 Алгебра 11:40–12:20 (214), 6 Английский 13:20–14:00 (194/260). Tue starts with Алгебра at 9:00.
final class LockWidgetTests: XCTestCase {
    override func setUp() {
        super.setUp()
        TestLanguage.use("ru")
    }

    override func tearDown() {
        TestLanguage.reset()
        super.tearDown()
    }

    private func lock(_ time: String, changes: String = "[]", showRooms: Bool = true, locale: String = "ru_RU") -> LockContent {
        let state = Fixtures.engine(changes: changes).state(at: Fixtures.date(time))
        return WidgetContentBuilder(
            settings: AppSettings(theme: .dark, accent: .ice, showRooms: showRooms),
            calendar: Fixtures.calendar,
            timeLocale: Locale(identifier: locale),
            dateLocale: Locale(identifier: locale)
        ).lockContent(for: state)
    }

    /// Time as the system formats it in this locale.
    private func t(_ value: String, _ locale: String = "ru_RU") -> String {
        ClockTime(string: value)!.formatted(locale: Locale(identifier: locale), calendar: Fixtures.calendar)
    }

    // MARK: - RU

    func testLesson() {
        let c = lock("2026-12-07 11:13")
        XCTAssertEqual(c.kind, .lesson)
        XCTAssertEqual(c.ringNumber, "17")
        XCTAssertEqual(c.ringCaption, "312")
        XCTAssertGreaterThan(c.ringProgress, 0.5)
        XCTAssertEqual(c.title, "Физика · 312")
        XCTAssertEqual(c.detail, "до 11:30 · далее Алгебра")
        XCTAssertEqual(c.progress ?? -1, c.ringProgress, accuracy: 0.0001)
        XCTAssertNil(c.extra)
        XCTAssertEqual(c.inline, "Физика 312 · до 11:30")
        XCTAssertEqual(c.accessibilityLabel, "Осталось 17 минут урока Физика")
    }

    func testChangedLessonIsMarkedWithDiamond() {
        let changes = #"[ { "date": "2026-12-07", "lessons": [ { "n": 3, "action": "replace", "subject": "Химия", "room": "301" } ] } ]"#
        let c = lock("2026-12-07 11:13", changes: changes)
        XCTAssertEqual(c.title, "◆ Химия · 301")
        // Stage 6.2: no "· замена" at the end of line 2 — the change shows by the ◆ in line 1.
        XCTAssertEqual(c.detail, "до 11:30 · далее Алгебра")
        XCTAssertEqual(c.inline, "◆ Химия 301 · до 11:30")
        XCTAssertEqual(c.ringCaption, "◆ 301")
    }

    func testChangedLessonInOtherStatesHasNoChangedWord() {
        let next = #"[ { "date": "2026-12-07", "lessons": [ { "n": 4, "action": "replace", "subject": "Химия", "room": "301" } ] } ]"#
        let pause = lock("2026-12-07 11:35", changes: next)
        XCTAssertEqual(pause.kind, .breakTime)
        XCTAssertEqual(pause.title, "◆ Химия · 301")
        XCTAssertEqual(pause.detail, "Перемена · в \(t("11:40"))")
        XCTAssertEqual(pause.inline, "Перемена · ◆ Химия в \(t("11:40"))")

        let zero = #"[ { "date": "2026-12-07", "lessons": [ { "n": 0, "action": "replace", "subject": "Химия", "room": "301" } ] } ]"#
        let soon = lock("2026-12-07 07:00", changes: zero)
        XCTAssertEqual(soon.title, "◆ Химия · 301")
        XCTAssertEqual(soon.detail, "Скоро · в \(t("08:10"))")

        let last = #"[ { "date": "2026-12-07", "lessons": [ { "n": 6, "action": "replace", "subject": "Химия", "room": "301" } ] } ]"#
        let end = lock("2026-12-07 13:30", changes: last)
        XCTAssertEqual(end.kind, .lastLesson)
        XCTAssertEqual(end.title, "◆ Химия · 301")
        XCTAssertEqual(end.detail, "до 14:00 · последний урок")

        for c in [pause, soon, end] {
            XCTAssertFalse(c.detail?.contains("замена") == true, c.detail ?? "nil")
        }
    }

    func testNextLessonChangedIsMarked() {
        let c = lock("2026-12-07 11:13", changes: #"[ { "date": "2026-12-07", "lessons": [ { "n": 4, "action": "room", "room": "999" } ] } ]"#)
        XCTAssertEqual(c.title, "Физика · 312")
        XCTAssertEqual(c.detail, "до 11:30 · далее ◆ Алгебра")
    }

    func testCancelledCurrentLessonBecomesBreak() {
        let c = lock("2026-12-07 11:13", changes: #"[ { "date": "2026-12-07", "lessons": [ { "n": 3, "action": "cancel" } ] } ]"#)
        XCTAssertEqual(c.kind, .breakTime)
        XCTAssertEqual(c.title, "Алгебра · 214")
        XCTAssertEqual(c.inline, "Перемена · Алгебра в 11:40")
    }

    func testBreak() {
        let c = lock("2026-12-07 10:40")
        XCTAssertEqual(c.kind, .breakTime)
        XCTAssertEqual(c.ringNumber, "10")
        XCTAssertEqual(c.title, "Физика · 312")
        XCTAssertEqual(c.detail, "Перемена · в 10:50")
        XCTAssertEqual(c.inline, "Перемена · Физика в 10:50")
        XCTAssertNotNil(c.progress)
    }

    func testBeforeSchool() {
        let c = lock("2026-12-07 07:00")
        XCTAssertEqual(c.kind, .beforeSchool)
        XCTAssertEqual(c.ringNumber, "1:10")
        XCTAssertEqual(c.ringCaption, "105")
        XCTAssertEqual(c.title, "Разговоры о важном · 105")
        XCTAssertEqual(c.detail, "Скоро · в \(t("08:10"))")
        XCTAssertEqual(c.progress, 0)
        XCTAssertEqual(c.inline, "Скоро · Разговоры о важном в \(t("08:10"))")
    }

    func testLastLesson() {
        let c = lock("2026-12-07 13:30")
        XCTAssertEqual(c.kind, .lastLesson)
        XCTAssertEqual(c.title, "Английский · 194/260")
        XCTAssertEqual(c.detail, "до 14:00 · последний урок")
        XCTAssertEqual(c.inline, "Английский 194/260 · до 14:00")
    }

    func testAfterSchool() {
        let c = lock("2026-12-07 15:00")
        XCTAssertEqual(c.kind, .afterSchool)
        XCTAssertEqual(c.ringNumber, "0")
        XCTAssertEqual(c.ringCaption, "осталось")
        XCTAssertEqual(c.ringProgress, 1)
        XCTAssertEqual(c.title, "Конец дня")
        XCTAssertEqual(c.detail, "Завтра · Алгебра в \(t("09:00"))")
        XCTAssertEqual(c.progress, 1)
        XCTAssertEqual(c.inline, c.detail)
    }

    func testDayOff() {
        let c = lock("2026-12-09 10:00")
        XCTAssertEqual(c.kind, .dayOff)
        XCTAssertEqual(c.ringNumber, "1")
        XCTAssertEqual(c.ringCaption, "день")
        XCTAssertEqual(c.title, "Выходной")
        XCTAssertEqual(c.detail, "учёба завтра")
        XCTAssertNil(c.progress)
        XCTAssertEqual(c.extra, "Физика в \(t("09:00"))")
        XCTAssertEqual(c.inline, "Выходной · учёба завтра")
    }

    func testCancelledDay() {
        let c = lock("2026-12-10 10:00", changes: #"[ { "date": "2026-12-10", "cancelDay": true } ]"#)
        XCTAssertEqual(c.kind, .dayOff)
        XCTAssertEqual(c.detail, "Уроков нет")
        XCTAssertEqual(c.extra, "учёба завтра")
        XCTAssertEqual(c.inline, "Уроков нет · учёба завтра")
    }

    func testPublicHoliday() {
        let c = lock("2027-02-23 10:00")
        XCTAssertEqual(c.kind, .dayOff)
        XCTAssertEqual(c.detail, "День защитника Отечества")
        // Wed 24.02 has no lessons — the next school day is Thu.
        XCTAssertEqual(c.extra, "учёба в чт")
    }

    func testHolidays() {
        let c = lock("2026-12-30 12:00")
        XCTAssertEqual(c.kind, .holiday)
        XCTAssertEqual(c.ringNumber, "13")
        XCTAssertEqual(c.ringCaption, "дней")
        XCTAssertEqual(c.title, "Зимние каникулы")
        XCTAssertTrue(c.detail?.hasPrefix("до 11") == true, c.detail ?? "nil")
        XCTAssertGreaterThan(c.progress ?? 0, 0)
        XCTAssertTrue(c.inline.hasPrefix("Зимние каникулы · до 11"), c.inline)
    }

    func testWithoutRooms() {
        let c = lock("2026-12-07 11:13", showRooms: false)
        XCTAssertEqual(c.title, "Физика")
        XCTAssertEqual(c.ringCaption, "мин")
        XCTAssertEqual(c.inline, "Физика · до 11:30")
    }

    func testNoData() {
        let builder = WidgetContentBuilder(settings: AppSettings(), calendar: Fixtures.calendar)
        let c = builder.lockContent(for: ScheduleState(kind: .noData, date: Date()))
        XCTAssertEqual(c.ringNumber, "—")
        XCTAssertNil(c.ringCaption)
        XCTAssertEqual(c.title, "Нет расписания")
        XCTAssertEqual(c.detail, "Откройте приложение")
        XCTAssertNil(c.progress)
        XCTAssertEqual(c.inline, "Нет расписания")
        let broken = builder.lockContent(for: ScheduleState(kind: .noData, date: Date()), problem: .noAppGroup)
        XCTAssertEqual(broken.detail, "Виджет не видит данные: проблема подписи")
    }

    // MARK: - Sizes

    /// Lock screen cell heights on different iPhones (from mini/X to Pro Max) with a margin.
    private let cellSides: [CGFloat] = [56, 60, 64, 68, 72, 76]

    func testRectangularTextFitsTheCellHeight() {
        for height in cellSides {
            for threeLines in [false, true] {
                let layout = LockLayout.rectangular(height: height, threeLines: threeLines)
                let used = LockLayout.rectangularContentHeight(layout, threeLines: threeLines)
                XCTAssertLessThanOrEqual(used, height, "height \(height), threeLines \(threeLines)")
            }
        }
        // Bigger than before (15 / 11.5 pt from the design for 72 pt), on the iPhone X (68 pt).
        let x = LockLayout.rectangular(height: 68, threeLines: false)
        XCTAssertGreaterThanOrEqual(x.titleSize, 18)
        XCTAssertGreaterThanOrEqual(x.lineSize, 14)
    }

    func testCircularTextFitsInsideTheRing() {
        for side in cellSides {
            let layout = LockLayout.circular(side: side, number: "17", caption: "312")
            let inner = side - 2 * (layout.inset + layout.lineWidth / 2)
            XCTAssertEqual(layout.innerRadius * 2, inner, accuracy: 0.001)
            let number = UIFont.systemFont(ofSize: layout.numberSize, weight: .bold).lineHeight
            let caption = UIFont.systemFont(ofSize: layout.captionSize, weight: .semibold).lineHeight
            XCTAssertLessThanOrEqual(number + caption + layout.spacing, inner, "side \(side)")
        }
        let x = LockLayout.circular(side: 68, number: "17", caption: "312")
        XCTAssertGreaterThanOrEqual(x.numberSize, 24)
        XCTAssertGreaterThanOrEqual(x.captionSize, 10)
    }

    /// Stage 6.2: the caption under the digit sits below the center, where the circle is narrower. Whole, without an ellipsis
    /// and without overlapping the ring — by the chord at its baseline; the digit — by the chord at the top of the digits.
    func testCircularCaptionFitsTheChordBelowCentre() {
        let captions = ["осталось", "left", "дней", "мин", "ч:мин", "◆ 194/260"]
        let numbers = ["0", "7", "17", "45", "128", "1:10"]
        for side in cellSides {
            for caption in captions {
                for number in numbers {
                    let layout = LockLayout.circular(side: side, number: number, caption: caption)
                    let width = RingTextFit.textWidth(caption, size: layout.captionSize, weight: .semibold)
                    let chord = RingTextFit.chord(
                        numberSize: layout.numberSize,
                        unitSize: layout.captionSize,
                        spacing: layout.spacing,
                        innerRadius: layout.innerRadius,
                        numberWeight: .bold,
                        unitWeight: .semibold
                    )
                    let info = "side \(side) «\(caption)» \(number): caption \(layout.captionSize) pt \(width) of \(chord), number \(layout.numberSize)"
                    XCTAssertEqual(layout.captionWidth, chord, accuracy: 0.001, info)
                    XCTAssertLessThanOrEqual(width, chord, info)
                    XCTAssertLessThanOrEqual(LockLayout.numberTextWidth(number, size: layout.numberSize), layout.numberWidth, info)
                    // The caption stays readable; a long room with ◆ is the hardest case.
                    XCTAssertGreaterThanOrEqual(layout.captionSize, caption.count > 6 && caption != "осталось" ? 5 : 6.5, info)
                }
            }
        }
        // Without a caption the digit is bigger and also within the circle.
        let bare = LockLayout.circular(side: 68, number: "—", caption: nil)
        XCTAssertEqual(bare.captionWidth, 0)
        XCTAssertLessThanOrEqual(LockLayout.numberTextWidth("—", size: bare.numberSize), bare.numberWidth)
    }

    // MARK: - EN

    func testEnglish() {
        TestLanguage.use("en")
        let lesson = lock("2026-12-07 11:13", locale: "en_US")
        XCTAssertEqual(lesson.title, "Физика · 312")
        XCTAssertEqual(lesson.detail, "until \(t("11:30", "en_US")) · next Алгебра")
        XCTAssertEqual(lesson.inline, "Физика 312 · until \(t("11:30", "en_US"))")
        XCTAssertEqual(lesson.accessibilityLabel, "17 minutes left in Физика")

        let changed = lock(
            "2026-12-07 11:13",
            changes: #"[ { "date": "2026-12-07", "lessons": [ { "n": 3, "action": "replace", "subject": "Химия", "room": "301" } ] } ]"#,
            locale: "en_US"
        )
        XCTAssertEqual(changed.title, "◆ Химия · 301")
        XCTAssertEqual(changed.detail, "until \(t("11:30", "en_US")) · next Алгебра")
        let nextChanged = lock(
            "2026-12-07 11:13",
            changes: #"[ { "date": "2026-12-07", "lessons": [ { "n": 4, "action": "room", "room": "999" } ] } ]"#,
            locale: "en_US"
        )
        XCTAssertEqual(nextChanged.detail, "until \(t("11:30", "en_US")) · next ◆ Алгебра")
        let changedLast = lock(
            "2026-12-07 13:30",
            changes: #"[ { "date": "2026-12-07", "lessons": [ { "n": 6, "action": "replace", "subject": "Химия", "room": "301" } ] } ]"#,
            locale: "en_US"
        )
        XCTAssertEqual(changedLast.detail, "until \(t("14:00", "en_US")) · last lesson")
        let changedBreak = lock(
            "2026-12-07 11:35",
            changes: #"[ { "date": "2026-12-07", "lessons": [ { "n": 4, "action": "replace", "subject": "Химия", "room": "301" } ] } ]"#,
            locale: "en_US"
        )
        XCTAssertEqual(changedBreak.detail, "Break · at \(t("11:40", "en_US"))")

        let pause = lock("2026-12-07 10:40", locale: "en_US")
        XCTAssertEqual(pause.detail, "Break · at \(t("10:50", "en_US"))")
        XCTAssertEqual(pause.inline, "Break · Физика at \(t("10:50", "en_US"))")

        XCTAssertEqual(lock("2026-12-07 07:00", locale: "en_US").detail, "Up next · at \(t("08:10", "en_US"))")
        XCTAssertEqual(lock("2026-12-07 13:30", locale: "en_US").detail, "until \(t("14:00", "en_US")) · last lesson")

        let after = lock("2026-12-07 15:00", locale: "en_US")
        XCTAssertEqual(after.title, "Done")
        XCTAssertEqual(after.ringCaption, "left")
        XCTAssertEqual(after.detail, "Tomorrow · Алгебра at \(t("09:00", "en_US"))")

        let off = lock("2026-12-09 10:00", locale: "en_US")
        XCTAssertEqual(off.title, "Day off")
        XCTAssertEqual(off.ringCaption, "day")
        XCTAssertEqual(off.inline, "Day off · school tomorrow")

        let holiday = lock("2026-12-30 12:00", locale: "en_US")
        XCTAssertEqual(holiday.ringCaption, "days")
        XCTAssertTrue(holiday.detail?.hasPrefix("until ") == true, holiday.detail ?? "nil")

        let empty = WidgetContentBuilder(settings: AppSettings(), calendar: Fixtures.calendar)
            .lockContent(for: ScheduleState(kind: .noData, date: Date()))
        XCTAssertEqual(empty.title, "No schedule")
        XCTAssertEqual(empty.detail, "Open the app")
    }
}
