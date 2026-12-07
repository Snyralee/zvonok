import XCTest

/// Storage, version history, removal of old changes and merging on a repeated import.
final class ScheduleStoreTests: XCTestCase {
    private var directory: URL!
    private var store: ScheduleStore!
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("zvonok-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        store = ScheduleStore(baseURL: directory)
        store.now = { [unowned self] in
            clock = clock.addingTimeInterval(60)
            return clock
        }
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testSaveAndLoad() throws {
        try store.save(Fixtures.bells, source: .import)
        try store.save(Fixtures.lessons(), source: .import)
        XCTAssertEqual(store.loadBells(), Fixtures.bells)
        XCTAssertEqual(store.loadLessons(), Fixtures.lessons())
        XCTAssertNotNil(store.meta.bells.importedAt)
        XCTAssertNil(store.meta.bells.editedAt)

        try store.save(Fixtures.bells, source: .editor)
        XCTAssertNotNil(store.meta.bells.editedAt)
    }

    func testHistoryKeepsLast20Versions() throws {
        var bells = Fixtures.bells
        for index in 0..<25 {
            bells.title = "v\(index)"
            try store.save(bells, source: .import)
        }
        let history = store.history(.bells)
        XCTAssertEqual(history.count, 20)
        // The newest version in the history is the second-to-last saved one.
        let newest = try XCTUnwrap(history.first)
        XCTAssertEqual(ScheduleImporter.loadBells(try Data(contentsOf: newest.url))?.title, "v23")
        XCTAssertTrue(store.history(.lessons).isEmpty)
    }

    func testRestoreFromHistory() throws {
        var bells = Fixtures.bells
        bells.title = "old"
        try store.save(bells, source: .import)
        bells.title = "new"
        try store.save(bells, source: .import)

        let old = try XCTUnwrap(store.history(.bells).first)
        try store.restore(old)
        XCTAssertEqual(store.loadBells()?.title, "old")
        // The current "new" went into the history.
        XCTAssertEqual(ScheduleImporter.loadBells(try Data(contentsOf: try XCTUnwrap(store.history(.bells).first).url))?.title, "new")
    }

    func testPruneOldChangesOnLaunch() throws {
        try store.save(Fixtures.lessons(changes: #"""
        [ { "date": "2026-10-01", "cancelDay": true }, { "date": "2026-12-14", "cancelDay": true } ]
        """#), source: .import)
        XCTAssertEqual(try store.pruneOldChanges(today: Fixtures.day("2026-12-05")), 1)
        XCTAssertEqual(store.loadLessons()?.changes.map(\.date.description), ["2026-12-14"])
        XCTAssertEqual(try store.pruneOldChanges(today: Fixtures.day("2026-12-05")), 0)
    }

    /// Spec §9: merging changes on a repeated import — all three dialog options.
    func testReimportLessonsWithAllThreeStrategies() throws {
        let mine = #"[ { "date": "2026-12-14", "cancelDay": true }, { "date": "2026-12-15", "bellsPreset": "Сокращённый" } ]"#
        let incoming = Fixtures.lessons(changes: #"[ { "date": "2026-12-15", "cancelDay": true }, { "date": "2026-12-16", "cancelDay": true } ]"#)

        try store.save(Fixtures.lessons(changes: mine), source: .import)
        try store.importLessons(incoming, strategy: .keepMine)
        let kept = try XCTUnwrap(store.loadLessons())
        XCTAssertEqual(kept.changes.map(\.date.description), ["2026-12-14", "2026-12-15", "2026-12-16"])
        XCTAssertEqual(kept.change(on: Fixtures.day("2026-12-15"))?.bellsPreset, "Сокращённый")

        try store.save(Fixtures.lessons(changes: mine), source: .import)
        try store.importLessons(incoming, strategy: .takeFromFile)
        XCTAssertEqual(store.loadLessons()?.changes, incoming.changes)

        try store.save(Fixtures.lessons(changes: mine), source: .import)
        try store.importLessons(incoming, strategy: .deleteAll)
        XCTAssertEqual(store.loadLessons()?.changes, [])
    }

    func testStoredFileIsTheSameJSONAsExport() throws {
        let lessons = Fixtures.lessons(changes: #"[ { "date": "2026-12-14", "lessons": [ { "n": 6, "action": "cancel" } ] } ]"#)
        try store.save(lessons, source: .editor)
        let stored = try XCTUnwrap(store.data(for: .lessons))
        XCTAssertEqual(String(decoding: stored, as: UTF8.self), JSONWriter.write(lessons.jsonValue))
        // Save → export → import: the same model.
        let reimported = ScheduleImporter.analyze(stored, currentBells: Fixtures.bells, currentLessons: nil, symbolExists: { _ in true })
        XCTAssertEqual(reimported.errors.map(\.text), [])
        XCTAssertEqual(reimported.file, .lessons(lessons))
    }

    func testDeleteAll() throws {
        try store.save(Fixtures.bells, source: .import)
        try store.save(Fixtures.lessons(), source: .import)
        try store.deleteAll()
        XCTAssertNil(store.loadBells())
        XCTAssertNil(store.loadLessons())
        XCTAssertEqual(store.history(.bells).count, 1, "удалённая версия остаётся в истории")
    }
}
