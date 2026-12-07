import Foundation

/// An import error or warning with the path to the field (spec §3.3).
struct ImportIssue: Hashable, Identifiable {
    enum Severity: Hashable {
        /// Blocks the import.
        case error
        /// Shown; the import is allowed.
        case warning
    }

    enum Kind: Hashable {
        // Syntax and structure
        case invalidJSON(line: Int, column: Int, reason: JSONParseError.Reason)
        case rootNotObject
        case missingType
        case unknownType(String)
        case unsupportedVersion(Int)
        case missingField
        case expectedString
        case expectedObject
        case expectedArray
        case expectedBool
        case expectedInteger
        case emptyValue
        case invalidLessonNumber
        case invalidTime(String)
        case invalidDate(String)
        // Bells
        case startNotBeforeEnd(start: String, end: String)
        case bellOverlap(start: String, previousEnd: String)
        case bellNumberOrder(n: Int, previous: Int)
        case emptyGrid
        // Calendar and week
        case unknownWeekday(String)
        case holidayNeedsDates
        case dateRangeReversed(from: String, to: String)
        case duplicateLessonNumber(Int)
        // Changes
        case duplicateChangeDate(String)
        case unknownPreset(String)
        case unknownAction(String)
        case lessonNotInDay(Int)
        case addNeedsTime(Int)
        case addOverlaps(n: Int, other: Int)
        case needsStartAndEnd
        // Warnings
        case lessonWithoutBell(Int)
        case unknownSymbol(String)
        case unknownSubject(String)
        case noteIgnored
        case bellsNotImported
        case shortTooLong(String)
    }

    var severity: Severity
    /// Path to the field: `week.tue[3]`, `bells[2].start`. Empty — the whole file.
    var path: String
    var kind: Kind

    var id: String { "\(severity)|\(path)|\(kind)" }

    static func error(_ path: String, _ kind: Kind) -> ImportIssue {
        ImportIssue(severity: .error, path: path, kind: kind)
    }

    static func warning(_ path: String, _ kind: Kind) -> ImportIssue {
        ImportIssue(severity: .warning, path: path, kind: kind)
    }

    /// The display string: `path: message` in the interface language.
    var text: String {
        path.isEmpty ? message : "\(path): \(message)"
    }

    var message: String {
        switch kind {
        case let .invalidJSON(line, column, reason):
            let detail = Self.describe(reason)
            return L10n.text("Invalid JSON at line \(line), column \(column): \(detail)")
        case .rootNotObject:
            return L10n.text("The file must contain a JSON object { … }")
        case .missingType:
            return L10n.text("Field “type” is missing: it must be “bells” or “lessons”")
        case let .unknownType(type):
            return L10n.text("Unknown file type “\(type)”: it must be “bells” or “lessons”")
        case let .unsupportedVersion(version):
            return L10n.text("Unsupported schema version \(version), only 1 is supported")
        case .missingField:
            return L10n.text("Required field is missing")
        case .expectedString:
            return L10n.text("Must be a string")
        case .expectedObject:
            return L10n.text("Must be an object { … }")
        case .expectedArray:
            return L10n.text("Must be a list [ … ]")
        case .expectedBool:
            return L10n.text("Must be true or false")
        case .expectedInteger:
            return L10n.text("Must be a whole number")
        case .emptyValue:
            return L10n.text("Must not be empty")
        case .invalidLessonNumber:
            return L10n.text("Lesson number must be a whole number ≥ 0")
        case let .invalidTime(value):
            return L10n.text("Invalid time “\(value)”: use HH:mm, e.g. 08:50")
        case let .invalidDate(value):
            return L10n.text("Invalid date “\(value)”: use YYYY-MM-DD, e.g. 2026-12-14")
        case let .startNotBeforeEnd(start, end):
            return L10n.text("Start \(start) must be earlier than end \(end)")
        case let .bellOverlap(start, previousEnd):
            return L10n.text("Start time \(start) is earlier than the end of the previous lesson \(previousEnd)")
        case let .bellNumberOrder(n, previous):
            return L10n.text("Lesson number \(n) must be greater than the previous one (\(previous))")
        case .emptyGrid:
            return L10n.text("The bell schedule is empty")
        case let .unknownWeekday(key):
            return L10n.text("Unknown day “\(key)”: use mon, tue, wed, thu, fri, sat, sun")
        case .holidayNeedsDates:
            return L10n.text("Specify either “date” or both “from” and “to”")
        case let .dateRangeReversed(from, to):
            return L10n.text("Start date \(from) is later than end date \(to)")
        case let .duplicateLessonNumber(n):
            return L10n.text("Lesson \(n) appears more than once in this day")
        case let .duplicateChangeDate(date):
            return L10n.text("There is already a change for \(date): one record per date")
        case let .unknownPreset(name):
            return L10n.text("Bell preset “\(name)” not found in bells.json presets")
        case let .unknownAction(action):
            return L10n.text("Unknown action “\(action)”: use replace, room, cancel or add")
        case let .lessonNotInDay(n):
            return L10n.text("There is no lesson \(n) on this day in the main schedule")
        case let .addNeedsTime(n):
            return L10n.text("There is no bell for lesson \(n) on this day: specify “start” and “end”")
        case let .addOverlaps(n, other):
            return L10n.text("Added lesson \(n) overlaps lesson \(other)")
        case .needsStartAndEnd:
            return L10n.text("Specify both “start” and “end”")
        case let .lessonWithoutBell(n):
            return L10n.text("Lesson \(n) has no bell in the bell schedule and won't be shown")
        case let .unknownSymbol(name):
            return L10n.text("Unknown SF Symbol “\(name)”: the tile will show the short name")
        case let .unknownSubject(name):
            return L10n.text("Subject “\(name)” not found in subjects; it will be shown as a name")
        case .noteIgnored:
            return L10n.text("The “note” field in changes is not used")
        case .bellsNotImported:
            return L10n.text("Bells haven't been imported yet: lesson times and presets weren't checked")
        case let .shortTooLong(short):
            return L10n.text("“short” should be 1–2 characters: “\(short)”")
        }
    }

    static func describe(_ reason: JSONParseError.Reason) -> String {
        switch reason {
        case let .unexpectedCharacter(character):
            return L10n.text("unexpected character “\(character)”")
        case .unexpectedEnd:
            return L10n.text("the file ends too early")
        case .unterminatedString:
            return L10n.text("a string is not closed with a quote")
        case .invalidEscape:
            return L10n.text("invalid escape sequence")
        case .invalidNumber:
            return L10n.text("invalid number")
        case .invalidUTF8:
            return L10n.text("text is not in UTF-8")
        case .trailingData:
            return L10n.text("extra text after the end of JSON")
        }
    }
}
