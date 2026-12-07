import SwiftUI

/// "Settings → Data → History" (spec §3.3): the last 20 versions of each file and restoring.
struct HistoryView: View {
    @EnvironmentObject private var model: ScheduleModel
    @State private var entries: [ScheduleFileKind: [HistoryEntry]] = [:]
    @State private var pending: HistoryEntry?
    @State private var errorText: String?

    var body: some View {
        List {
            ForEach(ScheduleFileKind.allCases) { (kind: ScheduleFileKind) in
                Section {
                    let list = entries[kind] ?? []
                    if list.isEmpty {
                        Text("No saved versions")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(list) { (entry: HistoryEntry) in
                        Button {
                            pending = entry
                        } label: {
                            HistoryRow(entry: entry)
                        }
                        .foregroundStyle(.primary)
                    }
                } header: {
                    Text(kind == .bells ? LocalizedStringKey("Bells") : LocalizedStringKey("Lessons"))
                }
            }

            if let errorText {
                Section {
                    Text(verbatim: errorText)
                        .foregroundStyle(.red)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .confirmationDialog(
            "Restore this version?",
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            titleVisibility: .visible,
            presenting: pending
        ) { (entry: HistoryEntry) in
            Button("Restore") { restore(entry) }
            Button("Cancel", role: .cancel) {}
        } message: { (_: HistoryEntry) in
            Text("The current version will be saved to History first.")
        }
    }

    private func load() {
        var result: [ScheduleFileKind: [HistoryEntry]] = [:]
        for kind in ScheduleFileKind.allCases {
            result[kind] = model.history(kind).map(HistoryEntry.init)
        }
        entries = result
    }

    private func restore(_ entry: HistoryEntry) {
        do {
            try model.restore(entry.item)
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
        load()
    }
}

/// A file version with a caption: the title and what's inside.
struct HistoryEntry: Identifiable {
    let item: HistoryItem
    let title: String?
    let summary: String?

    var id: URL { item.id }

    init(_ item: HistoryItem) {
        self.item = item
        let data = try? Data(contentsOf: item.url)
        switch item.kind {
        case .bells:
            let bells = data.flatMap(ScheduleImporter.loadBells)
            title = bells?.title
            summary = bells.map { L10n.bells($0.bells.count) }
        case .lessons:
            let lessons = data.flatMap(ScheduleImporter.loadLessons)
            title = lessons?.title
            summary = lessons.flatMap { ScheduleImporter.summary(of: .lessons($0)).first }
        }
    }
}

private struct HistoryRow: View {
    let entry: HistoryEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: entry.item.savedAt.formatted(date: .abbreviated, time: .shortened))
            let details = [entry.title, entry.summary].compactMap { $0 }.filter { !$0.isEmpty }
            if !details.isEmpty {
                Text(verbatim: details.joined(separator: " · "))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
