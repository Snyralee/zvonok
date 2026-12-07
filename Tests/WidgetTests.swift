import XCTest

/// Spec §4.2, §6.1, §6.4: widget texts by state and timeline moments.
/// Mon 2026-12-07: 0 Разговоры 8:10, 1 Русский, 2 Литература, 3 Физика 10:50–11:30 (312),
/// 4 Алгебра 11:40–12:20 (214, контрольная), 6 Английский 13:20–14:00.
final class WidgetContentTests: XCTestCase {
    override func setUp() {
        super.setUp()
        TestLanguage.use("ru")
    }

    override func tearDown() {
        TestLanguage.reset()
        super.tearDown()
    }

    private func builder(showRooms: Bool = true, locale: String = "ru_RU") -> WidgetContentBuilder {
        WidgetContentBuilder(
            settings: AppSettings(theme: .dark, accent: .ice, showRooms: showRooms),
            calendar: Fixtures.calendar,
            timeLocale: Locale(identifier: locale),
            dateLocale: Locale(identifier: locale)
        )
    }

    private func content(_ time: String, changes: String = "[]", showRooms: Bool = true) -> WidgetContent {
        let state = Fixtures.engine(changes: changes).state(at: Fixtures.date(time))
        return builder(showRooms: showRooms).content(for: state)
    }

    func testLesson() {
        let c = content("2026-12-07 11:13")
        XCTAssertEqual(c.kind, .lesson)
        XCTAssertEqual(c.title, "Физика")
        XCTAssertFalse(c.titleMarked)
        XCTAssertEqual(c.counter, "3/6")
        XCTAssertEqual(c.status, "Сейчас")
        XCTAssertFalse(c.statusIsChange)
        XCTAssertEqual(c.line2, "каб. 312")
        XCTAssertEqual(c.line3, "до 11:30")
        XCTAssertEqual(c.ring.number, "17")
        XCTAssertEqual(c.ring.unit, "мин")
        XCTAssertEqual(c.smallNext, WidgetNextLine(icon: .arrow, title: "Алгебра", subtitle: "11:40"))

        XCTAssertEqual(c.mediumCaption, WidgetCaption(lead: nil, rest: "Урок 3 из 6"))
        XCTAssertEqual(c.headline, "Физика")
        XCTAssertEqual(c.mediumSubtitle, "каб. 312 · до 11:30")
        XCTAssertEqual(c.mediumNext, WidgetNextLine(icon: .arrow, title: "Алгебра · 214", subtitle: "в 11:40 · контрольная"))

        XCTAssertEqual(c.largeCaption, WidgetCaption(lead: "Сейчас", rest: "Урок 3"))
        XCTAssertEqual(c.largeSubtitle, "каб. 312 · 10:50–11:30")
        XCTAssertEqual(c.segments.count, 6)
        XCTAssertEqual(Array(c.segments.prefix(3)), [.passed, .passed, .passed])
        guard case let .current(progress) = c.segments[3] else { return XCTFail("сегмент 3 — текущий") }
        XCTAssertEqual(progress, c.ring.progress, accuracy: 0.0001)
        XCTAssertEqual(Array(c.segments.suffix(2)), [.upcoming, .upcoming])
        XCTAssertEqual(c.rows.map(\.title), ["Алгебра", "Английский"])
        XCTAssertEqual(c.rows.map(\.isNearest), [true, false])
        XCTAssertEqual(c.rows[0].detail, "11:40–12:20 · каб. 214 · контрольная")
        XCTAssertEqual(c.rows[1].detail, "13:20–14:00 · каб. 194/260")
        XCTAssertNil(c.listCaption)
        XCTAssertEqual(c.accessibilityLabel, "Осталось 17 минут урока Физика")
    }

    func testZeroLesson() {
        let c = content("2026-12-07 08:20")
        XCTAssertEqual(c.counter, "0/6")
        XCTAssertEqual(c.mediumCaption.rest, "Нулевой урок")
        XCTAssertEqual(c.largeCaption.rest, "Нулевой урок")
    }

    func testBeforeSchoolShowsHoursAndMinutes() {
        let c = content("2026-12-07 07:00")
        XCTAssertEqual(c.kind, .beforeSchool)
        XCTAssertEqual(c.status, "Скоро")
        XCTAssertEqual(c.ring.number, "1:10")
        XCTAssertEqual(c.ring.unit, "ч:мин")
        XCTAssertEqual(c.ring.progress, 0)
        XCTAssertNil(c.counter)
        XCTAssertTrue(c.line3?.hasPrefix("в ") == true && c.line3?.hasSuffix("8:10") == true, c.line3 ?? "nil")
        XCTAssertEqual(c.smallNext?.title, "Русский")
        XCTAssertEqual(c.segments, Array(repeating: .upcoming, count: 6))
    }

    func testBreak() {
        let c = content("2026-12-07 10:40")
        XCTAssertEqual(c.kind, .breakTime)
        XCTAssertEqual(c.status, "Перемена")
        XCTAssertEqual(c.title, "Физика")
        XCTAssertEqual(c.line3, "в 10:50")
        XCTAssertEqual(c.ring.number, "10")
        XCTAssertNil(c.counter)
        XCTAssertEqual(c.smallNext?.title, "Алгебра")
        XCTAssertEqual(Array(c.segments.prefix(4)), [.passed, .passed, .passed, .upcoming])
    }

    func testLastLessonShowsFreeAt() {
        let c = content("2026-12-07 13:30")
        XCTAssertEqual(c.kind, .lastLesson)
        XCTAssertEqual(c.status, "Последний")
        XCTAssertEqual(c.counter, "6/6")
        XCTAssertEqual(c.smallNext, WidgetNextLine(icon: .moon, title: "Свобода", subtitle: "в 14:00"))
        XCTAssertEqual(c.mediumCaption, WidgetCaption(lead: "Последний", rest: "Урок 6 из 6"))
        XCTAssertTrue(c.rows.isEmpty)
    }

    func testAfterSchool() {
        let c = content("2026-12-07 15:00")
        XCTAssertEqual(c.kind, .afterSchool)
        XCTAssertEqual(c.status, "Конец дня")
        XCTAssertEqual(c.title, "Завтра")
        XCTAssertEqual(c.line2, "4 урока")
        XCTAssertTrue(c.line3?.hasSuffix("13:10") == true, c.line3 ?? "nil")
        XCTAssertEqual(c.ring, WidgetRing(progress: 1, number: "0", unit: "осталось"))
        XCTAssertEqual(c.smallNext, WidgetNextLine(icon: .arrow, title: "Алгебра", subtitle: nine))
        XCTAssertEqual(c.rows.count, 4)
        XCTAssertNotNil(c.listCaption)
        XCTAssertEqual(c.segments, Array(repeating: .passed, count: 6))
    }

    /// 9:00 in the ru_RU format (as the system formats it).
    private var nine: String {
        ClockTime(string: "09:00")!.formatted(locale: Locale(identifier: "ru_RU"), calendar: Fixtures.calendar)
    }

    func testDayOffBeforeSchoolTomorrow() {
        let c = content("2026-12-09 10:00")
        XCTAssertEqual(c.kind, .dayOff)
        XCTAssertEqual(c.status, "Среда")
        XCTAssertEqual(c.title, "Выходной")
        XCTAssertEqual(c.line2, "учёба завтра")
        XCTAssertEqual(c.ring.number, "1")
        XCTAssertEqual(c.ring.unit, "день")
        // No day prefix: the day is already in the second line.
        XCTAssertEqual(c.smallNext, WidgetNextLine(icon: .arrow, title: "Физика", subtitle: nine))
    }

    func testDayOffNamesWeekdayWithPreposition() {
        // Thu is cancelled entirely — the next school day is Fri, in 2 days.
        let c = content("2026-12-09 10:00", changes: #"[ { "date": "2026-12-10", "cancelDay": true } ]"#)
        XCTAssertEqual(c.line2, "учёба в пт")
        XCTAssertEqual(c.ring.number, "2")
        XCTAssertEqual(c.ring.unit, "дня")
    }

    func testCancelledDayIsDayOffWithNoLessons() {
        let c = content("2026-12-10 10:00", changes: #"[ { "date": "2026-12-10", "cancelDay": true } ]"#)
        XCTAssertEqual(c.kind, .dayOff)
        XCTAssertEqual(c.line2, "Уроков нет")
        XCTAssertEqual(c.line3, "учёба завтра")
    }

    func testHoliday() {
        let c = content("2026-12-30 12:00")
        XCTAssertEqual(c.kind, .holiday)
        XCTAssertEqual(c.status, "Отдых")
        XCTAssertEqual(c.title, "Каникулы")
        XCTAssertEqual(c.line2, "Зимние каникулы")
        XCTAssertTrue(c.line3?.hasPrefix("до 11") == true, c.line3 ?? "nil")
        XCTAssertEqual(c.ring.number, "13")
        XCTAssertEqual(c.ring.unit, "дней")
        XCTAssertGreaterThan(c.ring.progress, 0)
        XCTAssertEqual(c.smallNext?.icon, .moon)
        XCTAssertEqual(c.smallNext?.title, "Учёба")
        XCTAssertTrue(c.smallNext?.subtitle?.hasPrefix("с 12") == true, c.smallNext?.subtitle ?? "nil")
    }

    func testChangeMarks() {
        let changes = #"""
        [ { "date": "2026-12-07", "lessons": [
            { "n": 3, "action": "replace", "subject": "Химия", "room": "301" },
            { "n": 6, "action": "cancel" }
        ] } ]
        """#
        let c = content("2026-12-07 11:13", changes: changes)
        XCTAssertEqual(c.title, "Химия")
        XCTAssertTrue(c.titleMarked)
        XCTAssertEqual(c.status, "Замена")
        XCTAssertTrue(c.statusIsChange)
        XCTAssertEqual(c.line2, "каб. 301")
        XCTAssertEqual(c.counter, "3/4")
        XCTAssertEqual(c.mediumCaption, WidgetCaption(lead: "Замена", leadIsChange: true, rest: "Урок 3 из 4"))
        XCTAssertEqual(c.largeCaption, WidgetCaption(lead: "Замена", leadIsChange: true, rest: "Урок 3"))
        XCTAssertEqual(c.rows.map(\.title), ["Алгебра", "Английский"])
        XCTAssertEqual(c.rows[1].change, .cancelled)
        XCTAssertEqual(c.rows[1].detail, "13:20–14:00")
        XCTAssertFalse(c.rows[1].isNearest)
        XCTAssertFalse(c.bellsChanged)
    }

    func testNextLessonChangedIsMarked() {
        let c = content("2026-12-07 11:13", changes: #"[ { "date": "2026-12-07", "lessons": [ { "n": 4, "action": "room", "room": "999" } ] } ]"#)
        XCTAssertEqual(c.status, "Сейчас")
        XCTAssertEqual(c.smallNext?.isMarked, true)
        XCTAssertEqual(c.mediumNext?.title, "Алгебра · 999")
        XCTAssertEqual(c.rows.first?.change, .roomChanged)
    }

    func testBellsChanged() {
        let c = content("2026-12-07 10:30", changes: #"[ { "date": "2026-12-07", "bellsPreset": "Сокращённый" } ]"#)
        XCTAssertTrue(c.bellsChanged)
    }

    func testWithoutRooms() {
        let c = content("2026-12-07 11:13", showRooms: false)
        XCTAssertNil(c.line2)
        XCTAssertEqual(c.mediumSubtitle, "до 11:30")
        XCTAssertEqual(c.mediumNext?.title, "Алгебра")
        XCTAssertEqual(c.rows[0].detail, "11:40–12:20 · контрольная")
    }

    func testNoData() {
        let c = builder().content(for: ScheduleState(kind: .noData, date: Date()))
        XCTAssertEqual(c.title, "Нет расписания")
        XCTAssertEqual(c.message, "Импортируйте расписание в приложении")
        XCTAssertEqual(c.ring.number, "—")
        let broken = builder().content(for: ScheduleState(kind: .noData, date: Date()), problem: .noAppGroup)
        XCTAssertEqual(broken.message, "Виджет не видит данные: проблема подписи")
    }

    func testEnglish() {
        TestLanguage.use("en")
        let state = Fixtures.engine().state(at: Fixtures.date("2026-12-07 11:13"))
        let c = builder(locale: "en_US").content(for: state)
        XCTAssertEqual(c.status, "Now")
        XCTAssertEqual(c.line2, "Room 312")
        XCTAssertEqual(c.line3?.hasPrefix("until 11:30"), true, c.line3 ?? "nil")
        XCTAssertEqual(c.line3?.hasSuffix("AM"), true, c.line3 ?? "nil")
        XCTAssertEqual(c.ring.unit, "min")
        XCTAssertEqual(c.mediumCaption.rest, "Lesson 3 of 6")
        XCTAssertEqual(c.accessibilityLabel, "17 minutes left in Физика")

        let zero = builder(locale: "en_US").content(for: Fixtures.engine().state(at: Fixtures.date("2026-12-07 08:20")))
        XCTAssertEqual(zero.mediumCaption.rest, "Zero period")
    }

    func testDayUnitPlurals() {
        XCTAssertEqual(L10n.dayUnit(1), "день")
        XCTAssertEqual(L10n.dayUnit(2), "дня")
        XCTAssertEqual(L10n.dayUnit(5), "дней")
        XCTAssertEqual(L10n.dayUnit(21), "день")
        TestLanguage.use("en")
        XCTAssertEqual(L10n.dayUnit(1), "day")
        XCTAssertEqual(L10n.dayUnit(2), "days")
    }
}

final class WidgetTimelineTests: XCTestCase {
    private let engine = Fixtures.engine()

    func testEveryMinuteAndEveryBellUntilEndOfDay() {
        let now = Fixtures.date("2026-12-07 11:13:20")
        let plan = WidgetTimeline.plan(now: now, engine: engine)
        XCTAssertEqual(plan.dates.first, now)
        XCTAssertEqual(plan.dates, plan.dates.sorted())
        XCTAssertEqual(Set(plan.dates).count, plan.dates.count)
        XCTAssertTrue(plan.dates.contains(Fixtures.date("2026-12-07 11:14")))
        XCTAssertTrue(plan.dates.contains(Fixtures.date("2026-12-07 11:30")))
        XCTAssertTrue(plan.dates.contains(Fixtures.date("2026-12-07 13:20")))
        XCTAssertTrue(plan.dates.contains(Fixtures.date("2026-12-07 14:00")))
        XCTAssertFalse(plan.dates.contains(Fixtures.date("2026-12-07 14:01")))
        XCTAssertEqual(plan.dates.last, Fixtures.date("2026-12-08 00:00"))
        XCTAssertEqual(plan.reloadAt, Fixtures.date("2026-12-08 00:00"))
        // now + minutes 11:14…14:00 + midnight
        XCTAssertEqual(plan.dates.count, 1 + 167 + 1)
    }

    func testMinuteEntriesAreLimitedByHorizon() {
        let now = Fixtures.date("2026-12-07 07:00")
        let plan = WidgetTimeline.plan(now: now, engine: engine)
        XCTAssertEqual(plan.dates.count, 181)
        XCTAssertEqual(plan.dates.last, Fixtures.date("2026-12-07 10:00"))
        XCTAssertEqual(plan.reloadAt, Fixtures.date("2026-12-07 10:00"))
    }

    func testOutsideSchoolTimeOnlyNowAndMidnight() {
        let now = Fixtures.date("2026-12-09 10:00")
        let plan = WidgetTimeline.plan(now: now, engine: engine)
        XCTAssertEqual(plan.dates, [now, Fixtures.date("2026-12-10 00:00")])
        XCTAssertEqual(plan.reloadAt, Fixtures.date("2026-12-10 00:00"))

        let evening = Fixtures.date("2026-12-07 18:00")
        XCTAssertEqual(WidgetTimeline.plan(now: evening, engine: engine).dates, [evening, Fixtures.date("2026-12-08 00:00")])
    }

    func testWithoutData() {
        let now = Date()
        XCTAssertEqual(WidgetTimeline.plan(now: now, engine: nil).dates, [now])
    }

    func testEntriesShowExpectedStates() {
        let plan = WidgetTimeline.plan(now: Fixtures.date("2026-12-07 13:50"), engine: engine)
        let kinds = plan.dates.map { engine.state(at: $0).kind }
        XCTAssertEqual(kinds.first, .lastLesson)
        XCTAssertEqual(kinds[kinds.count - 2], .afterSchool)
        XCTAssertEqual(kinds.last, .beforeSchool, "вт 08.12 в 00:00 — учебный день, «Скоро»")
    }
}

/// Stage 5.1: the ring caption fits whole into the chord of the inner circle (no ellipsis).
final class RingTextFitTests: XCTestCase {
    override func tearDown() {
        TestLanguage.reset()
        super.tearDown()
    }

    private func units() -> [String] {
        [L10n.text("left"), L10n.text("min"), L10n.text("h:min"), L10n.dayUnit(1), L10n.dayUnit(2), L10n.dayUnit(5), L10n.dayUnit(21)]
    }

    func testSmallRingUnitFitsInRussianAndEnglish() {
        for language in ["ru", "en"] {
            TestLanguage.use(language)
            for unit in units() {
                for number in ["0", "7", "45", "128", "1:45"] {
                    let fit = RingView.textFit(
                        unit: unit,
                        diameter: SmallRing.diameter,
                        stroke: SmallRing.stroke,
                        numberSize: SmallRing.numberSize(number),
                        unitSize: SmallRing.unitSize,
                        unitSpacing: SmallRing.unitSpacing
                    )
                    let width = RingTextFit.textWidth(unit, size: fit.unitSize)
                    let info = "\(language) «\(unit)» \(number): unit \(fit.unitSize) pt, \(width) of \(fit.unitWidth), number \(fit.numberSize)"
                    XCTAssertLessThanOrEqual(width, fit.unitWidth, info)
                    XCTAssertGreaterThanOrEqual(fit.unitSize, 7, "подпись читается: " + info)
                    XCTAssertGreaterThanOrEqual(fit.numberSize, (SmallRing.numberSize(number) * 0.75).rounded(.down), info)
                }
            }
        }
        TestLanguage.use("ru")
        XCTAssertEqual(L10n.text("left"), "осталось")
    }

    /// M, L and the Today card: the captions fitted anyway, the sizes don't change.
    func testMediumAndLargeRingsKeepTheirSizes() {
        let rings: [(diameter: CGFloat, stroke: CGFloat, number: CGFloat, unit: CGFloat, spacing: CGFloat)] = [
            (122, 10, 36, 13, 4.5),
            (108, 10, 32, 12, 3.5),
        ]
        for language in ["ru", "en"] {
            TestLanguage.use(language)
            for ring in rings {
                for unit in units() {
                    let fit = RingView.textFit(
                        unit: unit,
                        diameter: ring.diameter,
                        stroke: ring.stroke,
                        numberSize: ring.number,
                        unitSize: ring.unit,
                        unitSpacing: ring.spacing
                    )
                    XCTAssertEqual(fit.numberSize, ring.number, "\(language) «\(unit)» \(ring.diameter)")
                    XCTAssertEqual(fit.unitSize, ring.unit, "\(language) «\(unit)» \(ring.diameter)")
                }
            }
        }
    }
}

/// Stage 5.2: the small widget's "next" row — the name is always whole (no ellipsis
/// and no short name), the time is whole, everything fits by width and height.
final class NextLineFitTests: XCTestCase {
    override func tearDown() {
        TestLanguage.reset()
        super.tearDown()
    }

    /// 158 — the design, 155 — iPhone X (font not below 10 pt); 148 and 170 — only "fits whole".
    private let strictWidgets: [CGFloat] = [158, 155]
    private let otherWidgets: [CGFloat] = [148, 170]

    private let longest = "Основы безопасности жизнедеятельности"

    private func titles() -> [String] {
        ["Homeroom", "Литература", "Английский язык", "Physical Education", longest,
         "Обществознание", "Физическая культура", L10n.text("Free"), L10n.text("School")]
    }

    /// Captions on the right for a language: time in 24- and 12-hour form, "at 12:30", "from Jan 12", no caption.
    private func subtitles(_ language: String) -> [String?] {
        let locale = Locale(identifier: language == "ru" ? "ru_RU" : "en_US")
        let morning = ClockTime(string: "08:10")!.formatted(locale: locale, calendar: Fixtures.calendar)
        let noon = ClockTime(string: "12:30")!.formatted(locale: locale, calendar: Fixtures.calendar)
        let date = language == "ru" ? "12 янв." : "Jan 12"
        return [morning, "10:50", L10n.text("at \(noon)"), L10n.text("from \(date)"), nil]
    }

    private func check(
        title: String,
        subtitle: String?,
        marked: Bool,
        widget: CGFloat,
        strict: Bool,
        info: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> NextLineFit {
        let content = SmallLayout.contentSize(widget: CGSize(width: widget, height: widget))
        let fit = NextLineFit.fit(
            title: title,
            subtitle: subtitle,
            marked: marked,
            width: content.width,
            maxHeight: SmallLayout.nextRowBudget(height: content.height)
        )
        let shown = fit.lines.map(\.display)
        let message = "\(info) \(Int(widget)) pt «\(title)» «\(subtitle ?? "-")» marked \(marked): \(shown) at \(fit.size) pt, time \(fit.time)"

        // The whole name: the lines join back into the same name, no ellipsis.
        XCTAssertEqual(fit.joinedTitle, title.split(separator: " ").joined(separator: " "), message, file: file, line: line)
        XCTAssertFalse(shown.contains { $0.contains("…") }, message, file: file, line: line)

        // Each line fits its width (with the time on the right where it stands).
        for (index, text) in shown.enumerated() {
            let width = NextLineFit.titleWidth(text, size: fit.size)
            let available = fit.lineWidth(index, width: content.width, subtitle: subtitle)
            XCTAssertLessThanOrEqual(width, available, "строка \(index + 1): \(width) из \(available); " + message, file: file, line: line)
        }
        if let subtitle {
            let row = fit.time == .own ? fit.lines.count : 0
            XCTAssertLessThanOrEqual(NextLineFit.timeWidth(subtitle, size: fit.size), content.width - fit.lineIndent(row), message, file: file, line: line)
        }

        // By height: title, ring, separator, spacing and the "next" row inside the widget.
        let compact = SmallLayout.isCompact(height: content.height, rowHeight: fit.height)
        let paddings = compact
            ? SmallLayout.compactRowTop + 2 * SmallLayout.compactSpacer
            : SmallLayout.rowTop + 2 * SmallLayout.spacer
        XCTAssertLessThanOrEqual(SmallLayout.fixedHeight + paddings + fit.height, content.height, message, file: file, line: line)
        XCTAssertLessThanOrEqual(fit.height, SmallLayout.nextRowBudget(height: content.height), message, file: file, line: line)

        if strict {
            XCTAssertGreaterThanOrEqual(fit.size, NextLineFit.minSize, "кегль: " + message, file: file, line: line)
            XCTAssertLessThanOrEqual(fit.rows, title == longest ? 3 : 2, "строк: " + message, file: file, line: line)
        }
        return fit
    }

    func testTitlesFitInRussianAndEnglish() {
        for language in ["ru", "en"] {
            TestLanguage.use(language)
            for widget in strictWidgets + otherWidgets {
                for title in titles() {
                    for subtitle in subtitles(language) {
                        for marked in [false, true] {
                            _ = check(title: title, subtitle: subtitle, marked: marked, widget: widget,
                                      strict: strictWidgets.contains(widget), info: language)
                        }
                    }
                }
            }
        }
    }

    /// The case from the screenshot: "Homeroom 8:10" on the iPhone X — one line, whole.
    func testHomeroomStaysOnOneLine() {
        TestLanguage.use("ru")
        for widget in strictWidgets {
            let fit = check(title: "Homeroom", subtitle: "8:10", marked: false, widget: widget, strict: true, info: "ru")
            XCTAssertEqual(fit.lines, [NextLineFit.Line(text: "Homeroom")])
            XCTAssertEqual(fit.rows, 1)
        }
    }

    /// Short names don't change: font size and icon as in the design.
    func testShortTitleKeepsDesignSizes() {
        let content = SmallLayout.contentSize(widget: CGSize(width: 158, height: 158))
        let fit = NextLineFit.fit(title: "Физика", subtitle: "11:40", marked: false, width: content.width,
                                  maxHeight: SmallLayout.nextRowBudget(height: content.height))
        XCTAssertEqual(fit.size, NextLineFit.maxSize)
        XCTAssertEqual(fit.badgeSize, 20)
        XCTAssertEqual(fit.spacing, 7)
        XCTAssertEqual(fit.rows, 1)
        XCTAssertFalse(SmallLayout.isCompact(height: content.height, rowHeight: fit.height))
    }

    /// A break inside a word — only if the word doesn't fit on a line whole, and with a hyphen.
    func testWordBreakAddsHyphen() {
        let lines = NextLineFit.wrap("Обществознание", size: 12.5, first: 50, rest: 70, maxLines: 3, breakWords: true)
        XCTAssertNotNil(lines)
        XCTAssertEqual(lines?.first?.hyphen, true)
        XCTAssertTrue(lines?.first?.display.hasSuffix("-") == true)
        XCTAssertNil(NextLineFit.wrap("Обществознание", size: 12.5, first: 50, rest: 70, maxLines: 3, breakWords: false))
    }
}
