import SwiftUI

/// The import preview: what's inside, warnings, errors and "Replace" (spec §3.3).
struct ImportView: View {
    let pending: PendingImport

    @EnvironmentObject private var model: ScheduleModel
    @Environment(\.dismiss) private var dismiss

    @State private var result: ImportResult?
    @State private var askAboutChanges = false
    @State private var saveError: String?

    var body: some View {
        NavigationStack {
            List {
                if let readError = pending.readError {
                    Section {
                        Label {
                            Text(verbatim: readError)
                        } icon: {
                            Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
                        }
                    } header: {
                        Text("Can't read the file")
                    }
                } else if let result {
                    content(result)
                } else {
                    ProgressView()
                }

                if let saveError {
                    Section {
                        Text(verbatim: saveError).foregroundStyle(.red)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Import")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Replace", action: replaceTapped)
                        .disabled(!(result?.canImport ?? false))
                }
            }
            .confirmationDialog(
                "There are changes in the app",
                isPresented: $askAboutChanges,
                titleVisibility: .visible
            ) {
                Button("Keep my changes") { apply(strategy: .keepMine) }
                Button("Take changes from the file") { apply(strategy: .takeFromFile) }
                Button("Delete all changes", role: .destructive) { apply(strategy: .deleteAll) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("“Keep my changes” moves the changes made in the app into the new file; if dates match, yours win.")
            }
        }
        .onAppear {
            guard result == nil, pending.readError == nil else { return }
            result = model.analyze(pending.data)
        }
    }

    @ViewBuilder
    private func content(_ result: ImportResult) -> some View {
        Section {
            LabeledContent("File") {
                Text(verbatim: pending.fileName)
            }
            if let file = result.file {
                LabeledContent("Type", value: typeTitle(file))
                if let title = fileTitle(file) {
                    LabeledContent("Title") { Text(verbatim: title) }
                }
                ForEach(ScheduleImporter.summary(of: file), id: \.self) { line in
                    Text(verbatim: line)
                }
            }
        } footer: {
            if result.canImport {
                Text(replaceFooter(result.file))
            }
        }

        if !result.errors.isEmpty {
            Section {
                ForEach(result.errors) { issue in
                    IssueRow(issue: issue)
                }
            } header: {
                Text("Errors")
            } footer: {
                Text("Fix the file and import it again. Nothing has been changed.")
            }
        }

        if !result.warnings.isEmpty {
            Section {
                ForEach(result.warnings) { issue in
                    IssueRow(issue: issue)
                }
            } header: {
                Text("Warnings")
            } footer: {
                Text("You can import the file anyway.")
            }
        }
    }

    private func typeTitle(_ file: ImportedFile) -> String {
        switch file {
        case .bells: return String(localized: "Bells and calendar")
        case .lessons: return String(localized: "Lessons")
        }
    }

    private func fileTitle(_ file: ImportedFile) -> String? {
        switch file {
        case let .bells(bells): return bells.title
        case let .lessons(lessons): return lessons.title
        }
    }

    private func replaceFooter(_ file: ImportedFile?) -> String {
        switch file {
        case .bells: return String(localized: "“Replace” overwrites the current bells. The previous version goes to History.")
        case .lessons: return String(localized: "“Replace” overwrites the current lessons. The previous version goes to History.")
        case nil: return ""
        }
    }

    private func replaceTapped() {
        guard let file = result?.file else { return }
        if case .lessons = file, model.hasExistingChanges {
            askAboutChanges = true
        } else {
            apply(strategy: .keepMine)
        }
    }

    private func apply(strategy: ChangesMergeStrategy) {
        guard let file = result?.file else { return }
        do {
            try model.apply(file, strategy: strategy)
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }
}

private struct IssueRow: View {
    let issue: ImportIssue

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                if !issue.path.isEmpty {
                    Text(verbatim: issue.path)
                        .font(.footnote.monospaced())
                        .foregroundStyle(.secondary)
                }
                Text(verbatim: issue.message)
            }
            .textSelection(.enabled)
        } icon: {
            Image(systemName: issue.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(issue.severity == .error ? Color.red : Color.orange)
        }
    }
}
