import SwiftUI

/// "Bells & Calendar" (spec §5.2.3): the main grid, weekday grids, presets,
/// the school year, holidays.
struct BellsCalendarView: View {
    @StateObject private var session: EditorSession
    @State private var holidayDraft: HolidayDraft?
    @State private var presetToDelete: String?

    init(model: ScheduleModel) {
        _session = StateObject(wrappedValue: EditorSession(model: model))
    }

    var body: some View {
        let bells = session.bells
        let overrideDays = AppDates.orderedWeekdays().filter { bells.weekdayOverrides[$0] != nil }
        let freeDays = AppDates.orderedWeekdays().filter { bells.weekdayOverrides[$0] == nil }

        List {
            EditorErrorsSection(session: session)

            Section {
                TextField("For example, School 57", text: $session.bells.title.orEmpty)
            } header: {
                Text("Title")
            }

            Section {
                NavigationLink {
                    GridEditorView(session: session, kind: .main)
                } label: {
                    GridSummaryRow(title: L10n.text("Main grid"), grid: bells.bells, issues: session.issues(inBells: "bells"))
                }
                ForEach(overrideDays, id: \.self) { (day: Weekday) in
                    NavigationLink {
                        GridEditorView(session: session, kind: .weekday(day))
                    } label: {
                        GridSummaryRow(
                            title: AppDates.weekdayName(day, short: false),
                            grid: bells.weekdayOverrides[day] ?? [],
                            issues: session.issues(inBells: "weekdayOverrides.\(day.rawValue)")
                        )
                    }
                    .swipeActions {
                        Button {
                            withAnimation { session.bells.weekdayOverrides[day] = nil }
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .tint(.red)
                    }
                }
                if !freeDays.isEmpty {
                    Menu {
                        ForEach(freeDays, id: \.self) { (day: Weekday) in
                            Button(AppDates.weekdayName(day, short: false)) {
                                withAnimation { session.bells.weekdayOverrides[day] = session.bells.bells }
                            }
                        }
                    } label: {
                        Label("Grid for a weekday…", systemImage: "plus")
                    }
                }
            } header: {
                Text("Bells")
            } footer: {
                Text("A weekday grid replaces the main one on that day, for example a shorter Saturday.")
            }

            Section {
                ForEach(bells.presetNames, id: \.self) { (name: String) in
                    NavigationLink {
                        GridEditorView(session: session, kind: .preset(name))
                    } label: {
                        GridSummaryRow(title: name, grid: bells.presets[name] ?? [], issues: session.issues(inBells: "presets.\(name)"))
                    }
                    .swipeActions {
                        Button {
                            deletePreset(name)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .tint(.red)
                    }
                }
                Button {
                    addPreset()
                } label: {
                    Label("New preset", systemImage: "plus")
                }
            } header: {
                Text("Presets")
            } footer: {
                Text("Presets are named grids to pick quickly in one-day changes, for example “Shortened”.")
            }

            Section {
                Toggle("School year dates", isOn: schoolYearEnabled)
                if bells.schoolYear != nil {
                    DatePicker("Start", selection: EditorBindings.day(schoolYearDate(\.start)), displayedComponents: .date)
                    DatePicker("End", selection: EditorBindings.day(schoolYearDate(\.end)), displayedComponents: .date)
                }
                IssueLines(issues: session.issues(inBells: "schoolYear"))
            } header: {
                Text("School year")
            } footer: {
                Text("Outside these dates the widgets show summer holidays.")
            }

            Section {
                ForEach(bells.holidays.indices, id: \.self) { (index: Int) in
                    Button {
                        holidayDraft = HolidayDraft(index: index, holiday: bells.holidays[index])
                    } label: {
                        HolidayRow(holiday: bells.holidays[index], issues: session.issues(inBells: "holidays[\(index)]"))
                    }
                    .foregroundStyle(.primary)
                    .swipeActions {
                        Button {
                            withAnimation { _ = session.bells.holidays.remove(at: index) }
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .tint(.red)
                    }
                }
                Button {
                    let today = LocalDay(Date(), calendar: .autoupdatingCurrent)
                    holidayDraft = HolidayDraft(index: nil, holiday: Holiday(title: "", from: today, to: today.adding(days: 6)))
                } label: {
                    Label("Add holidays or a day off", systemImage: "plus")
                }
            } header: {
                Text("Holidays and days off")
            } footer: {
                Text("A period of two or more days shows as holidays; a single date is a day off with its title.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Bells and calendar")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(EditorToolbar(session: session))
        .sheet(item: $holidayDraft) { (draft: HolidayDraft) in
            HolidaySheet(draft: draft) { (holiday: Holiday) in
                withAnimation { saveHoliday(holiday, at: draft.index) }
            }
        }
        .confirmationDialog(
            "Delete the preset?",
            isPresented: Binding(get: { presetToDelete != nil }, set: { (shown: Bool) in if !shown { presetToDelete = nil } }),
            titleVisibility: .visible,
            presenting: presetToDelete
        ) { (name: String) in
            Button("Delete", role: .destructive) {
                withAnimation { removePreset(name) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { (name: String) in
            let dates = session.lessons.changesUsingPreset(name)
                .map { AppDates.dayMonth($0, calendar: .autoupdatingCurrent) }
                .joined(separator: ", ")
            Text("It is used in changes on \(dates). Those days will keep its grid as custom bells.")
        }
    }

    // MARK: School year

    private var schoolYearEnabled: Binding<Bool> {
        Binding(
            get: { session.bells.schoolYear != nil },
            set: { (on: Bool) in
                withAnimation {
                    if on {
                        let today = LocalDay(Date(), calendar: .autoupdatingCurrent)
                        let startYear = today.month >= 8 ? today.year : today.year - 1
                        session.bells.schoolYear = SchoolYear(
                            start: LocalDay(year: startYear, month: 9, day: 1),
                            end: LocalDay(year: startYear + 1, month: 5, day: 31)
                        )
                    } else {
                        session.bells.schoolYear = nil
                    }
                }
            }
        )
    }

    private func schoolYearDate(_ keyPath: WritableKeyPath<SchoolYear, LocalDay>) -> Binding<LocalDay> {
        Binding(
            get: { session.bells.schoolYear?[keyPath: keyPath] ?? LocalDay(Date(), calendar: .autoupdatingCurrent) },
            set: { (day: LocalDay) in session.bells.schoolYear?[keyPath: keyPath] = day }
        )
    }

    // MARK: Holidays

    private func saveHoliday(_ holiday: Holiday, at index: Int?) {
        var holidays = session.bells.holidays
        if let index, holidays.indices.contains(index) {
            holidays[index] = holiday
        } else {
            holidays.append(holiday)
        }
        session.bells.holidays = holidays.enumerated().sorted { (lhs: (offset: Int, element: Holiday), rhs: (offset: Int, element: Holiday)) -> Bool in
            if lhs.element.from != rhs.element.from { return lhs.element.from < rhs.element.from }
            return lhs.offset < rhs.offset
        }.map { $0.element }
    }

    // MARK: Presets

    private func addPreset() {
        var index = session.bells.presets.count + 1
        var name = L10n.text("Preset \(index)")
        while session.bells.presets[name] != nil {
            index += 1
            name = L10n.text("Preset \(index)")
        }
        withAnimation { session.bells.presets[name] = session.bells.bells }
    }

    private func deletePreset(_ name: String) {
        if session.lessons.changesUsingPreset(name).isEmpty {
            withAnimation { removePreset(name) }
        } else {
            presetToDelete = name
        }
    }

    private func removePreset(_ name: String) {
        let grid = session.bells.presets[name] ?? []
        session.lessons.detachPreset(name, grid: grid)
        session.bells.presets[name] = nil
    }
}

private struct GridSummaryRow: View {
    let title: String
    let grid: [Bell]
    let issues: [ImportIssue]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(verbatim: title)
                Spacer(minLength: 6)
                Text(verbatim: EditorText.gridSummary(grid))
                    .foregroundStyle(.secondary)
            }
            IssueLines(issues: issues.errorsOnly)
        }
    }
}

private struct HolidayRow: View {
    let holiday: Holiday
    let issues: [ImportIssue]

    var body: some View {
        let calendar = Calendar.autoupdatingCurrent
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: holiday.title)
            Text(verbatim: holiday.from == holiday.to
                ? AppDates.dayMonth(holiday.from, calendar: calendar)
                : "\(AppDates.dayMonth(holiday.from, calendar: calendar)) – \(AppDates.dayMonth(holiday.to, calendar: calendar))")
                .font(.footnote)
                .foregroundStyle(.secondary)
            IssueLines(issues: issues)
        }
    }
}

struct HolidayDraft: Identifiable {
    let id = UUID()
    var index: Int?
    var holiday: Holiday
}

/// A holiday period or a single date with a title.
private struct HolidaySheet: View {
    let isNew: Bool
    let onDone: (Holiday) -> Void
    @State private var holiday: Holiday
    @State private var single: Bool
    @Environment(\.dismiss) private var dismiss

    init(draft: HolidayDraft, onDone: @escaping (Holiday) -> Void) {
        isNew = draft.index == nil
        self.onDone = onDone
        _holiday = State(initialValue: draft.holiday)
        _single = State(initialValue: draft.holiday.isSingleDate)
    }

    var body: some View {
        let titleIsEmpty = holiday.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let reversed = !single && holiday.to < holiday.from
        NavigationStack {
            Form {
                Section {
                    TextField("For example, Winter holidays", text: $holiday.title)
                } header: {
                    Text("Title")
                }
                Section {
                    Toggle("Single date", isOn: $single)
                    if single {
                        DatePicker("Date", selection: EditorBindings.day($holiday.from), displayedComponents: .date)
                    } else {
                        DatePicker("From", selection: EditorBindings.day($holiday.from), displayedComponents: .date)
                        DatePicker("To", selection: EditorBindings.day($holiday.to), displayedComponents: .date)
                    }
                } footer: {
                    if reversed {
                        Text("The end date is earlier than the start date.")
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(isNew ? LocalizedStringKey("New holidays") : LocalizedStringKey("Holidays"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done (button)") {
                        var result = holiday
                        result.isSingleDate = single
                        if single { result.to = result.from }
                        onDone(result)
                        dismiss()
                    }
                    .disabled(titleIsEmpty || reversed)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Bell table

/// Which grid is being edited.
enum GridKind: Hashable {
    case main
    case weekday(Weekday)
    case preset(String)
    /// "Custom bells" in a change for a date.
    case change(LocalDay)
}

/// The `n · start · end` table with breaks, "+ zero period" and the generator (spec §5.2.3).
struct GridEditorView: View {
    @ObservedObject var session: EditorSession
    @State private var kind: GridKind
    @State private var presetName: String
    @State private var bellDraft: BellDraft?

    init(session: EditorSession, kind: GridKind) {
        self.session = session
        _kind = State(initialValue: kind)
        if case let .preset(name) = kind {
            _presetName = State(initialValue: name)
        } else {
            _presetName = State(initialValue: "")
        }
    }

    var body: some View {
        let bells = grid.wrappedValue
        let path = issuePath
        let allIssues = isLessonsGrid ? session.lessonsIssues : session.bellsIssues
        List {
            if case .preset = kind {
                Section {
                    TextField("Preset name", text: $presetName)
                        .onChange(of: presetName) { (newName: String) in
                            renamePreset(to: newName)
                        }
                } header: {
                    Text("Name")
                } footer: {
                    if presetNameProblem {
                        Text("The name must be unique and not empty.")
                            .foregroundStyle(.red)
                    }
                }
            }

            Section {
                if bells.isEmpty {
                    Text("No bells yet: add them one by one or fill the grid with the generator below.")
                        .foregroundStyle(.secondary)
                }
                ForEach(bells.indices, id: \.self) { (index: Int) in
                    let bell = bells[index]
                    let pause = index + 1 < bells.count ? bells[index + 1].start.minutes - bell.end.minutes : nil
                    Button {
                        bellDraft = BellDraft(index: index, bell: bell)
                    } label: {
                        BellRow(bell: bell, pause: pause, issues: path.map { allIssues.at("\($0)[\(index)]") } ?? [])
                    }
                    .foregroundStyle(.primary)
                }
                .onDelete { (offsets: IndexSet) in
                    var updated = bells
                    updated.remove(atOffsets: offsets)
                    withAnimation { grid.wrappedValue = updated }
                }
                Button {
                    withAnimation { grid.wrappedValue = BellGridEditing.appending(bells) }
                } label: {
                    Label("Add lesson", systemImage: "plus")
                }
                if !bells.contains(where: { $0.n == 0 }) {
                    Button {
                        withAnimation { grid.wrappedValue = BellGridEditing.addingZero(bells) }
                    } label: {
                        Label("Add zero period", systemImage: "plus")
                    }
                }
            } header: {
                Text("Bells")
            } footer: {
                IssueLines(issues: path.map { (prefix: String) -> [ImportIssue] in
                    allIssues.filter { $0.path == prefix }
                } ?? [])
            }

            GeneratorSection(hasRows: !bells.isEmpty) { (generated: [Bell]) in
                withAnimation { grid.wrappedValue = generated }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(Text(verbatim: title))
        .navigationBarTitleDisplayMode(.inline)
        .modifier(EditorToolbar(session: session, isRoot: false))
        .sheet(item: $bellDraft) { (draft: BellDraft) in
            BellSheet(draft: draft) { (bell: Bell?) in
                var updated = grid.wrappedValue
                if let bell {
                    if updated.indices.contains(draft.index) {
                        updated[draft.index] = bell
                    }
                } else if updated.indices.contains(draft.index) {
                    updated.remove(at: draft.index)
                }
                withAnimation { grid.wrappedValue = BellSchedule.sortedGrid(updated) }
            }
        }
    }

    private var isLessonsGrid: Bool {
        if case .change = kind { return true }
        return false
    }

    private var title: String {
        switch kind {
        case .main: return L10n.text("Main grid")
        case let .weekday(day): return AppDates.weekdayName(day, short: false)
        case let .preset(name): return name
        case let .change(date): return AppDates.shortDayTitle(date, calendar: .autoupdatingCurrent)
        }
    }

    /// The grid's path in the file, for errors at rows.
    private var issuePath: String? {
        switch kind {
        case .main: return "bells"
        case let .weekday(day): return "weekdayOverrides.\(day.rawValue)"
        case let .preset(name): return "presets.\(name)"
        case let .change(date): return session.changePath(for: date).map { $0 + ".bells" }
        }
    }

    private var grid: Binding<[Bell]> {
        Binding<[Bell]>(
            get: {
                switch kind {
                case .main: return session.bells.bells
                case let .weekday(day): return session.bells.weekdayOverrides[day] ?? []
                case let .preset(name): return session.bells.presets[name] ?? []
                case let .change(date): return session.lessons.change(on: date)?.bells ?? []
                }
            },
            set: { (newValue: [Bell]) in
                let sorted = BellSchedule.sortedGrid(newValue)
                switch kind {
                case .main:
                    session.bells.bells = sorted
                case let .weekday(day):
                    session.bells.weekdayOverrides[day] = sorted
                case let .preset(name):
                    session.bells.presets[name] = sorted
                case let .change(date):
                    var change = session.lessons.change(on: date) ?? DayChange(date: date)
                    change.bellsPreset = nil
                    change.bells = sorted
                    session.lessons.setChange(change)
                }
            }
        )
    }

    private var presetNameProblem: Bool {
        guard case let .preset(current) = kind else { return false }
        let trimmed = presetName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || (presetName != current && session.bells.presets[presetName] != nil)
    }

    private func renamePreset(to newName: String) {
        guard case let .preset(current) = kind, newName != current else { return }
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, session.bells.presets[newName] == nil, let grid = session.bells.presets[current] else { return }
        session.bells.presets[current] = nil
        session.bells.presets[newName] = grid
        session.lessons.renamePresetReferences(from: current, to: newName)
        kind = .preset(newName)
    }
}

private struct BellRow: View {
    let bell: Bell
    let pause: Int?
    let issues: [ImportIssue]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Text(verbatim: "\(bell.n)")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(bell.n == 0 ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .frame(minWidth: 22)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(.tertiarySystemFill)))
                Text(verbatim: "\(bell.start.formatted()) – \(bell.end.formatted())")
                    .font(.body.weight(.semibold).monospacedDigit())
                Spacer(minLength: 6)
                Text(verbatim: bell.n == 0 ? L10n.text("Zero period") : L10n.text("\(bell.end.minutes - bell.start.minutes) min"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            IssueLines(issues: issues)
            if let pause, pause > 0 {
                Text(verbatim: L10n.text("Break \(pause) min"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 32)
            }
        }
    }
}

struct BellDraft: Identifiable {
    let id = UUID()
    var index: Int
    var bell: Bell
}

/// One bell: number, start, end.
private struct BellSheet: View {
    /// `nil` — delete the bell.
    let onDone: (Bell?) -> Void
    @State private var bell: Bell
    @Environment(\.dismiss) private var dismiss

    init(draft: BellDraft, onDone: @escaping (Bell?) -> Void) {
        self.onDone = onDone
        _bell = State(initialValue: draft.bell)
    }

    var body: some View {
        let length = bell.end.minutes - bell.start.minutes
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $bell.n, in: 0...20) {
                        HStack {
                            Text("Number")
                            Spacer()
                            Text(verbatim: bell.n == 0 ? "0 · \(L10n.text("Zero period"))" : "\(bell.n)")
                                .foregroundStyle(.secondary)
                        }
                    }
                    DatePicker("Start", selection: EditorBindings.time($bell.start), displayedComponents: .hourAndMinute)
                    DatePicker("End", selection: EditorBindings.time($bell.end), displayedComponents: .hourAndMinute)
                } footer: {
                    if length > 0 {
                        Text(verbatim: L10n.text("\(length) min"))
                    } else {
                        Text("The start must be earlier than the end.")
                            .foregroundStyle(.red)
                    }
                }
                Section {
                    Button(role: .destructive) {
                        onDone(nil)
                        dismiss()
                    } label: {
                        Label("Delete bell", systemImage: "trash")
                    }
                }
            }
            .navigationTitle(EditorText.lessonLabel(bell.n))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done (button)") {
                        onDone(bell)
                        dismiss()
                    }
                    .disabled(length <= 0)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

/// Generator: start, lesson, break, long break; fills the table (spec §5.2.3).
private struct GeneratorSection: View {
    let hasRows: Bool
    let onFill: ([Bell]) -> Void

    @State private var generator = BellGenerator()
    @State private var confirmReplace = false

    var body: some View {
        Section {
            DatePicker("First lesson", selection: EditorBindings.time($generator.start), displayedComponents: .hourAndMinute)
            Stepper(value: $generator.lessonMinutes, in: 5...180, step: 5) {
                valueRow("Lesson", L10n.text("\(generator.lessonMinutes) min"))
            }
            Stepper(value: $generator.breakMinutes, in: 0...60, step: 5) {
                valueRow("Break", L10n.text("\(generator.breakMinutes) min"))
            }
            Stepper(value: $generator.count, in: 1...12) {
                valueRow("Lessons", "\(generator.count)")
            }
            Toggle("Start with a zero period", isOn: Binding(
                get: { generator.firstNumber == 0 },
                set: { (on: Bool) in generator.firstNumber = on ? 0 : 1 }
            ))
            ForEach(generator.longBreaks.indices, id: \.self) { (index: Int) in
                LongBreakRow(
                    after: longBreakAfter(index),
                    minutes: longBreakMinutes(index),
                    lessons: generator.availableLessons(forBreakAt: index),
                    onDelete: {
                        withAnimation { generator.removeLongBreaks(atOffsets: IndexSet(integer: index)) }
                    }
                )
            }
            .onDelete { (offsets: IndexSet) in
                withAnimation { generator.removeLongBreaks(atOffsets: offsets) }
            }
            Button {
                withAnimation { generator.addLongBreak() }
            } label: {
                Label("Add long break", systemImage: "plus")
            }
            .disabled(!generator.canAddLongBreak)
            Button("Fill the grid") {
                if hasRows {
                    confirmReplace = true
                } else {
                    onFill(generator.make())
                }
            }
            .confirmationDialog("Replace the whole grid?", isPresented: $confirmReplace, titleVisibility: .visible) {
                Button("Fill the grid", role: .destructive) {
                    onFill(generator.make())
                }
                Button("Cancel", role: .cancel) {}
            }
        } header: {
            Text("Generator")
        } footer: {
            Text("Fills the table; after that every row can be edited.")
        }
    }

    private func valueRow(_ title: LocalizedStringKey, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(verbatim: value)
                .foregroundStyle(.secondary)
        }
    }

    /// Bindings by index; after a row is deleted SwiftUI may read the old index once more.
    private func longBreakAfter(_ index: Int) -> Binding<Int> {
        Binding(
            get: { generator.longBreaks.indices.contains(index) ? generator.longBreaks[index].after : 0 },
            set: { (n: Int) in generator.setLongBreak(at: index, after: n) }
        )
    }

    private func longBreakMinutes(_ index: Int) -> Binding<Int> {
        Binding(
            get: { generator.longBreaks.indices.contains(index) ? generator.longBreaks[index].minutes : 20 },
            set: { (minutes: Int) in generator.setLongBreak(at: index, minutes: minutes) }
        )
    }
}

/// One long break of the generator: after which lesson and how many minutes.
private struct LongBreakRow: View {
    @Binding var after: Int
    @Binding var minutes: Int
    /// Lessons that can be chosen (without those taken by other breaks).
    let lessons: [Int]
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(role: .destructive, action: onDelete) {
                Image(systemName: "minus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.red)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text("Delete long break"))

            VStack(spacing: 8) {
                HStack {
                    Text("Long break after")
                    Spacer(minLength: 6)
                    Menu {
                        Picker(selection: $after) {
                            ForEach(lessons, id: \.self) { (n: Int) in
                                Text(verbatim: EditorText.lessonLabel(n)).tag(n)
                            }
                        } label: {
                            EmptyView()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(verbatim: EditorText.lessonLabel(after))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2.weight(.semibold))
                        }
                    }
                }
                Divider()
                Stepper(value: $minutes, in: 5...90, step: 5) {
                    HStack {
                        Text("Duration")
                        Spacer()
                        Text(verbatim: L10n.text("\(minutes) min"))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }
}
