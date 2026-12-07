import SwiftUI

/// The Editor tab (spec §5.2, designs/editor.html and native-ui.html):
/// four sections, "Change for tomorrow…", files.
struct EditorView: View {
    @EnvironmentObject private var model: ScheduleModel

    var body: some View {
        NavigationStack(path: $model.editorPath) {
            EditorHome()
                .navigationTitle("Editor")
                .navigationDestination(for: EditorRoute.self) { (route: EditorRoute) in
                    destination(route)
                }
        }
    }

    @ViewBuilder
    private func destination(_ route: EditorRoute) -> some View {
        switch route {
        case .subjects:
            SubjectsEditorView(model: model)
        case let .week(weekday, lesson):
            WeekEditorView(model: model, weekday: weekday, lesson: lesson)
        case .bells:
            BellsCalendarView(model: model)
        case .changes:
            ChangesListView()
        case let .change(date):
            ChangeEditorView(model: model, date: date)
        case .history:
            HistoryView()
        }
    }
}

private struct EditorHome: View {
    @EnvironmentObject private var model: ScheduleModel
    @State private var showImporter = false

    var body: some View {
        let calendar = Calendar.autoupdatingCurrent
        let today = LocalDay(Date(), calendar: calendar)
        let upcoming = (model.lessons?.changes ?? []).filter { $0.date >= today }.count
        let target = model.engine()?.nextSchoolDay(after: today)?.date ?? today.adding(days: 1)

        List {
            if !model.store.isAvailable {
                SigningProblemSection()
            }

            Section {
                NavigationLink(value: EditorRoute.subjects) {
                    EditorSectionRow(symbol: "book.closed.fill", color: Color(hex: 0x0A84FF), title: "Subjects",
                                     value: model.lessons.map { "\($0.subjects.count)" })
                }
                NavigationLink(value: EditorRoute.week(nil, lesson: nil)) {
                    EditorSectionRow(symbol: "list.bullet", color: Color(hex: 0x5E5CE6), title: "Main schedule")
                }
                NavigationLink(value: EditorRoute.bells) {
                    EditorSectionRow(symbol: "bell.fill", color: Color(hex: 0x32ADE6), title: "Bells and calendar")
                }
                NavigationLink(value: EditorRoute.changes) {
                    EditorSectionRow(symbol: "arrow.left.arrow.right", color: WidgetPalette.changeOrange, title: "Changes",
                                     value: upcoming > 0 ? "\(upcoming)" : nil)
                }
                .disabled(!model.hasData)
            } footer: {
                if !model.hasData {
                    Text("Starting from scratch: set up the bells first, then subjects and the main schedule. One-day changes need both.")
                }
            }

            if model.hasData {
                Section {
                    Button {
                        model.editorPath.append(.change(target))
                    } label: {
                        if target == today.adding(days: 1) {
                            Text("Change for tomorrow…")
                        } else {
                            Text("Change for \(AppDates.shortDayTitle(target, calendar: calendar))…")
                        }
                    }
                }
            }

            Section {
                Button {
                    showImporter = true
                } label: {
                    FileRow(title: "Import bells…", detail: fileDetail(.bells, title: model.bells?.title))
                }
                Button {
                    showImporter = true
                } label: {
                    FileRow(title: "Import lessons…", detail: fileDetail(.lessons, title: model.lessons?.title))
                }
                let urls = model.exportURLs
                if !urls.isEmpty {
                    ShareLink(items: urls) {
                        Label("Export", systemImage: "square.and.arrow.up")
                    }
                }
                NavigationLink(value: EditorRoute.history) {
                    Label("Version history", systemImage: "clock.arrow.circlepath")
                }
            } header: {
                Text("Files")
            } footer: {
                Text("Every save in the editor keeps the previous version in History.")
            }
        }
        .listStyle(.insetGrouped)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            if case let .success(url) = result {
                model.open(url: url)
            }
        }
    }

    private func fileDetail(_ kind: ScheduleFileKind, title: String?) -> String {
        [kind.fileName, title].compactMap { $0 }.joined(separator: " · ")
    }
}

/// A section row with a colored icon, as in Settings (spec §5.3).
private struct EditorSectionRow: View {
    let symbol: String
    let color: Color
    let title: LocalizedStringKey
    var value: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 29, height: 29)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(color))
            Text(title)
            Spacer()
            if let value {
                Text(verbatim: value)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct FileRow: View {
    let title: LocalizedStringKey
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .foregroundStyle(.primary)
            Text(verbatim: detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}
