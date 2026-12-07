import SwiftUI
import UIKit

/// A draft of an editor section (spec §5.2): edits pile up here, "Save" writes the files,
/// "Cancel" rolls back. Before saving — the same check as on import.
@MainActor
final class EditorSession: ObservableObject {
    @Published var bells: BellSchedule {
        didSet { validate() }
    }
    @Published var lessons: LessonSchedule {
        didSet { validate() }
    }
    @Published private(set) var bellsIssues: [ImportIssue] = []
    @Published private(set) var lessonsIssues: [ImportIssue] = []
    /// Lessons in the form the import checked them (error paths point here).
    @Published private(set) var normalizedLessons: LessonSchedule
    @Published var showErrors = false
    @Published var saveError: String?

    private var originalBells: BellSchedule
    private var originalLessons: LessonSchedule
    private let model: ScheduleModel

    init(model: ScheduleModel) {
        let bells = model.bells ?? BellSchedule(title: nil, bells: [])
        let lessons = model.lessons ?? LessonSchedule()
        self.model = model
        self.bells = bells
        self.lessons = lessons
        self.originalBells = bells
        self.originalLessons = lessons
        self.normalizedLessons = lessons.normalizedForSaving()
        validate()
    }

    var bellsChanged: Bool { bells != originalBells }
    var lessonsChanged: Bool { lessons != originalLessons }
    var hasChanges: Bool { bellsChanged || lessonsChanged }

    /// Whether there are bells to check lessons against (file or draft).
    var hasBells: Bool { model.bells != nil || bellsChanged }
    var hasSavedData: Bool { model.hasData }

    /// Errors that block saving: only in the files that will be written.
    var blockingErrors: [ImportIssue] {
        (bellsChanged ? bellsIssues.errorsOnly : []) + (lessonsChanged ? lessonsIssues.errorsOnly : [])
    }

    func issues(inBells path: String) -> [ImportIssue] { bellsIssues.at(path) }
    func issues(inLessons path: String) -> [ImportIssue] { lessonsIssues.at(path) }

    /// Path of the change entry for a date: `changes[3]`.
    func changePath(for date: LocalDay) -> String? {
        EditorValidation.changePath(for: date, in: normalizedLessons)
    }

    func validate() {
        let checkedBells = bells.normalizedForSaving()
        bellsIssues = EditorValidation.issues(bells: checkedBells)
        let checkedLessons = lessons.normalizedForSaving()
        normalizedLessons = checkedLessons
        lessonsIssues = EditorValidation.issues(lessons: checkedLessons, bells: hasBells ? checkedBells : nil)
    }

    @discardableResult
    func save() -> Bool {
        validate()
        guard blockingErrors.isEmpty else {
            showErrors = true
            return false
        }
        guard hasChanges else { return true }
        do {
            try model.saveFromEditor(
                bells: bellsChanged ? bells.normalizedForSaving() : nil,
                lessons: lessonsChanged ? normalizedLessons : nil
            )
        } catch {
            saveError = error.localizedDescription
            return false
        }
        let savedBells = model.bells ?? bells
        let savedLessons = model.lessons ?? lessons
        originalBells = savedBells
        originalLessons = savedLessons
        bells = savedBells
        lessons = savedLessons
        showErrors = false
        return true
    }

    func revert() {
        bells = originalBells
        lessons = originalLessons
        showErrors = false
    }
}

// MARK: - The "Cancel / Save" bar

/// Draft buttons with roles (spec §5.3): on iOS 26 the system draws ✕ and ✓.
/// On a section's root screen "Back" is hidden while there are unsaved edits.
struct EditorToolbar: ViewModifier {
    @ObservedObject var session: EditorSession
    var isRoot = true

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(isRoot && session.hasChanges)
            .toolbar {
                if isRoot && session.hasChanges {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            withAnimation { session.revert() }
                        }
                    }
                }
                if session.hasChanges {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            withAnimation { _ = session.save() }
                        }
                    }
                }
            }
            .alert("Can't save", isPresented: Binding(
                get: { session.saveError != nil },
                set: { (shown: Bool) in if !shown { session.saveError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: session.saveError ?? "")
            }
    }
}

/// Summary of errors after a failed "Save"; they are also shown at the fields.
struct EditorErrorsSection: View {
    @ObservedObject var session: EditorSession

    var body: some View {
        let errors = session.blockingErrors
        if session.showErrors && !errors.isEmpty {
            Section {
                ForEach(errors) { (issue: ImportIssue) in
                    Label {
                        Text(verbatim: issue.text)
                    } icon: {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundStyle(.red)
                    }
                    .font(.footnote)
                }
            } header: {
                Text("Fix before saving")
            }
        }
    }
}

/// Errors and warnings right at the field.
struct IssueLines: View {
    let issues: [ImportIssue]

    var body: some View {
        if !issues.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(issues) { (issue: ImportIssue) in
                    Label {
                        Text(verbatim: issue.message)
                    } icon: {
                        Image(systemName: issue.severity == .error ? "exclamationmark.circle.fill" : "exclamationmark.triangle.fill")
                    }
                    .font(.footnote)
                    .foregroundStyle(issue.severity == .error ? Color.red : Color.orange)
                }
            }
        }
    }
}

// MARK: - Bindings

enum EditorBindings {
    private static let referenceDay = LocalDay(year: 2001, month: 1, day: 1)

    /// `ClockTime` for `DatePicker(.hourAndMinute)` — 12/24 h format per the system.
    static func time(_ binding: Binding<ClockTime>) -> Binding<Date> {
        Binding<Date>(
            get: { binding.wrappedValue.date(on: referenceDay, calendar: .autoupdatingCurrent) },
            set: { (date: Date) in
                let parts = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute], from: date)
                binding.wrappedValue = ClockTime(minutes: (parts.hour ?? 0) * 60 + (parts.minute ?? 0))
            }
        )
    }

    static func day(_ binding: Binding<LocalDay>) -> Binding<Date> {
        Binding<Date>(
            get: { binding.wrappedValue.startDate(calendar: .autoupdatingCurrent) },
            set: { (date: Date) in
                binding.wrappedValue = LocalDay(date, calendar: .autoupdatingCurrent)
            }
        )
    }
}

extension Binding where Value == String? {
    /// Optional text for a `TextField`: an empty string is `nil`.
    var orEmpty: Binding<String> {
        Binding<String>(
            get: { self.wrappedValue ?? "" },
            set: { (text: String) in self.wrappedValue = text.isEmpty ? nil : text }
        )
    }
}

// MARK: - Subjects: tile and picker

/// Subject tile: an SF Symbol or `short` in the accent tint.
struct SubjectTile: View {
    let subject: Subject?
    let title: String
    var size: CGFloat = 28

    var body: some View {
        let symbol = subject?.symbol.flatMap { (name: String) -> String? in
            UIImage(systemName: name) != nil ? name : nil
        }
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                .fill(.tint)
                .opacity(0.18)
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.5, weight: .semibold))
            } else {
                Text(verbatim: subject?.displayShort ?? (title.first.map(String.init) ?? ""))
                    .font(.system(size: size * 0.42, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, 2)
            }
        }
        .foregroundStyle(.tint)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A subject from the dictionary or free text (spec §5.2.2, §5.2.4). Search ignores case and diacritics.
struct SubjectChooser: View {
    let subjects: [String: Subject]
    let keys: [String]
    @Binding var selection: String
    var onSelect: (String) -> Void

    @State private var query = ""

    init(subjects: [String: Subject], keys: [String], selection: Binding<String>, onSelect: @escaping (String) -> Void = { _ in }) {
        self.subjects = subjects
        self.keys = keys
        _selection = selection
        self.onSelect = onSelect
    }

    var body: some View {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = text.isEmpty ? keys : keys.filter { (key: String) -> Bool in
            let name = subjects[key]?.name ?? key
            return name.localizedStandardContains(text) || key.localizedStandardContains(text)
        }
        let exactMatch = keys.contains { (key: String) -> Bool in
            (subjects[key]?.name ?? key).localizedCaseInsensitiveCompare(text) == .orderedSame
        }
        let isFreeText = !selection.isEmpty && subjects[selection] == nil
        Section {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search or type a new subject", text: $query)
                    .autocorrectionDisabled()
            }
            if isFreeText && text.isEmpty {
                row(title: selection, subject: nil, selected: true) {}
            }
            ForEach(filtered, id: \.self) { (key: String) in
                row(title: subjects[key]?.name ?? key, subject: subjects[key], selected: selection == key) {
                    choose(key)
                }
            }
            if !text.isEmpty && !exactMatch {
                Button {
                    choose(text)
                } label: {
                    Label("Use “\(text)” as the subject", systemImage: "plus.circle")
                }
            }
        } header: {
            Text("Subject")
        }
    }

    private func choose(_ reference: String) {
        selection = reference
        onSelect(reference)
        query = ""
    }

    private func row(title: String, subject: Subject?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                SubjectTile(subject: subject, title: title, size: 26)
                Text(verbatim: title)
                    .foregroundStyle(.primary)
                Spacer(minLength: 6)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.tint)
                } else if let room = subject?.room {
                    Text(verbatim: room)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - Captions

enum EditorText {
    /// "Lesson 3" / "Zero period".
    static func lessonLabel(_ n: Int) -> String {
        n == 0 ? L10n.text("Zero period") : L10n.text("Lesson \(n)")
    }

    /// "9:00–9:40" in the user's format.
    static func range(_ start: ClockTime, _ end: ClockTime) -> String {
        "\(start.formatted())–\(end.formatted())"
    }

    /// "0–7 · 8 bells".
    static func gridSummary(_ grid: [Bell]) -> String {
        guard let first = grid.map(\.n).min(), let last = grid.map(\.n).max() else { return L10n.text("not set") }
        return "\(first)–\(last) · \(L10n.bells(grid.count))"
    }
}
