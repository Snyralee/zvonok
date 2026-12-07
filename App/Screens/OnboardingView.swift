import SwiftUI

/// Onboarding when there is no data (spec §5, item 5): two steps, links to the templates
/// and "Create a schedule manually" — opens the editor.
struct OnboardingView: View {
    @EnvironmentObject private var model: ScheduleModel

    var body: some View {
        List {
            if !model.store.isAvailable {
                SigningProblemSection()
            }

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "bell.badge.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.tint)
                    Text("School schedule in widgets")
                        .font(.title2.weight(.bold))
                    Text("Import two JSON files: bell times and lessons. Everything works offline.")
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            }

            Section {
                StepRow(number: 1, title: "Import bells", detail: "bells.json — bell times, school year, holidays", done: model.bells != nil)
                StepRow(number: 2, title: "Import lessons", detail: "lessons.json — subjects for each weekday", done: model.lessons != nil)
                ImportFileButton()
            } header: {
                Text("Two steps")
            } footer: {
                Text("Pick bells.json and lessons.json in Files. The file type is detected by its contents.")
            }

            Section {
                Button {
                    model.openEditor(model.bells == nil ? EditorRoute.bells : nil)
                } label: {
                    Label("Create the schedule manually", systemImage: "square.and.pencil")
                }
            } footer: {
                Text("Without files: set up the bells in the Editor, then subjects and the main schedule.")
            }

            Section {
                TemplateLinks()
                ExampleImportMenu()
            } header: {
                Text("Templates")
            } footer: {
                Text("Templates include a zero period and one-day changes. Fill them in and import, or try the app with the example.")
            }
        }
        .listStyle(.insetGrouped)
    }
}

private struct StepRow: View {
    let number: Int
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let done: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "\(number).circle")
                .font(.title2)
                .foregroundStyle(done ? AnyShapeStyle(Color.green) : AnyShapeStyle(.tint))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .fontWeight(.semibold)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// "Import file…" — choose a JSON in Files, then the preview (spec §3.3).
struct ImportFileButton: View {
    @EnvironmentObject private var model: ScheduleModel
    @State private var showImporter = false

    var body: some View {
        Button {
            showImporter = true
        } label: {
            Label("Import file…", systemImage: "square.and.arrow.down")
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            if case let .success(url) = result {
                model.open(url: url)
            }
        }
    }
}

/// Importing the examples from `Examples/` in the interface language.
struct ExampleImportMenu: View {
    @EnvironmentObject private var model: ScheduleModel

    var body: some View {
        Menu {
            ForEach(ScheduleFileKind.allCases) { kind in
                if let url = ExampleFiles.url(kind) {
                    Button {
                        model.open(url: url)
                    } label: {
                        Text(kind == .bells ? LocalizedStringKey("Example bells") : LocalizedStringKey("Example lessons"))
                    }
                }
            }
        } label: {
            Label("Import an example", systemImage: "doc.badge.plus")
        }
    }
}

/// "Download template" — the examples in the interface language (spec §3.3, §10.1).
struct TemplateLinks: View {
    var body: some View {
        ForEach(ScheduleFileKind.allCases) { kind in
            if let url = ExampleFiles.url(kind) {
                ShareLink(item: url) {
                    Label(kind == .bells ? LocalizedStringKey("Download bells template") : LocalizedStringKey("Download lessons template"),
                          systemImage: "square.and.arrow.up")
                }
            }
        }
    }
}
