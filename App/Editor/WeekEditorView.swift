import SwiftUI

/// "Regular timetable" (spec §5.2.2): weekday, lessons with a number from the bell grid (0 included),
/// subject, room and note; free periods, drag and drop, "Copy day to…".
struct WeekEditorView: View {
    @StateObject private var session: EditorSession
    @State private var weekday: Weekday
    @State private var editing: WeekLessonDraft?
    @State private var showCopy = false
    @State private var pendingLesson: Int?

    init(model: ScheduleModel, weekday: Weekday?, lesson: Int?) {
        _session = StateObject(wrappedValue: EditorSession(model: model))
        _weekday = State(initialValue: weekday ?? LocalDay(Date(), calendar: .autoupdatingCurrent).weekday)
        _pendingLesson = State(initialValue: lesson)
    }

    var body: some View {
        let items = LessonSchedule.numberItems(session.lessons.items(for: weekday))
        let slots = WeekDayEditing.slots(items)
        let grid = session.hasBells ? session.bells.grid(for: weekday) : []

        List {
            EditorErrorsSection(session: session)

            Section {
                Picker("Day", selection: $weekday) {
                    ForEach(AppDates.orderedWeekdays(), id: \.self) { (day: Weekday) in
                        Text(verbatim: AppDates.weekdayName(day, short: true)).tag(day)
                    }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("The permanent schedule repeats every week. One-day changes are made in Changes.")
            }

            Section {
                if items.isEmpty {
                    Text("No lessons: a day off")
                        .foregroundStyle(.secondary)
                }
                ForEach(items.indices, id: \.self) { (index: Int) in
                    row(items[index], index: index, slot: slots[index], grid: grid)
                }
                .onMove { (source: IndexSet, destination: Int) in
                    withAnimation { setItems(WeekDayEditing.moved(items, from: source, to: destination)) }
                }
                .onDelete { (offsets: IndexSet) in
                    var remaining = items
                    remaining.remove(atOffsets: offsets)
                    withAnimation { setItems(WeekDayEditing.normalized(remaining)) }
                }
            } header: {
                Text(verbatim: AppDates.weekdayName(weekday, short: false))
            } footer: {
                if !items.isEmpty {
                    Text("Drag lessons in edit mode to swap them; the times stay in place.")
                }
            }

            Section {
                Button {
                    let lesson = WeekLesson(n: WeekDayEditing.nextNumber(items), hasExplicitNumber: true, subject: "")
                    editing = WeekLessonDraft(index: nil, lesson: lesson)
                } label: {
                    Label("Add lesson", systemImage: "plus")
                        .adaptiveGlassProminentLabel()
                }
                // iOS 26+: glass action buttons, the main one filled (spec §5.4).
                .adaptiveGlassButton(prominent: true)
                Button {
                    withAnimation { setItems(WeekDayEditing.appendingWindow(items)) }
                } label: {
                    Label("Add free period", systemImage: "minus")
                }
                .adaptiveGlassButton()
                Button {
                    showCopy = true
                } label: {
                    Label("Copy day to…", systemImage: "doc.on.doc")
                }
                .disabled(items.isEmpty)
                .adaptiveGlassButton()
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Main schedule")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                EditButton()
            }
        }
        .modifier(EditorToolbar(session: session))
        .sheet(item: $editing) { (draft: WeekLessonDraft) in
            WeekLessonSheet(
                draft: draft,
                grid: grid,
                takenNumbers: Set(items.enumerated().compactMap { (pair: (offset: Int, element: WeekItem)) -> Int? in
                    pair.offset == draft.index ? nil : pair.element.lesson?.n
                }),
                subjects: session.lessons.subjects,
                subjectKeys: session.lessons.sortedSubjectKeys,
                onDone: { (lesson: WeekLesson) in apply(lesson, at: draft.index) },
                onDelete: draft.index.map { (index: Int) -> () -> Void in
                    { delete(at: index) }
                }
            )
        }
        .sheet(isPresented: $showCopy) {
            CopyDaySheet(source: weekday) { (targets: Set<Weekday>) in
                let source = session.lessons.items(for: weekday)
                withAnimation {
                    for day in targets {
                        session.lessons.week[day] = WeekDayEditing.normalized(source)
                    }
                }
            }
        }
        .onAppear {
            guard let n = pendingLesson else { return }
            pendingLesson = nil
            if let index = WeekDayEditing.index(ofLesson: n, in: items), let lesson = items[index].lesson {
                editing = WeekLessonDraft(index: index, lesson: lesson)
            }
        }
    }

    @ViewBuilder
    private func row(_ item: WeekItem, index: Int, slot: Int, grid: [Bell]) -> some View {
        let time = grid.first { $0.n == slot }?.start
        let issues = session.issues(inLessons: "week.\(weekday.rawValue)[\(index)]")
        switch item {
        case .window:
            WeekEditorRow(number: slot, time: time, title: L10n.text("— free period —"), room: nil, note: nil, isWindow: true, issues: issues)
        case let .lesson(lesson):
            let subject = session.lessons.subject(for: lesson.subject)
            Button {
                editing = WeekLessonDraft(index: index, lesson: lesson)
            } label: {
                WeekEditorRow(
                    number: lesson.n,
                    time: time,
                    title: session.lessons.subjectName(for: lesson.subject),
                    room: lesson.room ?? subject?.room,
                    note: lesson.note,
                    isWindow: false,
                    issues: issues
                )
            }
            .foregroundStyle(.primary)
        }
    }

    private func setItems(_ items: [WeekItem]) {
        session.lessons.week[weekday] = items
    }

    private func apply(_ lesson: WeekLesson, at index: Int?) {
        var items = LessonSchedule.numberItems(session.lessons.items(for: weekday))
        var lesson = lesson
        lesson.hasExplicitNumber = true
        if let index, items.indices.contains(index) {
            items[index] = .lesson(lesson)
        } else {
            items.append(.lesson(lesson))
        }
        withAnimation { setItems(WeekDayEditing.normalized(items)) }
    }

    private func delete(at index: Int) {
        var items = LessonSchedule.numberItems(session.lessons.items(for: weekday))
        guard items.indices.contains(index) else { return }
        items.remove(at: index)
        withAnimation { setItems(WeekDayEditing.normalized(items)) }
    }
}

struct WeekLessonDraft: Identifiable {
    let id = UUID()
    /// `nil` — a new lesson.
    var index: Int?
    var lesson: WeekLesson
}

private struct WeekEditorRow: View {
    let number: Int
    let time: ClockTime?
    let title: String
    let room: String?
    let note: String?
    let isWindow: Bool
    let issues: [ImportIssue]

    @ScaledMetric(relativeTo: .subheadline) private var numberWidth: CGFloat = 20
    @ScaledMetric(relativeTo: .subheadline) private var timeWidth: CGFloat = AppDates.uses12HourClock ? 68 : 44

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(verbatim: "\(number)")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(number == 0 ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .frame(width: numberWidth)
                Text(verbatim: time?.formatted() ?? "—")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: timeWidth, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title)
                        .foregroundStyle(isWindow ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                    if let note, !note.isEmpty {
                        Text(verbatim: note)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 6)
                if let room, !room.isEmpty {
                    Text(verbatim: room)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            IssueLines(issues: issues)
        }
        .padding(.vertical, 2)
    }
}

/// The regular-timetable lesson sheet: number from the bell grid, subject, room, note.
private struct WeekLessonSheet: View {
    let isNew: Bool
    let grid: [Bell]
    let takenNumbers: Set<Int>
    let subjects: [String: Subject]
    let subjectKeys: [String]
    let onDone: (WeekLesson) -> Void
    let onDelete: (() -> Void)?

    @State private var lesson: WeekLesson
    @Environment(\.dismiss) private var dismiss

    init(
        draft: WeekLessonDraft,
        grid: [Bell],
        takenNumbers: Set<Int>,
        subjects: [String: Subject],
        subjectKeys: [String],
        onDone: @escaping (WeekLesson) -> Void,
        onDelete: (() -> Void)?
    ) {
        isNew = draft.index == nil
        self.grid = grid
        self.takenNumbers = takenNumbers
        self.subjects = subjects
        self.subjectKeys = subjectKeys
        self.onDone = onDone
        self.onDelete = onDelete
        _lesson = State(initialValue: draft.lesson)
    }

    var body: some View {
        let subjectIsEmpty = lesson.subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let defaultRoom = subjects[lesson.subject]?.room
        NavigationStack {
            List {
                Section {
                    Picker("Number", selection: $lesson.n) {
                        ForEach(numberOptions, id: \.self) { (n: Int) in
                            Text(verbatim: numberLabel(n)).tag(n)
                        }
                    }
                    TextField("Room", text: $lesson.room.orEmpty, prompt: defaultRoom.map { Text(verbatim: $0) })
                    TextField("Note, e.g. test", text: $lesson.note.orEmpty)
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if takenNumbers.contains(lesson.n) {
                            Text("Lesson \(lesson.n) is already on this day.")
                                .foregroundStyle(.red)
                        }
                        if !grid.isEmpty && !grid.contains(where: { $0.n == lesson.n }) {
                            Text("There is no bell for this number: the lesson won't be shown.")
                                .foregroundStyle(.orange)
                        }
                        if defaultRoom != nil {
                            Text("Leave the room empty to use the subject's room.")
                        }
                    }
                }

                SubjectChooser(subjects: subjects, keys: subjectKeys, selection: $lesson.subject)

                if let onDelete {
                    Section {
                        Button(role: .destructive) {
                            onDelete()
                            dismiss()
                        } label: {
                            Label("Delete lesson", systemImage: "trash")
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(isNew ? LocalizedStringKey("New lesson") : LocalizedStringKey("Lesson"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done (button)") {
                        onDone(lesson)
                        dismiss()
                    }
                    .disabled(subjectIsEmpty || takenNumbers.contains(lesson.n))
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    /// Numbers from the day's grid (0 — zero period included) and the current one.
    private var numberOptions: [Int] {
        var numbers = Set(grid.map(\.n))
        if numbers.isEmpty {
            numbers = Set(0...10)
        }
        numbers.insert(lesson.n)
        return numbers.sorted()
    }

    private func numberLabel(_ n: Int) -> String {
        var parts = ["\(n)"]
        if let bell = grid.first(where: { $0.n == n }) {
            parts.append(bell.start.formatted())
        }
        if n == 0 {
            parts.append(L10n.text("Zero period"))
        }
        if takenNumbers.contains(n) {
            parts.append(L10n.text("taken"))
        }
        return parts.joined(separator: " · ")
    }
}

/// "Copy day to…": the chosen days get a copy of the lessons.
private struct CopyDaySheet: View {
    let source: Weekday
    let onCopy: (Set<Weekday>) -> Void

    @State private var targets: Set<Weekday> = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(AppDates.orderedWeekdays().filter { $0 != source }, id: \.self) { (day: Weekday) in
                        Toggle(isOn: Binding(
                            get: { targets.contains(day) },
                            set: { (on: Bool) in
                                if on { targets.insert(day) } else { targets.remove(day) }
                            }
                        )) {
                            Text(verbatim: AppDates.weekdayName(day, short: false))
                        }
                    }
                } footer: {
                    Text("Lessons of the selected days will be replaced with a copy of \(AppDates.weekdayName(source, short: false)).")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Copy day to…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Copy") {
                        onCopy(targets)
                        dismiss()
                    }
                    .disabled(targets.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
