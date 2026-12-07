import SwiftUI
import UIKit

/// "Subjects" (spec §5.2.1): list, adding, editing, deleting with a list of where the subject is used.
struct SubjectsEditorView: View {
    @StateObject private var session: EditorSession
    @State private var editing: SubjectDraft?
    @State private var pendingDelete: String?

    init(model: ScheduleModel) {
        _session = StateObject(wrappedValue: EditorSession(model: model))
    }

    var body: some View {
        let keys = session.lessons.sortedSubjectKeys
        List {
            EditorErrorsSection(session: session)

            Section {
                if keys.isEmpty {
                    Text("No subjects yet. Lessons can also use just a name.")
                        .foregroundStyle(.secondary)
                }
                ForEach(keys, id: \.self) { (key: String) in
                    let subject = session.lessons.subjects[key] ?? Subject(name: key)
                    Button {
                        editing = SubjectDraft(key: key, subject: subject)
                    } label: {
                        SubjectRow(subject: subject, issues: session.issues(inLessons: "subjects.\(key)"))
                    }
                    .foregroundStyle(.primary)
                    .swipeActions {
                        Button {
                            requestDelete(key)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .tint(.red)
                    }
                }
            } footer: {
                Text("The short label (1–2 characters) or the icon is shown on the tile in the large widget. The room is used when a lesson has none.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Subjects")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    editing = SubjectDraft(key: nil, subject: Subject(name: ""))
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel(Text("Add subject"))
            }
        }
        .modifier(EditorToolbar(session: session))
        .sheet(item: $editing) { (draft: SubjectDraft) in
            SubjectEditorSheet(draft: draft) { (subject: Subject) in
                apply(subject, key: draft.key)
            }
        }
        .confirmationDialog(
            "Delete the subject?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { (shown: Bool) in if !shown { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { (key: String) in
            Button("Delete", role: .destructive) {
                withAnimation { session.lessons.deleteSubject(key) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { (key: String) in
            Text(verbatim: usageMessage(key))
        }
    }

    private func apply(_ subject: Subject, key: String?) {
        withAnimation {
            if let key {
                session.lessons.subjects[key] = subject
            } else {
                let newKey = session.lessons.newSubjectKey(for: subject.name)
                session.lessons.subjects[newKey] = subject
            }
        }
    }

    private func requestDelete(_ key: String) {
        if session.lessons.usages(ofSubject: key).isEmpty {
            withAnimation { session.lessons.deleteSubject(key) }
        } else {
            pendingDelete = key
        }
    }

    /// "Used in: Mon · 3, Wed · 2, Dec 14 · 6. These lessons will keep the name “Physics” as text".
    private func usageMessage(_ key: String) -> String {
        let calendar = Calendar.autoupdatingCurrent
        let places = session.lessons.usages(ofSubject: key).map { (usage: SubjectUsage) -> String in
            switch usage {
            case let .week(day, n):
                return "\(AppDates.weekdayName(day, short: true)) · \(n)"
            case let .change(date, n):
                return "\(AppDates.dayMonth(date, calendar: calendar)) · \(n)"
            }
        }
        let name = session.lessons.subjects[key]?.name ?? key
        return L10n.text("Used in: \(places.joined(separator: ", ")). These lessons will keep “\(name)” as plain text.")
    }
}

struct SubjectDraft: Identifiable {
    let id = UUID()
    /// `nil` — a new subject.
    var key: String?
    var subject: Subject
}

private struct SubjectRow: View {
    let subject: Subject
    let issues: [ImportIssue]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                SubjectTile(subject: subject, title: subject.name)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: subject.name)
                    if let teacher = subject.teacher {
                        Text(verbatim: teacher)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 6)
                if let room = subject.room {
                    Text(verbatim: room)
                        .foregroundStyle(.secondary)
                }
            }
            IssueLines(issues: issues)
        }
    }
}

/// The subject sheet: name, short label, icon, room, teacher.
private struct SubjectEditorSheet: View {
    let isNew: Bool
    let onDone: (Subject) -> Void
    @State private var subject: Subject
    @Environment(\.dismiss) private var dismiss

    init(draft: SubjectDraft, onDone: @escaping (Subject) -> Void) {
        isNew = draft.key == nil
        self.onDone = onDone
        _subject = State(initialValue: draft.subject)
    }

    var body: some View {
        let nameIsEmpty = subject.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        SubjectTile(subject: subject, title: subject.name, size: 34)
                        TextField("Name", text: $subject.name)
                    }
                    TextField("Short label (1–2 characters)", text: $subject.short.orEmpty)
                } footer: {
                    if (subject.short ?? "").count > 2 {
                        Text("Only 1–2 characters fit on the tile.")
                    }
                }

                Section {
                    SymbolGrid(selection: $subject.symbol)
                } header: {
                    Text("Icon")
                }

                Section {
                    TextField("Default room", text: $subject.room.orEmpty)
                    TextField("Teacher", text: $subject.teacher.orEmpty)
                } footer: {
                    Text("Rooms are optional. A room set for a lesson wins over the default one.")
                }
            }
            .navigationTitle(isNew ? LocalizedStringKey("New subject") : LocalizedStringKey("Subject"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done (button)") {
                        onDone(subject)
                        dismiss()
                    }
                    .disabled(nameIsEmpty)
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

/// A grid of ~40 suitable SF Symbols and "no icon" (spec §5.2.1).
private struct SymbolGrid: View {
    @Binding var selection: String?

    static let candidates = [
        "function", "x.squareroot", "sum", "percent", "plus.forwardslash.minus", "triangle",
        "atom", "flask", "testtube.2", "leaf", "globe.europe.africa", "map",
        "book", "book.closed", "text.book.closed", "character.book.closed", "books.vertical", "pencil",
        "doc.text", "text.quote", "character.bubble", "bubble.left.and.bubble.right", "music.note", "paintpalette",
        "paintbrush", "theatermasks", "camera", "figure.run", "sportscourt", "soccerball",
        "dumbbell", "heart", "cross.case", "brain.head.profile", "desktopcomputer", "keyboard",
        "cpu", "hammer", "wrench.and.screwdriver", "building.columns", "flag", "scroll",
        "person.3", "lightbulb", "graduationcap", "star",
    ]

    static let available: [String] = candidates.filter { UIImage(systemName: $0) != nil }

    var body: some View {
        var symbols = Self.available
        if let selection, !symbols.contains(selection) {
            symbols.insert(selection, at: 0)
        }
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
            cell(nil)
            ForEach(symbols, id: \.self) { (symbol: String) in
                cell(symbol)
            }
        }
        .padding(.vertical, 6)
    }

    private func cell(_ symbol: String?) -> some View {
        let isSelected = selection == symbol
        return Button {
            selection = symbol
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.tertiarySystemFill)))
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 17))
                } else {
                    Image(systemName: "nosign")
                        .font(.system(size: 15))
                }
            }
            .frame(height: 40)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(symbol.map { Text(verbatim: $0) } ?? Text("No icon"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
