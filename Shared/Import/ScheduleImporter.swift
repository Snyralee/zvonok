import Foundation
import UIKit

/// A recognized schedule file. The type comes from the `type` field, not the file name (spec §3.3).
enum ImportedFile: Hashable {
    case bells(BellSchedule)
    case lessons(LessonSchedule)
}

struct ImportResult {
    /// The parsed model. May exist even with errors — then the import is blocked.
    var file: ImportedFile?
    var issues: [ImportIssue]

    var errors: [ImportIssue] { issues.filter { $0.severity == .error } }
    var warnings: [ImportIssue] { issues.filter { $0.severity == .warning } }
    var canImport: Bool { file != nil && errors.isEmpty }
}

/// Import and validation of `bells.json` / `lessons.json` (spec §3.3).
enum ScheduleImporter {
    typealias SymbolCheck = (String) -> Bool

    static let systemSymbolExists: SymbolCheck = { UIImage(systemName: $0) != nil }

    /// Parses a file for the preview screen.
    /// - Parameters:
    ///   - currentBells: bells already saved — lesson numbers and presets in `lessons.json` are checked against them.
    ///   - currentLessons: saved lessons — on a bells import they are checked for compatibility (warnings).
    static func analyze(
        _ data: Data,
        currentBells: BellSchedule?,
        currentLessons: LessonSchedule?,
        symbolExists: @escaping SymbolCheck = systemSymbolExists
    ) -> ImportResult {
        let json: JSONValue
        do {
            json = try JSONParser.parse(data)
        } catch let error as JSONParseError {
            return ImportResult(file: nil, issues: [.error("", .invalidJSON(line: error.line, column: error.column, reason: error.reason))])
        } catch {
            return ImportResult(file: nil, issues: [.error("", .invalidJSON(line: 1, column: 1, reason: .unexpectedEnd))])
        }

        guard case .object = json else {
            return ImportResult(file: nil, issues: [.error("", .rootNotObject)])
        }
        guard let typeValue = json["type"] else {
            return ImportResult(file: nil, issues: [.error("type", .missingType)])
        }
        guard case let .string(type) = typeValue else {
            return ImportResult(file: nil, issues: [.error("type", .expectedString)])
        }

        switch type {
        case BellSchedule.fileType:
            var reader = Reader()
            let bells = reader.bellSchedule(json)
            var issues = reader.issues
            if let bells, issues.allSatisfy({ $0.severity == .warning }), let currentLessons {
                // Lessons already in the app: what will stop working with the new bells.
                let cross = bellDependentIssues(lessons: currentLessons, bells: bells)
                issues += cross.map { ImportIssue(severity: .warning, path: "lessons.json → " + $0.path, kind: $0.kind) }
            }
            return ImportResult(file: bells.map(ImportedFile.bells), issues: issues)
        case LessonSchedule.fileType:
            var reader = Reader(symbolExists: symbolExists)
            let lessons = reader.lessonSchedule(json)
            var issues = reader.issues
            if let lessons {
                issues += changeStructureIssues(lessons: lessons)
                if let currentBells {
                    issues += bellDependentIssues(lessons: lessons, bells: currentBells)
                } else if needsBellsForChecks(lessons) {
                    issues.append(ImportIssue.warning("", .bellsNotImported))
                }
            }
            return ImportResult(file: lessons.map(ImportedFile.lessons), issues: issues)
        default:
            return ImportResult(file: nil, issues: [.error("type", .unknownType(type))])
        }
    }

    // MARK: - Loading saved files (no checks)

    static func loadBells(_ data: Data) -> BellSchedule? {
        guard let json = try? JSONParser.parse(data), json["type"] == .string(BellSchedule.fileType) else { return nil }
        var reader = Reader()
        return reader.bellSchedule(json)
    }

    static func loadLessons(_ data: Data) -> LessonSchedule? {
        guard let json = try? JSONParser.parse(data), json["type"] == .string(LessonSchedule.fileType) else { return nil }
        var reader = Reader(symbolExists: { _ in true })
        return reader.lessonSchedule(json)
    }

    // MARK: - Change checks

    /// Full check of a finished lessons model (the editor calls it too before saving).
    static func validate(lessons: LessonSchedule, bells: BellSchedule?) -> [ImportIssue] {
        var issues = changeStructureIssues(lessons: lessons)
        if let bells {
            issues += bellDependentIssues(lessons: lessons, bells: bells)
        }
        return issues
    }

    /// `replace`/`room`/`cancel` must point to a lesson that exists in the day's regular timetable.
    static func changeStructureIssues(lessons: LessonSchedule) -> [ImportIssue] {
        var issues: [ImportIssue] = []
        var seenDates = Set<LocalDay>()
        for (changeIndex, change) in lessons.changes.enumerated() {
            let path = "changes[\(changeIndex)]"
            if !seenDates.insert(change.date).inserted {
                issues.append(.error(path + ".date", .duplicateChangeDate(change.date.description)))
            }
            if change.cancelDay { continue }
            var numbers = Set(
                LessonSchedule.numberItems(lessons.items(for: change.date.weekday)).compactMap { $0.lesson?.n }
            )
            for (editIndex, edit) in change.lessons.enumerated() {
                switch edit.action {
                case .add:
                    numbers.insert(edit.n)
                case .replace, .room, .cancel:
                    if !numbers.contains(edit.n) {
                        issues.append(.error("\(path).lessons[\(editIndex)]", .lessonNotInDay(edit.n)))
                    }
                }
            }
        }
        return issues
    }

    /// Checks that need bells: lesson numbers without a bell, presets,
    /// the time of added lessons and their overlaps.
    static func bellDependentIssues(lessons: LessonSchedule, bells: BellSchedule) -> [ImportIssue] {
        var issues: [ImportIssue] = []

        for weekday in Weekday.allCases {
            let items = lessons.items(for: weekday)
            guard !items.isEmpty else { continue }
            let grid = bells.grid(for: weekday)
            for (index, item) in LessonSchedule.numberItems(items).enumerated() {
                guard let lesson = item.lesson else { continue }
                if !grid.contains(where: { $0.n == lesson.n }) {
                    issues.append(.warning("week.\(weekday.rawValue)[\(index)]", .lessonWithoutBell(lesson.n)))
                }
            }
        }

        for (changeIndex, change) in lessons.changes.enumerated() where !change.cancelDay {
            let path = "changes[\(changeIndex)]"
            if let name = change.bellsPreset, change.bells == nil, bells.presets[name] == nil {
                issues.append(.error(path + ".bellsPreset", .unknownPreset(name)))
            }
            let weekday = change.date.weekday
            let grid = ScheduleEngine.grid(for: weekday, change: change, bells: bells).grid
            for (editIndex, edit) in change.lessons.enumerated() where edit.action == .add {
                let hasOwnTime = edit.start != nil && edit.end != nil
                if !hasOwnTime, !grid.contains(where: { $0.n == edit.n }) {
                    issues.append(.error("\(path).lessons[\(editIndex)]", .addNeedsTime(edit.n)))
                }
            }

            // An added lesson does not overlap others in time.
            let day = ScheduleEngine.resolveLessons(
                items: lessons.items(for: weekday),
                edits: change.lessons,
                grid: grid,
                lessons: lessons
            ).filter { !$0.isCancelled }
            var reported = Set<Int>()
            for added in day where added.change == .added {
                guard let other = day.first(where: { other in
                    other != added && other.start < added.end && added.start < other.end
                }) else { continue }
                guard reported.insert(added.n).inserted,
                      let editIndex = change.lessons.firstIndex(where: { $0.action == .add && $0.n == added.n })
                else { continue }
                issues.append(.error("\(path).lessons[\(editIndex)]", .addOverlaps(n: added.n, other: other.n)))
            }
        }
        return issues
    }

    private static func needsBellsForChecks(_ lessons: LessonSchedule) -> Bool {
        lessons.week.values.contains { !$0.isEmpty } || !lessons.changes.isEmpty
    }

    // MARK: - Summary for the preview

    /// "8 bells, 2 holiday periods" / "5 school days, 31 lessons".
    static func summary(of file: ImportedFile) -> [String] {
        switch file {
        case let .bells(bells):
            var lines = [L10n.bells(bells.bells.count)]
            let periods = bells.holidays.filter { !$0.isSingleDate }.count
            let singles = bells.holidays.count - periods
            if periods > 0 { lines.append(L10n.holidayPeriods(periods)) }
            if singles > 0 { lines.append(L10n.singleHolidays(singles)) }
            if !bells.presets.isEmpty { lines.append(L10n.presets(bells.presets.count)) }
            return lines
        case let .lessons(lessons):
            let days = Weekday.allCases.filter { day in lessons.items(for: day).contains { $0.lesson != nil } }
            let count = lessons.week.values.reduce(0) { $0 + $1.filter { $0.lesson != nil }.count }
            var lines = [L10n.schoolDays(days.count), L10n.lessons(count)]
            if !lessons.subjects.isEmpty { lines.append(L10n.subjects(lessons.subjects.count)) }
            if !lessons.changes.isEmpty { lines.append(L10n.changes(lessons.changes.count)) }
            return lines
        }
    }
}

// MARK: - Reading JSON into the model while collecting errors

private struct Reader {
    var issues: [ImportIssue] = []
    var symbolExists: ScheduleImporter.SymbolCheck = { _ in true }

    init(symbolExists: @escaping ScheduleImporter.SymbolCheck = { _ in true }) {
        self.symbolExists = symbolExists
    }

    // MARK: Files

    mutating func bellSchedule(_ json: JSONValue) -> BellSchedule? {
        guard case .object = json else {
            issues.append(.error("", .rootNotObject))
            return nil
        }
        guard checkVersion(json) else { return nil }

        var schedule = BellSchedule(title: optionalString(json["title"], path: "title"), bells: [])
        if let value = json["bells"] {
            schedule.bells = grid(value, path: "bells") ?? []
        } else {
            issues.append(.error("bells", .missingField))
        }

        if let value = json["weekdayOverrides"], !value.isNull {
            if let pairs = object(value, path: "weekdayOverrides") {
                for (key, gridValue) in pairs {
                    let path = "weekdayOverrides.\(key)"
                    guard let weekday = Weekday(rawValue: key) else {
                        issues.append(.error(path, .unknownWeekday(key)))
                        continue
                    }
                    if let bells = grid(gridValue, path: path) {
                        schedule.weekdayOverrides[weekday] = bells
                    }
                }
            }
        }

        if let value = json["presets"], !value.isNull {
            if let pairs = object(value, path: "presets") {
                for (name, gridValue) in pairs {
                    let path = "presets.\(name)"
                    if name.trimmingCharacters(in: .whitespaces).isEmpty {
                        issues.append(.error(path, .emptyValue))
                        continue
                    }
                    if let bells = grid(gridValue, path: path) {
                        schedule.presets[name] = bells
                    }
                }
            }
        }

        if let value = json["schoolYear"], !value.isNull, object(value, path: "schoolYear") != nil {
            let start = requiredDate(value["start"], path: "schoolYear.start")
            let end = requiredDate(value["end"], path: "schoolYear.end")
            if let start, let end {
                if start > end {
                    issues.append(.error("schoolYear", .dateRangeReversed(from: start.description, to: end.description)))
                } else {
                    schedule.schoolYear = SchoolYear(start: start, end: end)
                }
            }
        }

        if let value = json["holidays"], !value.isNull, let items = array(value, path: "holidays") {
            for (index, item) in items.enumerated() {
                if let holiday = holiday(item, path: "holidays[\(index)]") {
                    schedule.holidays.append(holiday)
                }
            }
        }

        return schedule
    }

    mutating func lessonSchedule(_ json: JSONValue) -> LessonSchedule? {
        guard case .object = json else {
            issues.append(.error("", .rootNotObject))
            return nil
        }
        guard checkVersion(json) else { return nil }

        var schedule = LessonSchedule(title: optionalString(json["title"], path: "title"))

        if let value = json["subjects"], !value.isNull, let pairs = object(value, path: "subjects") {
            for (key, subjectValue) in pairs {
                if let subject = subject(subjectValue, path: "subjects.\(key)") {
                    schedule.subjects[key] = subject
                }
            }
        }

        if let value = json["week"] {
            if let pairs = object(value, path: "week") {
                for (key, dayValue) in pairs {
                    let path = "week.\(key)"
                    guard let weekday = Weekday(rawValue: key) else {
                        issues.append(.error(path, .unknownWeekday(key)))
                        continue
                    }
                    schedule.week[weekday] = day(dayValue, path: path, subjects: schedule.subjects)
                }
            }
        } else {
            issues.append(.error("week", .missingField))
        }

        if let value = json["changes"], !value.isNull, let items = array(value, path: "changes") {
            for (index, item) in items.enumerated() {
                if let change = change(item, path: "changes[\(index)]", subjects: schedule.subjects) {
                    schedule.changes.append(change)
                }
            }
        }
        return schedule
    }

    private mutating func checkVersion(_ json: JSONValue) -> Bool {
        guard let value = json["version"] else {
            issues.append(.error("version", .missingField))
            return false
        }
        guard case let .int(version) = value else {
            issues.append(.error("version", .expectedInteger))
            return false
        }
        guard version == 1 else {
            issues.append(.error("version", .unsupportedVersion(version)))
            return false
        }
        return true
    }

    // MARK: Bells

    /// Bell grid: `n` ≥ 0, `start` < `end`, numbers and intervals ascending without overlaps.
    private mutating func grid(_ value: JSONValue, path: String) -> [Bell]? {
        guard let items = array(value, path: path) else { return nil }
        if items.isEmpty {
            issues.append(.error(path, .emptyGrid))
            return []
        }
        var bells: [Bell] = []
        var previous: Bell?
        for (index, item) in items.enumerated() {
            let itemPath = "\(path)[\(index)]"
            guard object(item, path: itemPath) != nil else { continue }
            let n = lessonNumber(item["n"], path: itemPath + ".n", required: true)
            let start = requiredTime(item["start"], path: itemPath + ".start")
            let end = requiredTime(item["end"], path: itemPath + ".end")
            guard let n, let start, let end else { continue }
            if start >= end {
                issues.append(.error(itemPath, .startNotBeforeEnd(start: start.description, end: end.description)))
                continue
            }
            let bell = Bell(n: n, start: start, end: end)
            if let previous {
                if bell.n <= previous.n {
                    issues.append(.error(itemPath, .bellNumberOrder(n: bell.n, previous: previous.n)))
                }
                if bell.start < previous.end {
                    issues.append(.error(itemPath, .bellOverlap(start: bell.start.description, previousEnd: previous.end.description)))
                }
            }
            bells.append(bell)
            previous = bell
        }
        return bells
    }

    private mutating func holiday(_ value: JSONValue, path: String) -> Holiday? {
        guard object(value, path: path) != nil else { return nil }
        let title = requiredString(value["title"], path: path + ".title")
        if let dateValue = value["date"], !dateValue.isNull {
            guard let date = requiredDate(dateValue, path: path + ".date"), let title else { return nil }
            return Holiday(title: title, date: date)
        }
        let fromValue = value["from"]
        let toValue = value["to"]
        guard fromValue != nil || toValue != nil else {
            issues.append(.error(path, .holidayNeedsDates))
            return nil
        }
        let from = requiredDate(fromValue, path: path + ".from")
        let to = requiredDate(toValue, path: path + ".to")
        guard let from, let to, let title else { return nil }
        guard from <= to else {
            issues.append(.error(path, .dateRangeReversed(from: from.description, to: to.description)))
            return nil
        }
        return Holiday(title: title, from: from, to: to)
    }

    // MARK: Lessons

    private mutating func subject(_ value: JSONValue, path: String) -> Subject? {
        guard object(value, path: path) != nil else { return nil }
        guard let name = requiredString(value["name"], path: path + ".name") else { return nil }
        var subject = Subject(name: name)
        subject.short = optionalString(value["short"], path: path + ".short")
        if let short = subject.short, short.count > 2 {
            issues.append(.warning(path + ".short", .shortTooLong(short)))
        }
        subject.symbol = optionalString(value["symbol"], path: path + ".symbol")
        if let symbol = subject.symbol, !symbolExists(symbol) {
            issues.append(.warning(path + ".symbol", .unknownSymbol(symbol)))
        }
        subject.room = optionalString(value["room"], path: path + ".room")
        subject.teacher = optionalString(value["teacher"], path: path + ".teacher")
        return subject
    }

    private mutating func day(_ value: JSONValue, path: String, subjects: [String: Subject]) -> [WeekItem] {
        if value.isNull { return [] }
        guard let items = array(value, path: path) else { return [] }
        var result: [WeekItem] = []
        for (index, item) in items.enumerated() {
            let itemPath = "\(path)[\(index)]"
            switch item {
            case .null:
                result.append(.window)
            case let .string(reference):
                guard !reference.trimmingCharacters(in: .whitespaces).isEmpty else {
                    issues.append(.error(itemPath, .emptyValue))
                    continue
                }
                checkSubject(reference, path: itemPath, subjects: subjects)
                result.append(.lesson(WeekLesson(n: 0, hasExplicitNumber: false, subject: reference)))
            case .object:
                guard let reference = requiredString(item["subject"], path: itemPath + ".subject") else { continue }
                checkSubject(reference, path: itemPath, subjects: subjects)
                let n = lessonNumber(item["n"], path: itemPath + ".n", required: false)
                if item["n"] != nil, !(item["n"]?.isNull ?? true), n == nil { continue }
                result.append(.lesson(WeekLesson(
                    n: n ?? 0,
                    hasExplicitNumber: n != nil,
                    subject: reference,
                    room: optionalString(item["room"], path: itemPath + ".room"),
                    teacher: optionalString(item["teacher"], path: itemPath + ".teacher"),
                    note: optionalString(item["note"], path: itemPath + ".note")
                )))
            default:
                issues.append(.error(itemPath, .expectedObject))
            }
        }

        // Duplicate numbers after numbering by position.
        var seen = Set<Int>()
        // Lesson numbers without `n` are computed right away so the model holds real ones.
        let numbered = LessonSchedule.numberItems(result)
        for (index, item) in numbered.enumerated() {
            guard let lesson = item.lesson else { continue }
            if !seen.insert(lesson.n).inserted {
                issues.append(.error("\(path)[\(index)]", .duplicateLessonNumber(lesson.n)))
            }
        }
        return numbered
    }

    /// "phys2" looks like a dictionary key, but there is no such key — warn.
    /// Any other text is just a subject name.
    private mutating func checkSubject(_ reference: String, path: String, subjects: [String: Subject]) {
        guard !subjects.isEmpty, subjects[reference] == nil, Self.looksLikeKey(reference) else { return }
        issues.append(.warning(path, .unknownSubject(reference)))
    }

    static func looksLikeKey(_ text: String) -> Bool {
        let scalars = Array(text.unicodeScalars)
        guard let first = scalars.first, (97...122).contains(first.value) else { return false }
        return scalars.allSatisfy { scalar in
            (97...122).contains(scalar.value) || (48...57).contains(scalar.value) || scalar.value == 95
        }
    }

    // MARK: Changes

    private mutating func change(_ value: JSONValue, path: String, subjects: [String: Subject]) -> DayChange? {
        guard object(value, path: path) != nil else { return nil }
        guard let date = requiredDate(value["date"], path: path + ".date") else { return nil }
        var change = DayChange(date: date)

        if let cancel = value["cancelDay"], !cancel.isNull {
            if case let .bool(flag) = cancel {
                change.cancelDay = flag
            } else {
                issues.append(.error(path + ".cancelDay", .expectedBool))
            }
        }
        if value["note"] != nil {
            issues.append(.warning(path + ".note", .noteIgnored))
        }
        if change.cancelDay {
            // The other fields are ignored (spec §3.2.1).
            return change
        }
        change.bellsPreset = optionalString(value["bellsPreset"], path: path + ".bellsPreset")
        if let bellsValue = value["bells"], !bellsValue.isNull {
            change.bells = grid(bellsValue, path: path + ".bells")
        }
        if let lessonsValue = value["lessons"], !lessonsValue.isNull, let items = array(lessonsValue, path: path + ".lessons") {
            for (index, item) in items.enumerated() {
                if let edit = edit(item, path: "\(path).lessons[\(index)]", subjects: subjects) {
                    change.lessons.append(edit)
                }
            }
        }
        return change
    }

    private mutating func edit(_ value: JSONValue, path: String, subjects: [String: Subject]) -> LessonEdit? {
        guard object(value, path: path) != nil else { return nil }
        guard let actionText = requiredString(value["action"], path: path + ".action") else { return nil }
        guard let action = LessonEdit.Action(rawValue: actionText) else {
            issues.append(.error(path + ".action", .unknownAction(actionText)))
            return nil
        }
        guard let n = lessonNumber(value["n"], path: path + ".n", required: true) else { return nil }
        var edit = LessonEdit(action: action, n: n)

        if value["note"] != nil {
            issues.append(.warning(path + ".note", .noteIgnored))
        }

        switch action {
        case .replace, .add:
            guard let subject = requiredString(value["subject"], path: path + ".subject") else { return nil }
            checkSubject(subject, path: path + ".subject", subjects: subjects)
            edit.subject = subject
            edit.room = optionalString(value["room"], path: path + ".room")
            edit.teacher = optionalString(value["teacher"], path: path + ".teacher")
        case .room:
            guard let room = requiredString(value["room"], path: path + ".room") else { return nil }
            edit.room = room
        case .cancel:
            break
        }

        if action == .add {
            let startValue = value["start"].flatMap { $0.isNull ? nil : $0 }
            let endValue = value["end"].flatMap { $0.isNull ? nil : $0 }
            if startValue != nil || endValue != nil {
                guard startValue != nil, endValue != nil else {
                    issues.append(.error(path, .needsStartAndEnd))
                    return nil
                }
                guard let start = requiredTime(startValue, path: path + ".start"),
                      let end = requiredTime(endValue, path: path + ".end")
                else { return nil }
                guard start < end else {
                    issues.append(.error(path, .startNotBeforeEnd(start: start.description, end: end.description)))
                    return nil
                }
                edit.start = start
                edit.end = end
            }
        }
        return edit
    }

    // MARK: Primitives

    private mutating func object(_ value: JSONValue, path: String) -> [(String, JSONValue)]? {
        guard case let .object(pairs) = value else {
            issues.append(.error(path, .expectedObject))
            return nil
        }
        return pairs
    }

    private mutating func array(_ value: JSONValue, path: String) -> [JSONValue]? {
        guard case let .array(items) = value else {
            issues.append(.error(path, .expectedArray))
            return nil
        }
        return items
    }

    /// An optional string; an empty one counts as missing.
    private mutating func optionalString(_ value: JSONValue?, path: String) -> String? {
        guard let value, !value.isNull else { return nil }
        guard case let .string(text) = value else {
            issues.append(.error(path, .expectedString))
            return nil
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }

    private mutating func requiredString(_ value: JSONValue?, path: String) -> String? {
        guard let value, !value.isNull else {
            issues.append(.error(path, .missingField))
            return nil
        }
        guard case let .string(text) = value else {
            issues.append(.error(path, .expectedString))
            return nil
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            issues.append(.error(path, .emptyValue))
            return nil
        }
        return text
    }

    private mutating func requiredTime(_ value: JSONValue?, path: String) -> ClockTime? {
        guard let text = requiredString(value, path: path) else { return nil }
        guard let time = ClockTime(string: text) else {
            issues.append(.error(path, .invalidTime(text)))
            return nil
        }
        return time
    }

    private mutating func requiredDate(_ value: JSONValue?, path: String) -> LocalDay? {
        guard let text = requiredString(value, path: path) else { return nil }
        guard let date = LocalDay(string: text) else {
            issues.append(.error(path, .invalidDate(text)))
            return nil
        }
        return date
    }

    private mutating func lessonNumber(_ value: JSONValue?, path: String, required: Bool) -> Int? {
        guard let value, !value.isNull else {
            if required { issues.append(.error(path, .missingField)) }
            return nil
        }
        switch value {
        case let .int(n) where n >= 0:
            return n
        case let .double(number) where number >= 0 && number.rounded() == number && number < 1000:
            return Int(number)
        default:
            issues.append(.error(path, .invalidLessonNumber))
            return nil
        }
    }
}
