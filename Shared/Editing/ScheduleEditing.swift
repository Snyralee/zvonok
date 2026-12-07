import Foundation

// Editor logic (spec §5.2) without UI: model edits, normalization before saving
// and checking with the same validation as import. Lives in Shared so tests cover it.

/// Optional text: an empty string or only spaces means "no value", as on import.
func editorText(_ text: String?) -> String? {
    guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    return text
}

// MARK: - Validation (spec §5.2: the same validation as on import)

enum EditorValidation {
    /// The model is written to JSON and parsed by the importer: same errors with the same paths.
    static func issues(
        bells: BellSchedule,
        symbolExists: @escaping ScheduleImporter.SymbolCheck = ScheduleImporter.systemSymbolExists
    ) -> [ImportIssue] {
        ScheduleImporter.analyze(
            JSONWriter.data(bells.jsonValue),
            currentBells: nil,
            currentLessons: nil,
            symbolExists: symbolExists
        ).issues
    }

    static func issues(
        lessons: LessonSchedule,
        bells: BellSchedule?,
        symbolExists: @escaping ScheduleImporter.SymbolCheck = ScheduleImporter.systemSymbolExists
    ) -> [ImportIssue] {
        ScheduleImporter.analyze(
            JSONWriter.data(lessons.jsonValue),
            currentBells: bells,
            currentLessons: nil,
            symbolExists: symbolExists
        ).issues
    }

    /// Path of the change entry for a date in the normalized file: `changes[3]`.
    static func changePath(for date: LocalDay, in lessons: LessonSchedule) -> String? {
        lessons.changes.firstIndex { $0.date == date }.map { "changes[\($0)]" }
    }
}

extension Array where Element == ImportIssue {
    /// Issues of the field itself and of fields nested in it: `week.mon[2]` → `week.mon[2]`, `week.mon[2].n`.
    func at(_ path: String) -> [ImportIssue] {
        filter { issue in
            issue.path == path || issue.path.hasPrefix(path + ".") || issue.path.hasPrefix(path + "[")
        }
    }

    var errorsOnly: [ImportIssue] { filter { $0.severity == .error } }
    var hasErrors: Bool { contains { $0.severity == .error } }
}

// MARK: - Normalization before saving

extension BellSchedule {
    /// What the file will look like after writing and importing it again.
    func normalizedForSaving() -> BellSchedule {
        var result = self
        result.title = editorText(title)
        result.bells = Self.sortedGrid(bells)
        result.weekdayOverrides = weekdayOverrides.mapValues(Self.sortedGrid)
        result.presets = presets.mapValues(Self.sortedGrid)
        return result
    }

    static func sortedGrid(_ grid: [Bell]) -> [Bell] {
        grid.enumerated().sorted { (lhs: (offset: Int, element: Bell), rhs: (offset: Int, element: Bell)) -> Bool in
            if lhs.element.n != rhs.element.n { return lhs.element.n < rhs.element.n }
            return lhs.offset < rhs.offset
        }.map { $0.element }
    }
}

extension LessonSchedule {
    /// Empty optional fields removed, day numbering brought to the form the import produces,
    /// changes sorted by date, empty change entries removed.
    func normalizedForSaving() -> LessonSchedule {
        var result = self
        result.title = editorText(title)
        result.subjects = subjects.mapValues { (subject: Subject) -> Subject in
            var subject = subject
            subject.short = editorText(subject.short)
            subject.symbol = editorText(subject.symbol)
            subject.room = editorText(subject.room)
            subject.teacher = editorText(subject.teacher)
            return subject
        }
        result.week = week.mapValues(WeekDayEditing.normalized)
        result.changes = changes
            .map { $0.normalizedForSaving() }
            .filter { !$0.isEmpty }
            .sorted { $0.date < $1.date }
        return result
    }
}

extension DayChange {
    func normalizedForSaving() -> DayChange {
        if cancelDay {
            // The import ignores the other fields of a cancelled day (spec §3.2.1).
            return DayChange(date: date, cancelDay: true)
        }
        var result = self
        result.bellsPreset = bells == nil ? editorText(bellsPreset) : nil
        result.bells = bells.map(BellSchedule.sortedGrid)
        result.lessons = DayChange.sortedEdits(lessons.map { (edit: LessonEdit) -> LessonEdit in
            var edit = edit
            edit.subject = editorText(edit.subject)
            edit.room = editorText(edit.room)
            edit.teacher = editorText(edit.teacher)
            switch edit.action {
            case .replace:
                edit.start = nil
                edit.end = nil
            case .room:
                edit.subject = nil
                edit.teacher = nil
                edit.start = nil
                edit.end = nil
            case .cancel:
                edit.subject = nil
                edit.room = nil
                edit.teacher = nil
                edit.start = nil
                edit.end = nil
            case .add:
                break
            }
            return edit
        })
        return result
    }
}

// MARK: - Regular timetable (5.2.2)

enum WeekDayEditing {
    /// The slot number of each day item: a lesson's `n` or the number a free period takes.
    static func slots(_ items: [WeekItem]) -> [Int] {
        var next = 1
        return LessonSchedule.numberItems(items).map { (item: WeekItem) -> Int in
            switch item {
            case .window:
                let slot = next
                next += 1
                return slot
            case let .lesson(lesson):
                next = lesson.n + 1
                return lesson.n
            }
        }
    }

    /// Items in ascending number order; the number is written explicitly only if it
    /// differs from the position (as the import will read it). Empty fields are removed.
    static func normalized(_ items: [WeekItem]) -> [WeekItem] {
        let numbered = LessonSchedule.numberItems(items)
        let slotList = slots(numbered)
        let order = numbered.indices.sorted { (lhs: Int, rhs: Int) -> Bool in
            if slotList[lhs] != slotList[rhs] { return slotList[lhs] < slotList[rhs] }
            return lhs < rhs
        }
        var next = 1
        return order.map { (index: Int) -> WeekItem in
            switch numbered[index] {
            case .window:
                next += 1
                return .window
            case var .lesson(lesson):
                lesson.hasExplicitNumber = lesson.n != next
                lesson.room = editorText(lesson.room)
                lesson.teacher = editorText(lesson.teacher)
                lesson.note = editorText(lesson.note)
                next = lesson.n + 1
                return .lesson(lesson)
            }
        }
    }

    /// Drag and drop: subjects swap places, while slot numbers (times) stay in their positions.
    static func moved(_ items: [WeekItem], from source: IndexSet, to destination: Int) -> [WeekItem] {
        let numbered = normalized(items)
        let slotList = slots(numbered).sorted()
        var moving: [WeekItem] = []
        var rest: [WeekItem] = []
        var insertAt = destination
        for (index, item) in numbered.enumerated() {
            if source.contains(index) {
                moving.append(item)
                if index < destination { insertAt -= 1 }
            } else {
                rest.append(item)
            }
        }
        insertAt = Swift.max(0, Swift.min(insertAt, rest.count))
        rest.insert(contentsOf: moving, at: insertAt)
        let renumbered = rest.enumerated().map { (pair: (offset: Int, element: WeekItem)) -> WeekItem in
            guard case var .lesson(lesson) = pair.element else { return pair.element }
            lesson.n = slotList[pair.offset]
            lesson.hasExplicitNumber = true
            return .lesson(lesson)
        }
        return normalized(renumbered)
    }

    /// Number for a new lesson: the next one after the day's last slot.
    static func nextNumber(_ items: [WeekItem]) -> Int {
        (slots(items).max() ?? 0) + 1
    }

    static func appendingLesson(_ items: [WeekItem], subject: String) -> [WeekItem] {
        let lesson = WeekLesson(n: nextNumber(items), hasExplicitNumber: true, subject: subject)
        return normalized(items + [.lesson(lesson)])
    }

    static func appendingWindow(_ items: [WeekItem]) -> [WeekItem] {
        normalized(items + [.window])
    }

    /// The lesson with number `n` (after numbering).
    static func index(ofLesson n: Int, in items: [WeekItem]) -> Int? {
        LessonSchedule.numberItems(items).firstIndex { $0.lesson?.n == n }
    }
}

// MARK: - Subjects (5.2.1)

/// Where a subject is used: a regular-timetable lesson or a change.
enum SubjectUsage: Hashable {
    case week(Weekday, n: Int)
    case change(LocalDay, n: Int)
}

extension LessonSchedule {
    /// Subjects by name (`localizedStandardCompare`, spec §10.1).
    var sortedSubjectKeys: [String] {
        subjects.keys.sorted { lhs, rhs in
            let left = subjects[lhs]?.name ?? lhs
            let right = subjects[rhs]?.name ?? rhs
            let order = left.localizedStandardCompare(right)
            if order != .orderedSame { return order == .orderedAscending }
            return lhs < rhs
        }
    }

    func usages(ofSubject key: String) -> [SubjectUsage] {
        var result: [SubjectUsage] = []
        for day in Weekday.allCases {
            for item in LessonSchedule.numberItems(items(for: day)) {
                if let lesson = item.lesson, lesson.subject == key {
                    result.append(.week(day, n: lesson.n))
                }
            }
        }
        for change in changes.sorted(by: { $0.date < $1.date }) where !change.cancelDay {
            for edit in change.lessons where edit.subject == key {
                result.append(.change(change.date, n: edit.n))
            }
        }
        return result
    }

    /// Key of a new subject: the name itself (lessons written as text are matched by it too).
    func newSubjectKey(for name: String) -> String {
        let base = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let root = base.isEmpty ? "subject" : base
        guard subjects[root] != nil else { return root }
        var index = 2
        while subjects["\(root) \(index)"] != nil {
            index += 1
        }
        return "\(root) \(index)"
    }

    /// Deletes a subject; lessons where it was used keep its name as text.
    mutating func deleteSubject(_ key: String) {
        guard let subject = subjects[key] else { return }
        subjects[key] = nil
        let name = subject.name
        for (day, items) in week {
            week[day] = items.map { (item: WeekItem) -> WeekItem in
                guard case var .lesson(lesson) = item, lesson.subject == key else { return item }
                lesson.subject = name
                return .lesson(lesson)
            }
        }
        changes = changes.map { (change: DayChange) -> DayChange in
            var change = change
            change.lessons = change.lessons.map { (edit: LessonEdit) -> LessonEdit in
                var edit = edit
                if edit.subject == key { edit.subject = name }
                return edit
            }
            return change
        }
    }

    // MARK: Changes

    /// Writes a change for its date (one entry per date); an empty entry is removed.
    mutating func setChange(_ change: DayChange) {
        changes.removeAll { $0.date == change.date }
        if !change.normalizedForSaving().isEmpty {
            changes.append(change)
        }
        changes.sort { $0.date < $1.date }
    }

    mutating func removeChange(on date: LocalDay) {
        changes.removeAll { $0.date == date }
    }

    /// A preset was renamed: changes that use it switch to the new name.
    mutating func renamePresetReferences(from old: String, to new: String) {
        for index in changes.indices where changes[index].bellsPreset == old {
            changes[index].bellsPreset = new
        }
    }

    /// A preset was deleted: changes that used it get a copy of its grid as "custom bells".
    mutating func detachPreset(_ name: String, grid: [Bell]) {
        for index in changes.indices where changes[index].bellsPreset == name {
            changes[index].bellsPreset = nil
            if changes[index].bells == nil {
                changes[index].bells = grid
            }
        }
    }

    func changesUsingPreset(_ name: String) -> [LocalDay] {
        changes.filter { $0.bellsPreset == name && $0.bells == nil && !$0.cancelDay }.map(\.date)
    }
}

// MARK: - Bells (5.2.3)

/// Grid generator: start, lesson length and breaks (spec §5.2.3).
struct BellGenerator: Hashable {
    /// A long break after lesson `after` (by number), `minutes` minutes long.
    struct LongBreak: Hashable {
        var after: Int
        var minutes: Int = 20
    }

    var start = ClockTime(minutes: 8 * 60 + 30)
    var lessonMinutes = 45
    var breakMinutes = 10
    var count = 7 {
        didSet { dropUnreachableBreaks() }
    }
    var firstNumber = 1 {
        didSet { dropUnreachableBreaks() }
    }
    /// Long breaks; lesson numbers do not repeat.
    var longBreaks: [LongBreak] = []

    /// The grid; lessons that don't fit before midnight are dropped.
    func make() -> [Bell] {
        var result: [Bell] = []
        var startMinutes = start.minutes
        for index in 0..<Swift.max(0, count) {
            let n = firstNumber + index
            let endMinutes = startMinutes + Swift.max(1, lessonMinutes)
            guard endMinutes < 24 * 60 else { break }
            result.append(Bell(n: n, start: ClockTime(minutes: startMinutes), end: ClockTime(minutes: endMinutes)))
            let pause = longBreaks.first { $0.after == n }?.minutes ?? breakMinutes
            startMinutes = endMinutes + Swift.max(0, pause)
        }
        return result
    }

    // MARK: Long breaks

    /// Lessons that may be followed by a long break: all but the last.
    var breakableLessons: [Int] {
        guard count > 1 else { return [] }
        return Array(firstNumber..<(firstNumber + count - 1))
    }

    /// Lessons that can be chosen for break `index`: free ones and its own.
    func availableLessons(forBreakAt index: Int) -> [Int] {
        let taken = Set(longBreaks.enumerated().filter { $0.offset != index }.map { $0.element.after })
        return breakableLessons.filter { !taken.contains($0) }
    }

    var canAddLongBreak: Bool {
        !availableLessons(forBreakAt: -1).isEmpty
    }

    /// Adds a break after the nearest free lesson: the first after the second lesson,
    /// the next ones one lesson after the last.
    mutating func addLongBreak(minutes: Int = 20) {
        let free = availableLessons(forBreakAt: -1)
        guard !free.isEmpty else { return }
        let preferred = longBreaks.map(\.after).max().map { $0 + 2 } ?? firstNumber + 1
        let after = free.first { $0 >= preferred } ?? free.last { $0 < preferred } ?? free[0]
        longBreaks.append(LongBreak(after: after, minutes: minutes))
    }

    /// Changes the break's lesson; a number already taken by another break is rejected.
    mutating func setLongBreak(at index: Int, after n: Int) {
        guard longBreaks.indices.contains(index), availableLessons(forBreakAt: index).contains(n) else { return }
        longBreaks[index].after = n
    }

    mutating func setLongBreak(at index: Int, minutes: Int) {
        guard longBreaks.indices.contains(index) else { return }
        longBreaks[index].minutes = Swift.max(0, minutes)
    }

    mutating func removeLongBreaks(atOffsets offsets: IndexSet) {
        longBreaks = longBreaks.enumerated().filter { !offsets.contains($0.offset) }.map { $0.element }
    }

    /// Fewer lessons or shifted numbering: breaks after lessons that no longer exist are removed.
    private mutating func dropUnreachableBreaks() {
        let allowed = Set(breakableLessons)
        var seen = Set<Int>()
        let kept = longBreaks.filter { (item: LongBreak) -> Bool in
            allowed.contains(item.after) && seen.insert(item.after).inserted
        }
        if kept != longBreaks {
            longBreaks = kept
        }
    }
}

enum BellGridEditing {
    /// The next bell after the last one: break and length as before.
    static func appending(_ grid: [Bell]) -> [Bell] {
        let sorted = BellSchedule.sortedGrid(grid)
        guard let last = sorted.last else {
            return BellGenerator(count: 1).make()
        }
        let length = last.end.minutes - last.start.minutes
        var pause = 10
        if sorted.count >= 2 {
            let previous = sorted[sorted.count - 2]
            pause = Swift.max(0, last.start.minutes - previous.end.minutes)
        }
        let start = last.end.minutes + pause
        let end = start + Swift.max(1, length)
        guard end < 24 * 60 else { return sorted }
        return sorted + [Bell(n: last.n + 1, start: ClockTime(minutes: start), end: ClockTime(minutes: end))]
    }

    /// "+ zero period": bell `n = 0` before the first lesson.
    static func addingZero(_ grid: [Bell]) -> [Bell] {
        let sorted = BellSchedule.sortedGrid(grid)
        guard !sorted.contains(where: { $0.n == 0 }) else { return sorted }
        guard let first = sorted.first else {
            return [Bell(n: 0, start: ClockTime(minutes: 8 * 60), end: ClockTime(minutes: 8 * 60 + 40))]
        }
        let length = first.end.minutes - first.start.minutes
        let end = Swift.max(1, first.start.minutes - 10)
        let start = Swift.max(0, end - Swift.max(1, length))
        return [Bell(n: 0, start: ClockTime(minutes: start), end: ClockTime(minutes: end))] + sorted
    }
}

// MARK: - One-day changes (5.2.4)

/// An action on a lesson in the change sheet: "Replace", "Room", "Cancel".
enum LessonChangeCommand: Hashable {
    case replace(subject: String, room: String?)
    case room(String)
    case cancel
}

/// Bells for the change day: regular / preset / custom.
enum DayBellsChoice: Hashable {
    case regular
    case preset(String)
    case custom
}

extension DayChange {
    /// Edits of regular-timetable lessons by number, then added lessons.
    static func sortedEdits(_ edits: [LessonEdit]) -> [LessonEdit] {
        edits.enumerated().sorted { (lhs: (offset: Int, element: LessonEdit), rhs: (offset: Int, element: LessonEdit)) -> Bool in
            let leftAdd = lhs.element.action == .add
            let rightAdd = rhs.element.action == .add
            if leftAdd != rightAdd { return !leftAdd }
            if lhs.element.n != rhs.element.n { return lhs.element.n < rhs.element.n }
            return lhs.offset < rhs.offset
        }.map { $0.element }
    }

    /// An action on lesson `n` for this date only. `added` — the lesson was added by this same change.
    mutating func apply(_ command: LessonChangeCommand, toLesson n: Int, added: Bool) {
        if added, let index = lessons.firstIndex(where: { $0.action == .add && $0.n == n }) {
            switch command {
            case let .replace(subject, room):
                lessons[index].subject = subject
                lessons[index].room = room
            case let .room(room):
                lessons[index].room = room
            case .cancel:
                // Cancelling an added lesson means removing it.
                lessons.remove(at: index)
            }
            return
        }
        let replaced = lessons.first { $0.action == .replace && $0.n == n }
        lessons.removeAll { $0.action != .add && $0.n == n }
        switch command {
        case let .replace(subject, room):
            lessons.append(LessonEdit(action: .replace, n: n, subject: subject, room: room))
        case let .room(room):
            if var replaced {
                replaced.room = room
                lessons.append(replaced)
            } else {
                lessons.append(LessonEdit(action: .room, n: n, room: room))
            }
        case .cancel:
            lessons.append(LessonEdit(action: .cancel, n: n))
        }
        lessons = Self.sortedEdits(lessons)
    }

    /// ↺ — undo the lesson's edits: bring back the regular lesson or remove an added one.
    mutating func revert(lesson n: Int, added: Bool) {
        if added {
            lessons.removeAll { $0.action == .add && $0.n == n }
        } else {
            lessons.removeAll { $0.action != .add && $0.n == n }
        }
    }

    mutating func addLesson(n: Int, subject: String, room: String?, start: ClockTime?, end: ClockTime?) {
        lessons.append(LessonEdit(action: .add, n: n, subject: subject, room: room, start: start, end: end))
        lessons = Self.sortedEdits(lessons)
    }

    var bellsChoice: DayBellsChoice {
        if bells != nil { return .custom }
        if let bellsPreset { return .preset(bellsPreset) }
        return .regular
    }

    /// `regularGrid` — the day's grid without the change; "custom" bells start from it.
    mutating func setBellsChoice(_ choice: DayBellsChoice, presets: [String: [Bell]], regularGrid: [Bell]) {
        switch choice {
        case .regular:
            bells = nil
            bellsPreset = nil
        case let .preset(name):
            bells = nil
            bellsPreset = name
        case .custom:
            guard bells == nil else { return }
            bells = bellsPreset.flatMap { presets[$0] } ?? regularGrid
            bellsPreset = nil
        }
    }

    /// Counters for the badges in the change list.
    var summary: (replaced: Int, cancelled: Int, added: Int) {
        var replaced = 0
        var cancelled = 0
        var added = 0
        for edit in lessons {
            switch edit.action {
            case .replace, .room: replaced += 1
            case .cancel: cancelled += 1
            case .add: added += 1
            }
        }
        return (replaced, cancelled, added)
    }
}
