import Foundation

/// What to do with changes when `lessons.json` is imported again (spec §3.3).
enum ChangesMergeStrategy: String, CaseIterable, Identifiable {
    /// Default: changes from the app move into the new file; on equal dates mine win.
    case keepMine
    /// Take the changes from the file.
    case takeFromFile
    /// Delete all changes.
    case deleteAll

    var id: String { rawValue }
}

enum ChangesMerge {
    static func merge(mine: [DayChange], file: [DayChange], strategy: ChangesMergeStrategy) -> [DayChange] {
        switch strategy {
        case .keepMine:
            let myDates = Set(mine.map(\.date))
            let merged = mine + file.filter { !myDates.contains($0.date) }
            return merged.sorted { $0.date < $1.date }
        case .takeFromFile:
            return file
        case .deleteAll:
            return []
        }
    }

    /// Changes for past dates older than 30 days are removed (spec §3.2.1).
    static let retentionDays = 30

    static func pruned(_ changes: [DayChange], today: LocalDay) -> [DayChange] {
        let limit = today.adding(days: -retentionDays)
        return changes.filter { $0.date >= limit }
    }
}

/// Which of the two files.
enum ScheduleFileKind: String, CaseIterable, Codable, Identifiable {
    case bells
    case lessons

    var id: String { rawValue }
    var fileName: String { rawValue + ".json" }
}

/// Where a file version came from.
enum ScheduleSaveSource: String, Codable {
    case `import`
    case editor
    case restore
    case maintenance
}

/// Import and edit dates for the status row in Settings.
struct ScheduleFileStatus: Codable, Hashable {
    var importedAt: Date?
    var editedAt: Date?
}

struct ScheduleMeta: Codable, Hashable {
    var bells = ScheduleFileStatus()
    var lessons = ScheduleFileStatus()

    subscript(kind: ScheduleFileKind) -> ScheduleFileStatus {
        get { kind == .bells ? bells : lessons }
        set {
            if kind == .bells { bells = newValue } else { lessons = newValue }
        }
    }
}

/// A file version in the history.
struct HistoryItem: Hashable, Identifiable {
    var kind: ScheduleFileKind
    var url: URL
    var savedAt: Date

    var id: URL { url }
}

/// Schedule storage in the App Group (spec §3.3, "Storage" and "Version history").
///
/// The source of truth is `bells.json` and `lessons.json` in canonical form.
/// Before each overwrite the previous version goes to `history/<kind>/`;
/// the last 20 versions of each file are kept.
final class ScheduleStore {
    static let historyLimit = 20
    static let metaFileName = "schedule-meta.json"

    static let shared = ScheduleStore(baseURL: AppGroup.containerURL)

    let baseURL: URL?
    private let fileManager = FileManager.default
    /// Replaced in tests.
    var now: () -> Date = { Date() }

    init(baseURL: URL?) {
        self.baseURL = baseURL
    }

    var isAvailable: Bool { baseURL != nil }

    // MARK: - Reading

    func loadBells() -> BellSchedule? {
        data(for: .bells).flatMap(ScheduleImporter.loadBells)
    }

    func loadLessons() -> LessonSchedule? {
        data(for: .lessons).flatMap(ScheduleImporter.loadLessons)
    }

    func data(for kind: ScheduleFileKind) -> Data? {
        guard let url = url(for: kind) else { return nil }
        return try? Data(contentsOf: url)
    }

    func url(for kind: ScheduleFileKind) -> URL? {
        baseURL?.appendingPathComponent(kind.fileName)
    }

    var meta: ScheduleMeta {
        guard let baseURL,
              let data = try? Data(contentsOf: baseURL.appendingPathComponent(Self.metaFileName))
        else { return ScheduleMeta() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(ScheduleMeta.self, from: data)) ?? ScheduleMeta()
    }

    // MARK: - Writing

    func save(_ bells: BellSchedule, source: ScheduleSaveSource) throws {
        try write(JSONWriter.data(bells.jsonValue), kind: .bells, source: source)
    }

    func save(_ lessons: LessonSchedule, source: ScheduleSaveSource) throws {
        try write(JSONWriter.data(lessons.jsonValue), kind: .lessons, source: source)
    }

    /// Import of `lessons.json` with the chosen fate of the changes.
    func importLessons(_ incoming: LessonSchedule, strategy: ChangesMergeStrategy) throws {
        var lessons = incoming
        let mine = loadLessons()?.changes ?? []
        lessons.changes = ChangesMerge.merge(mine: mine, file: incoming.changes, strategy: strategy)
        try save(lessons, source: .import)
    }

    /// Removes changes older than 30 days. Called at app launch.
    @discardableResult
    func pruneOldChanges(today: LocalDay) throws -> Int {
        guard var lessons = loadLessons() else { return 0 }
        let kept = ChangesMerge.pruned(lessons.changes, today: today)
        let removed = lessons.changes.count - kept.count
        guard removed > 0 else { return 0 }
        lessons.changes = kept
        try save(lessons, source: .maintenance)
        return removed
    }

    func deleteAll() throws {
        guard let baseURL else { throw AppGroupStore.StoreError.noAppGroup }
        for kind in ScheduleFileKind.allCases {
            try archiveCurrent(kind)
            let url = baseURL.appendingPathComponent(kind.fileName)
            if fileManager.fileExists(atPath: url.path) {
                try fileManager.removeItem(at: url)
            }
        }
        try? fileManager.removeItem(at: baseURL.appendingPathComponent(Self.metaFileName))
    }

    private func write(_ data: Data, kind: ScheduleFileKind, source: ScheduleSaveSource) throws {
        guard let baseURL else { throw AppGroupStore.StoreError.noAppGroup }
        if source != .maintenance {
            try archiveCurrent(kind)
        }
        try data.write(to: baseURL.appendingPathComponent(kind.fileName), options: .atomic)

        var meta = self.meta
        switch source {
        case .import, .restore: meta[kind].importedAt = now()
        case .editor: meta[kind].editedAt = now()
        case .maintenance: break
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(meta).write(to: baseURL.appendingPathComponent(Self.metaFileName), options: .atomic)
    }

    // MARK: - History

    private func historyDirectory(_ kind: ScheduleFileKind) -> URL? {
        baseURL?.appendingPathComponent("history", isDirectory: true).appendingPathComponent(kind.rawValue, isDirectory: true)
    }

    /// Puts the current file version into the history and keeps the last 20.
    private func archiveCurrent(_ kind: ScheduleFileKind) throws {
        guard let current = data(for: kind), let directory = historyDirectory(kind) else { return }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let stamp = Int64((now().timeIntervalSince1970 * 1000).rounded())
        var url = directory.appendingPathComponent("\(stamp).json")
        var suffix = 1
        while fileManager.fileExists(atPath: url.path) {
            url = directory.appendingPathComponent("\(stamp)-\(suffix).json")
            suffix += 1
        }
        try current.write(to: url, options: .atomic)

        let items = history(kind)
        if items.count > Self.historyLimit {
            for item in items.dropFirst(Self.historyLimit) {
                try? fileManager.removeItem(at: item.url)
            }
        }
    }

    /// File versions, newest first.
    func history(_ kind: ScheduleFileKind) -> [HistoryItem] {
        guard let directory = historyDirectory(kind),
              let names = try? fileManager.contentsOfDirectory(atPath: directory.path)
        else { return [] }
        let items: [(HistoryItem, String)] = names.compactMap { (name: String) -> (HistoryItem, String)? in
            guard name.hasSuffix(".json") else { return nil }
            let base = String(name.dropLast(5))
            let stampText = base.split(separator: "-").first.map(String.init) ?? base
            guard let stamp = Int64(stampText) else { return nil }
            let item = HistoryItem(kind: kind, url: directory.appendingPathComponent(name), savedAt: Date(timeIntervalSince1970: Double(stamp) / 1000))
            return (item, name)
        }
        return items.sorted { lhs, rhs in
            if lhs.0.savedAt != rhs.0.savedAt { return lhs.0.savedAt > rhs.0.savedAt }
            return lhs.1.localizedStandardCompare(rhs.1) == .orderedDescending
        }.map(\.0)
    }

    /// Restores the chosen version (the current one goes into the history).
    func restore(_ item: HistoryItem) throws {
        let data = try Data(contentsOf: item.url)
        try write(data, kind: item.kind, source: .restore)
    }
}
