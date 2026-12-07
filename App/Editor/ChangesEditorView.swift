import SwiftUI

/// "Changes" (spec §5.2.4): future changes by date, "Past" as a collapsed block, "+ Change".
struct ChangesListView: View {
    @EnvironmentObject private var model: ScheduleModel
    @State private var showPast = false
    @State private var deleteError: String?

    var body: some View {
        let calendar = Calendar.autoupdatingCurrent
        let today = LocalDay(Date(), calendar: calendar)
        let changes = model.lessons?.changes ?? []
        let upcoming = changes.filter { $0.date >= today }.sorted { $0.date < $1.date }
        let past = changes.filter { $0.date < today }.sorted { $0.date > $1.date }

        List {
            Section {
                if upcoming.isEmpty {
                    Text("No upcoming changes")
                        .foregroundStyle(.secondary)
                }
                ForEach(upcoming, id: \.date) { (change: DayChange) in
                    changeLink(change, calendar: calendar)
                }
            } header: {
                Text("Upcoming")
            }

            if !past.isEmpty {
                Section {
                    DisclosureGroup(isExpanded: $showPast) {
                        ForEach(past, id: \.date) { (change: DayChange) in
                            changeLink(change, calendar: calendar)
                        }
                    } label: {
                        Text("Past · \(past.count)")
                    }
                } footer: {
                    Text("Past changes are deleted automatically after 30 days.")
                }
            }

            Section {
                Button {
                    model.editorPath.append(.change(newChangeDate(today: today)))
                } label: {
                    Label("New change", systemImage: "plus")
                        .adaptiveGlassProminentLabel()
                }
                .adaptiveGlassButton(prominent: true)
            }

            if let deleteError {
                Section {
                    Text(verbatim: deleteError)
                        .foregroundStyle(.red)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Changes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    model.editorPath.append(.change(newChangeDate(today: today)))
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel(Text("New change"))
            }
        }
    }

    private func changeLink(_ change: DayChange, calendar: Calendar) -> some View {
        NavigationLink(value: EditorRoute.change(change.date)) {
            ChangeSummaryRow(change: change, calendar: calendar)
        }
        .swipeActions {
            Button {
                delete(change.date)
            } label: {
                Label("Delete", systemImage: "trash")
            }
            .tint(.red)
        }
    }

    private func newChangeDate(today: LocalDay) -> LocalDay {
        model.engine()?.nextSchoolDay(after: today)?.date ?? today.adding(days: 1)
    }

    private func delete(_ date: LocalDay) {
        guard var lessons = model.lessons else { return }
        lessons.removeChange(on: date)
        do {
            try withAnimation {
                try model.saveFromEditor(lessons: lessons.normalizedForSaving())
            }
            deleteError = nil
        } catch {
            deleteError = error.localizedDescription
        }
    }
}

/// The date and colored badges: what changes on this day.
private struct ChangeSummaryRow: View {
    let change: DayChange
    let calendar: Calendar

    var body: some View {
        let summary = change.summary
        HStack(spacing: 10) {
            Circle()
                .fill(change.cancelDay ? Color.red : WidgetPalette.changeOrange)
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: AppDates.shortDayTitle(change.date, calendar: calendar))
                HStack(spacing: 4) {
                    if change.cancelDay {
                        Chip(text: L10n.text("no lessons"), color: .red)
                    } else {
                        if summary.replaced > 0 {
                            Chip(text: L10n.text("\(summary.replaced) replaced"), color: WidgetPalette.changeOrange)
                        }
                        if summary.cancelled > 0 {
                            Chip(text: L10n.text("\(summary.cancelled) cancelled"), color: .red)
                        }
                        if summary.added > 0 {
                            Chip(text: L10n.text("+\(summary.added) lessons"), color: .green)
                        }
                        if change.bells != nil {
                            Chip(text: L10n.text("custom bells"), color: WidgetPalette.changeOrange)
                        } else if let preset = change.bellsPreset {
                            Chip(text: L10n.text("bells: \(preset)"), color: WidgetPalette.changeOrange)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Change for a date

/// A change for one date (spec §5.2.4, designs/editor.html screen 3): the resulting day is visible at once,
/// tapping a lesson gives actions, ↺ undoes an edit, "Done" saves and updates the widgets.
struct ChangeEditorView: View {
    @StateObject private var session: EditorSession
    @State private var date: LocalDay
    @State private var actionLesson: ScheduledLesson?
    @State private var showAddLesson = false
    @State private var confirmRestore = false
    private let startsNew: Bool
    private let isSheet: Bool

    @EnvironmentObject private var model: ScheduleModel
    @Environment(\.dismiss) private var dismiss

    init(model: ScheduleModel, date: LocalDay, isSheet: Bool = false) {
        _session = StateObject(wrappedValue: EditorSession(model: model))
        _date = State(initialValue: date)
        startsNew = model.lessons?.change(on: date) == nil
        self.isSheet = isSheet
    }

    var body: some View {
        Group {
            if session.hasSavedData {
                editor
            } else {
                List {
                    Text("One-day changes need both bells and lessons. Import them or create them in the Editor first.")
                        .foregroundStyle(.secondary)
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle(Text(verbatim: AppDates.shortDayTitle(date, calendar: .autoupdatingCurrent)))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(session.hasChanges)
        .toolbar {
            if isSheet || session.hasChanges {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Done (button)") {
                    if session.save() {
                        dismiss()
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

    private var change: Binding<DayChange> {
        Binding<DayChange>(
            get: { session.lessons.change(on: date) ?? DayChange(date: date) },
            set: { (newValue: DayChange) in session.lessons.setChange(newValue) }
        )
    }

    private var editor: some View {
        let bells = session.bells
        let lessons = session.lessons
        let current = change.wrappedValue
        let weekday = date.weekday
        let grid = ScheduleEngine.grid(for: weekday, change: current, bells: bells).grid
        let resolved = ScheduleEngine.resolveLessons(
            items: lessons.items(for: weekday),
            edits: current.lessons,
            grid: grid,
            lessons: lessons
        )
        let regularDay = ScheduleEngine(bells: bells, lessons: lessons).day(date)
        let path = session.changePath(for: date)
        let issues = path.map { session.lessonsIssues.at($0) } ?? []
        let errors = issues.errorsOnly

        return List {
            if session.showErrors && !session.blockingErrors.isEmpty {
                Section {
                    ForEach(session.blockingErrors) { (issue: ImportIssue) in
                        Label {
                            Text(verbatim: issue.message)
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

            Section {
                if startsNew {
                    DatePicker("Date", selection: dateBinding, displayedComponents: .date)
                }
                Toggle("No lessons all day", isOn: change.cancelDay.animation())
            } footer: {
                dayNotice(regularDay.kind)
            }

            if !current.cancelDay {
                Section {
                    bellsPicker(current: current)
                    if current.bells != nil {
                        NavigationLink {
                            GridEditorView(session: session, kind: .change(date))
                        } label: {
                            HStack {
                                Text("Custom bells")
                                Spacer(minLength: 6)
                                Text(verbatim: EditorText.gridSummary(grid))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    if let path {
                        IssueLines(issues: session.lessonsIssues.filter { $0.path == path + ".bellsPreset" || $0.path.hasPrefix(path + ".bells") })
                    }
                } header: {
                    Text("Bells for this day")
                }

                Section {
                    if resolved.isEmpty {
                        Text("There are no lessons on this day in the main schedule.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(resolved) { (lesson: ScheduledLesson) in
                        ChangeLessonRow(
                            lesson: lesson,
                            issues: lessonIssues(lesson, current: current, issues: issues, path: path),
                            onTap: { actionLesson = lesson },
                            onRevert: {
                                withAnimation {
                                    var updated = change.wrappedValue
                                    updated.revert(lesson: lesson.n, added: lesson.change == .added)
                                    change.wrappedValue = updated
                                }
                            }
                        )
                    }
                    Button {
                        showAddLesson = true
                    } label: {
                        Label("Add lesson", systemImage: "plus")
                    }
                } header: {
                    Text("Lessons")
                } footer: {
                    Text("Tap a lesson to replace or cancel it only on this date.")
                }
            } else {
                Section {
                    Label {
                        Text("No lessons on this day. The widgets show a day off.")
                    } icon: {
                        ChangeDot(size: 8)
                    }
                }
            }

            if !errors.isEmpty && !session.showErrors {
                Section {
                    IssueLines(issues: errors)
                }
            }

            if !startsNew || model.lessons?.change(on: date) != nil {
                Section {
                    Button(role: .destructive) {
                        confirmRestore = true
                    } label: {
                        Text("Restore the regular schedule for this date")
                    }
                    .confirmationDialog("Restore the regular schedule?", isPresented: $confirmRestore, titleVisibility: .visible) {
                        Button("Restore the regular schedule", role: .destructive) {
                            session.lessons.removeChange(on: date)
                            if session.save() {
                                dismiss()
                            }
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("The change for this date will be deleted. The previous version stays in History.")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .sheet(item: $actionLesson) { (lesson: ScheduledLesson) in
            LessonActionSheet(
                lesson: lesson,
                date: date,
                subjects: lessons.subjects,
                subjectKeys: lessons.sortedSubjectKeys,
                mode: .replace
            ) { (command: LessonChangeCommand) -> String? in
                withAnimation {
                    var updated = change.wrappedValue
                    updated.apply(command, toLesson: lesson.n, added: lesson.change == .added)
                    change.wrappedValue = updated
                }
                return nil
            }
        }
        .sheet(isPresented: $showAddLesson) {
            AddLessonSheet(
                grid: grid,
                lessons: resolved,
                subjects: lessons.subjects,
                subjectKeys: lessons.sortedSubjectKeys
            ) { (n: Int, subject: String, room: String?, start: ClockTime?, end: ClockTime?) in
                withAnimation {
                    var updated = change.wrappedValue
                    updated.addLesson(n: n, subject: subject, room: room, start: start, end: end)
                    change.wrappedValue = updated
                }
            }
        }
    }

    /// A new change: changing the date moves the draft to another day.
    private var dateBinding: Binding<Date> {
        Binding<Date>(
            get: { date.startDate(calendar: .autoupdatingCurrent) },
            set: { (newDate: Date) in
                let target = LocalDay(newDate, calendar: .autoupdatingCurrent)
                guard target != date else { return }
                let savedHere = model.lessons?.change(on: date) != nil
                if !savedHere, let draft = session.lessons.change(on: date), session.lessons.change(on: target) == nil {
                    session.lessons.removeChange(on: date)
                    var moved = draft
                    moved.date = target
                    session.lessons.setChange(moved)
                }
                date = target
            }
        )
    }

    @ViewBuilder
    private func dayNotice(_ kind: DaySchedule.Kind) -> some View {
        switch kind {
        case .holiday, .publicHoliday:
            Text("This date is a holiday: the change won't apply.")
                .foregroundStyle(.orange)
        case .regular, .cancelled:
            EmptyView()
        }
    }

    @ViewBuilder
    private func bellsPicker(current: DayChange) -> some View {
        let presets = session.bells.presetNames
        let choice = Binding<DayBellsChoice>(
            get: { change.wrappedValue.bellsChoice },
            set: { (value: DayBellsChoice) in
                withAnimation {
                    var updated = change.wrappedValue
                    updated.setBellsChoice(value, presets: session.bells.presets, regularGrid: session.bells.grid(for: date.weekday))
                    change.wrappedValue = updated
                }
            }
        )
        if presets.count <= 2 {
            Picker("Bells", selection: choice) {
                bellsOptions(presets)
            }
            .pickerStyle(.segmented)
        } else {
            Picker("Bells", selection: choice) {
                bellsOptions(presets)
            }
            .pickerStyle(.menu)
        }
    }

    @ViewBuilder
    private func bellsOptions(_ presets: [String]) -> some View {
        Text("Regular").tag(DayBellsChoice.regular)
        ForEach(presets, id: \.self) { (name: String) in
            Text(verbatim: name).tag(DayBellsChoice.preset(name))
        }
        Text("Custom").tag(DayBellsChoice.custom)
    }

    /// Errors of this lesson's edits: `changes[i].lessons[j]` → the lesson with the same number and kind.
    private func lessonIssues(_ lesson: ScheduledLesson, current: DayChange, issues: [ImportIssue], path: String?) -> [ImportIssue] {
        guard let path else { return [] }
        let edits = current.normalizedForSaving().lessons
        var result: [ImportIssue] = []
        for (index, edit) in edits.enumerated() where edit.n == lesson.n && (edit.action == .add) == (lesson.change == .added) {
            result += issues.at("\(path).lessons[\(index)]")
        }
        return result
    }
}

/// A lesson in a change: as on Today, plus ↺ on changed ones.
private struct ChangeLessonRow: View {
    let lesson: ScheduledLesson
    let issues: [ImportIssue]
    let onTap: () -> Void
    let onRevert: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                LessonRow(lesson: lesson)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onTap)
                if lesson.change != .none {
                    Button(action: onRevert) {
                        Image(systemName: "arrow.uturn.backward.circle")
                            .font(.title3)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text("Undo change"))
                    .transition(.scale.combined(with: .opacity))
                }
            }
            IssueLines(issues: issues)
        }
        .listRowBackground(rowBackground)
    }

    private var rowBackground: Color? {
        switch lesson.change {
        case .replaced, .roomChanged: return WidgetPalette.changeOrange.opacity(0.08)
        case .added: return Color.green.opacity(0.07)
        case .none, .cancelled: return nil
        }
    }
}

// MARK: - Lesson action sheet

enum LessonActionMode: Hashable {
    case replace, room, cancel
}

/// "Replace / Room / Cancel" in one sheet (spec §5.2.4, native-ui "Lesson action sheet").
/// `onApply` returns an error text, or `nil` and then the sheet closes.
struct LessonActionSheet: View {
    let lesson: ScheduledLesson
    let date: LocalDay
    let subjects: [String: Subject]
    let subjectKeys: [String]
    let onApply: (LessonChangeCommand) -> String?

    @State private var mode: LessonActionMode
    @State private var subject: String
    @State private var room: String
    @State private var errorText: String?
    @Environment(\.dismiss) private var dismiss

    init(
        lesson: ScheduledLesson,
        date: LocalDay,
        subjects: [String: Subject],
        subjectKeys: [String],
        mode: LessonActionMode,
        onApply: @escaping (LessonChangeCommand) -> String?
    ) {
        self.lesson = lesson
        self.date = date
        self.subjects = subjects
        self.subjectKeys = subjectKeys
        self.onApply = onApply
        _mode = State(initialValue: mode)
        let isChanged = lesson.change == .replaced || lesson.change == .added
        _subject = State(initialValue: isChanged ? lesson.subjectReference : "")
        _room = State(initialValue: lesson.room ?? "")
    }

    var body: some View {
        let dayText = AppDates.dayMonthWide(date, calendar: .autoupdatingCurrent)
        NavigationStack {
            List {
                Section {
                    Picker("Action", selection: $mode.animation()) {
                        Text("Replace").tag(LessonActionMode.replace)
                        Text("Room").tag(LessonActionMode.room)
                        Text("Cancel lesson (short)").tag(LessonActionMode.cancel)
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text("\(EditorText.range(lesson.start, lesson.end)) · only on \(dayText)")
                }

                switch mode {
                case .replace:
                    SubjectChooser(subjects: subjects, keys: subjectKeys, selection: $subject) { (reference: String) in
                        room = subjects[reference]?.room ?? ""
                    }
                    Section {
                        TextField("Room", text: $room)
                    } header: {
                        Text("Room")
                    } footer: {
                        Text("The room comes from the subject; you can change it.")
                    }
                case .room:
                    Section {
                        TextField("New room", text: $room)
                    } header: {
                        Text("Room")
                    }
                case .cancel:
                    Section {
                        Text("\(EditorText.lessonLabel(lesson.n)) won't take place on \(dayText). The main schedule doesn't change.")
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
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text(verbatim: "\(EditorText.lessonLabel(lesson.n)) · \(lesson.originalTitle ?? lesson.title)")
                            .font(.headline)
                            .lineLimit(1)
                        Text("only on \(dayText)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done (button)", action: apply)
                        .disabled(!canApply)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var canApply: Bool {
        switch mode {
        case .replace: return editorText(subject) != nil
        case .room: return editorText(room) != nil
        case .cancel: return true
        }
    }

    private func apply() {
        let command: LessonChangeCommand
        switch mode {
        case .replace:
            let roomValue = editorText(room)
            // A room equal to the subject's is not written: it comes from the subject anyway.
            let explicitRoom = roomValue == subjects[subject]?.room ? nil : roomValue
            command = .replace(subject: subject, room: explicitRoom)
        case .room:
            command = .room(room)
        case .cancel:
            command = .cancel
        }
        if let error = onApply(command) {
            errorText = error
        } else {
            dismiss()
        }
    }
}

/// "+ Add lesson": number, subject, room; if there is no bell with that number — the time.
private struct AddLessonSheet: View {
    let grid: [Bell]
    let subjects: [String: Subject]
    let subjectKeys: [String]
    let takenNumbers: Set<Int>
    let onAdd: (Int, String, String?, ClockTime?, ClockTime?) -> Void

    @State private var n: Int
    @State private var subject = ""
    @State private var room = ""
    @State private var start: ClockTime
    @State private var end: ClockTime
    @Environment(\.dismiss) private var dismiss

    init(
        grid: [Bell],
        lessons: [ScheduledLesson],
        subjects: [String: Subject],
        subjectKeys: [String],
        onAdd: @escaping (Int, String, String?, ClockTime?, ClockTime?) -> Void
    ) {
        self.grid = grid
        self.subjects = subjects
        self.subjectKeys = subjectKeys
        self.onAdd = onAdd
        let active = lessons.filter { !$0.isCancelled }
        takenNumbers = Set(active.map(\.n))
        let next = (active.map(\.n).max() ?? 0) + 1
        _n = State(initialValue: next)
        let startMinutes = Swift.min(23 * 60, (active.last?.end.minutes ?? 8 * 60) + 10)
        _start = State(initialValue: ClockTime(minutes: startMinutes))
        _end = State(initialValue: ClockTime(minutes: Swift.min(23 * 60 + 59, startMinutes + 40)))
    }

    var body: some View {
        let bell = grid.first { $0.n == n }
        let invalidTime = bell == nil && start >= end
        let subjectIsEmpty = editorText(subject) == nil
        NavigationStack {
            List {
                Section {
                    Stepper(value: $n, in: 0...20) {
                        HStack {
                            Text("Number")
                            Spacer()
                            Text(verbatim: n == 0 ? "0 · \(L10n.text("Zero period"))" : "\(n)")
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let bell {
                        LabeledContent {
                            Text(verbatim: EditorText.range(bell.start, bell.end))
                        } label: {
                            Text("Time")
                        }
                    } else {
                        DatePicker("Start", selection: EditorBindings.time($start), displayedComponents: .hourAndMinute)
                        DatePicker("End", selection: EditorBindings.time($end), displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if bell == nil {
                            Text("There is no bell with this number on this day: set the time.")
                        }
                        if takenNumbers.contains(n) {
                            Text("Lesson \(n) is already on this day.")
                                .foregroundStyle(.orange)
                        }
                        if invalidTime {
                            Text("The start must be earlier than the end.")
                                .foregroundStyle(.red)
                        }
                    }
                }

                SubjectChooser(subjects: subjects, keys: subjectKeys, selection: $subject) { (reference: String) in
                    room = subjects[reference]?.room ?? ""
                }

                Section {
                    TextField("Room", text: $room)
                } header: {
                    Text("Room")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Add lesson")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done (button)") {
                        let roomValue = editorText(room)
                        let explicitRoom = roomValue == subjects[subject]?.room ? nil : roomValue
                        onAdd(n, subject, explicitRoom, bell == nil ? start : nil, bell == nil ? end : nil)
                        dismiss()
                    }
                    .disabled(subjectIsEmpty || invalidTime)
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Quick change from Week and Today

/// The long-press menu on a lesson (spec §5, "Week").
enum LessonMenuAction {
    case replace, room, cancel, revert, editMain
}

struct LessonActionRequest: Identifiable {
    let id = UUID()
    let date: LocalDay
    let lesson: ScheduledLesson
    let mode: LessonActionMode
}

extension ScheduleModel {
    /// A lesson menu item: an action sheet (a request comes back) or an immediate action.
    func handleLessonMenu(_ action: LessonMenuAction, lesson: ScheduledLesson, date: LocalDay) -> LessonActionRequest? {
        switch action {
        case .replace:
            return LessonActionRequest(date: date, lesson: lesson, mode: .replace)
        case .room:
            return LessonActionRequest(date: date, lesson: lesson, mode: .room)
        case .cancel:
            return LessonActionRequest(date: date, lesson: lesson, mode: .cancel)
        case .revert:
            _ = try? updateChange(on: date) { (change: inout DayChange) in
                change.revert(lesson: lesson.n, added: lesson.change == .added)
            }
            return nil
        case .editMain:
            openEditor(.week(date.weekday, lesson: lesson.n))
            return nil
        }
    }
}

/// The lesson sheet over Week / Today: "Done" saves the change for this date right away.
struct QuickLessonChangeSheet: View {
    let request: LessonActionRequest
    @EnvironmentObject private var model: ScheduleModel

    var body: some View {
        LessonActionSheet(
            lesson: request.lesson,
            date: request.date,
            subjects: model.lessons?.subjects ?? [:],
            subjectKeys: model.lessons?.sortedSubjectKeys ?? [],
            mode: request.mode
        ) { (command: LessonChangeCommand) -> String? in
            do {
                let errors = try model.updateChange(on: request.date) { (change: inout DayChange) in
                    change.apply(command, toLesson: request.lesson.n, added: request.lesson.change == .added)
                }
                return errors.first?.message
            } catch {
                return error.localizedDescription
            }
        }
    }
}

extension View {
    /// The quick-change sheet for the lesson menu.
    func lessonQuickActions(_ request: Binding<LessonActionRequest?>, model: ScheduleModel) -> some View {
        sheet(item: request) { (item: LessonActionRequest) in
            QuickLessonChangeSheet(request: item)
                .modifier(AppTint())
                .environmentObject(model)
        }
    }
}
