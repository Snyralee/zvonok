import SwiftUI
import UIKit

/// "Settings" (spec §5, item 3): appearance, notifications, Live Activity, language, data, about.
struct SettingsView: View {
    var body: some View {
        NavigationStack {
            List {
                AppearanceSection()
                NotificationsSection()
                LiveActivitySection()
                LanguageSection()
                DataSections()
                AboutSection()
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Settings")
        }
    }
}

// MARK: - Appearance

/// Theme, accent and rooms — for the app and the widgets (spec §5.3, §6.2), the small widget preview.
private struct AppearanceSection: View {
    @EnvironmentObject private var model: ScheduleModel

    var body: some View {
        let engine = model.engine()
        Section {
            TimelineView(.everyMinute) { context in
                let now = AppClock.shifted(context.date)
                let state = engine.map { $0.state(at: now) } ?? ScheduleState(kind: .noData, date: now)
                HStack {
                    Spacer()
                    WidgetPreviewCard(size: .small, state: state, settings: model.settings)
                    Spacer()
                }
                .padding(.vertical, 10)
            }
            .listRowBackground(Color.clear)

            Picker("Theme", selection: binding(\.theme)) {
                ForEach(ThemeMode.allCases) { mode in
                    Text(verbatim: mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            AccentPicker(selection: binding(\.accent))

            Toggle("Show rooms", isOn: binding(\.showRooms))

            NavigationLink {
                WidgetPreviewView()
            } label: {
                Label("Widget preview", systemImage: "rectangle.3.group")
            }
        } header: {
            Text("Appearance")
        } footer: {
            Text("Theme and accent apply to the app and the widgets. The preview shows all three widget sizes at any moment of the day.")
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(
            get: { model.settings[keyPath: keyPath] },
            set: { (value: Value) in
                var settings = model.settings
                settings[keyPath: keyPath] = value
                withAnimation {
                    model.update(settings: settings)
                }
            }
        )
    }
}

// MARK: - Notifications

/// Bell notifications (spec §5 items 3 and 8). Permission is asked when the toggle is first turned on.
private struct NotificationsSection: View {
    @EnvironmentObject private var model: ScheduleModel
    @Environment(\.openURL) private var openURL
    @State private var denied = false
    @State private var asking = false

    var body: some View {
        Section {
            Toggle(isOn: enabledBinding) {
                Label("Notifications", systemImage: "bell.badge")
            }
            .disabled(asking)

            if model.settings.notificationsEnabled {
                Picker("Before a lesson", selection: binding(\.notifyMinutesBefore)) {
                    ForEach(AppSettings.notifyMinuteChoices, id: \.self) { (minutes: Int) in
                        if minutes == 0 {
                            Text("When it starts").tag(minutes)
                        } else {
                            Text("\(minutes) min").tag(minutes)
                        }
                    }
                }
                Toggle("Bell at the end of a lesson", isOn: binding(\.notifyLessonEnd))
                if let summary = model.notificationSummary {
                    SummaryRow(summary: summary)
                }
            }

            if denied {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                } label: {
                    Label("Allow notifications in Settings", systemImage: "arrow.up.forward.app")
                }
            }
        } header: {
            Text("Notifications")
        } footer: {
            if denied {
                Text("Notifications for the app are turned off in iOS Settings.")
            } else {
                Text("Planned 7 days ahead with one-day changes: nothing for cancelled lessons, days off and holidays. Updated when you open the app or change the schedule.")
            }
        }
        .task {
            denied = await NotificationScheduler.shared.isDenied()
        }
    }

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { model.settings.notificationsEnabled },
            set: { (isOn: Bool) in
                guard isOn else {
                    var settings = model.settings
                    settings.notificationsEnabled = false
                    model.update(settings: settings)
                    return
                }
                asking = true
                Task { @MainActor in
                    let allowed = await NotificationScheduler.shared.requestAuthorization()
                    asking = false
                    denied = !allowed
                    guard allowed else { return }
                    var settings = model.settings
                    settings.notificationsEnabled = true
                    withAnimation {
                        model.update(settings: settings)
                    }
                }
            }
        )
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(
            get: { model.settings[keyPath: keyPath] },
            set: { (value: Value) in
                var settings = model.settings
                settings[keyPath: keyPath] = value
                model.update(settings: settings)
            }
        )
    }
}

/// "Scheduled: 23, until Fri, Dec 11, 14:00" — so it's visible that notifications are set.
private struct SummaryRow: View {
    let summary: NotificationScheduler.Summary

    var body: some View {
        switch summary.status {
        case .scheduled:
            HStack {
                Text("Scheduled")
                Spacer()
                if let last = summary.lastDate {
                    Text("\(summary.count), until \(last.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))")
                        .foregroundStyle(.secondary)
                } else {
                    Text(verbatim: "0")
                        .foregroundStyle(.secondary)
                }
            }
        case .noData:
            Text("Import the schedule to get notifications")
                .foregroundStyle(.secondary)
        case .off, .denied:
            EmptyView()
        }
    }
}

// MARK: - Language

// MARK: - Live Activity

/// "Live Activity" (spec §5 item 3; §7): start from the app, the Shortcuts guide,
/// ending after the last lesson (always on).
private struct LiveActivitySection: View {
    @EnvironmentObject private var model: ScheduleModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            if LiveActivityCompat.isAvailable {
                Toggle(isOn: autoStartBinding) {
                    Label("Start from the app", systemImage: "lock.iphone")
                }
                Toggle("End after the last lesson", isOn: .constant(true))
                    .disabled(true)
                NavigationLink {
                    ShortcutsGuideView()
                } label: {
                    Label("Automation in Shortcuts", systemImage: "square.2.layers.3d")
                }
                if !LiveActivityCompat.areEnabled {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            openURL(url)
                        }
                    } label: {
                        Label("Allow Live Activities in Settings", systemImage: "arrow.up.forward.app")
                    }
                }
            } else {
                Text("Live Activity needs iOS 16.1 or later")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Live Activity")
        } footer: {
            if LiveActivityCompat.isAvailable {
                Text("On school days the Lock Screen shows the lesson and a timer to the bell. Without push updates it is refreshed when you open the app, in the background and by Shortcuts. It ends 5 minutes after the last lesson.")
            }
        }
    }

    private var autoStartBinding: Binding<Bool> {
        Binding(
            get: { model.settings.liveActivityAutoStart },
            set: { (isOn: Bool) in
                var settings = model.settings
                settings.liveActivityAutoStart = isOn
                model.update(settings: settings)
                if isOn {
                    model.liveActivityAppBecameActive()
                }
            }
        )
    }
}

/// The guide for a Shortcuts automation (spec §5.1, §7).
struct ShortcutsGuideView: View {
    var body: some View {
        List {
            Section {
                GuideStep(number: 1, text: Text("Open Shortcuts → Automation → New Automation (on iOS 16: Create Personal Automation)."))
                GuideStep(number: 2, text: Text("Choose Time of Day: 7:30, Repeat: Weekly, weekdays only."))
                GuideStep(number: 3, text: Text("Add the action “Start Schedule on Lock Screen” from the Bell app."))
                GuideStep(number: 4, text: Text("Turn off “Ask Before Running” (Run Immediately on iOS 17+)."))
            } header: {
                Text("Start every morning")
            } footer: {
                Text("On days without lessons the Live Activity is not started. On iOS 16 the app opens for a moment: iOS only lets an app on screen start a Live Activity.")
            }

            Section {
                GuideStep(number: 1, text: Text("Create one more Time of Day automation for each important bell (for example 10:30, 12:20)."))
                GuideStep(number: 2, text: Text("Add the action “Update Widgets and Live Activity” and turn off “Ask Before Running”."))
            } header: {
                Text("Update at the bells")
            } footer: {
                Text("The app can't receive push updates with a free Apple ID, so the Live Activity changes only when the app gets time. Between updates the timer keeps counting; after the bell it shows “Bell! Open the app to update”.")
            }

            Section {
                Text("“Current Lesson” returns text like “Physics, Room 312, until 10:30”: it can be spoken or sent in a message. “Stop Schedule on Lock Screen” removes the Live Activity.")
            } header: {
                Text("Other actions")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Automation in Shortcuts")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct GuideStep: View {
    let number: Int
    let text: Text

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(verbatim: "\(number)")
                .font(.subheadline.weight(.bold))
                .foregroundColor(.accentColor)
                .frame(width: 18)
            text
                .font(.subheadline)
        }
        .padding(.vertical, 2)
    }
}

/// "Language" opens the app's system settings page (spec §10.1): there is no switch of our own.
private struct LanguageSection: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            } label: {
                HStack {
                    Label {
                        Text("Language")
                            .foregroundStyle(.primary)
                    } icon: {
                        Image(systemName: "globe")
                    }
                    Spacer()
                    Text(verbatim: currentLanguage)
                        .foregroundStyle(.secondary)
                    Image(systemName: "arrow.up.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        } footer: {
            Text("Opens the app's page in the Settings app: choose Russian or English under Language. If there is no such item, add Russian in Settings → General → Language & Region.")
        }
    }

    private var currentLanguage: String {
        let code = Bundle.main.preferredLocalizations.first ?? "en"
        let locale = Locale(identifier: code)
        let name = locale.localizedString(forLanguageCode: code) ?? code
        return name.prefix(1).uppercased(with: locale) + name.dropFirst()
    }
}

// MARK: - Data

private struct DataSections: View {
    @EnvironmentObject private var model: ScheduleModel
    @State private var confirmDelete = false
    @State private var deleteError: String?

    var body: some View {
        Section {
            FileStatusRow(
                title: "Bells",
                fileTitle: model.bells?.title,
                isLoaded: model.bells != nil,
                status: model.meta.bells
            )
            FileStatusRow(
                title: "Lessons",
                fileTitle: model.lessons?.title,
                isLoaded: model.lessons != nil,
                status: model.meta.lessons
            )
            ImportFileButton()
            ExampleImportMenu()
        } header: {
            Text("Data")
        } footer: {
            Text("The file type is detected by its contents. Before each import the previous version is saved to History.")
        }

        Section {
            let urls = model.exportURLs
            if !urls.isEmpty {
                ShareLink(items: urls) {
                    Label("Export files", systemImage: "square.and.arrow.up.on.square")
                }
            }
            TemplateLinks()
            NavigationLink {
                HistoryView()
            } label: {
                Label("History", systemImage: "clock.arrow.circlepath")
            }
        } footer: {
            Text("Export shares the current bells.json and lessons.json with all one-day changes.")
        }

        Section {
            Button(role: .destructive) {
                confirmDelete = true
            } label: {
                Label("Delete schedule", systemImage: "trash")
            }
            .disabled(model.bells == nil && model.lessons == nil)
            .confirmationDialog("Delete the schedule?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete schedule", role: .destructive, action: delete)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Bells and lessons will be removed from the app and the widgets. Both files stay in History and can be restored.")
            }
            if let deleteError {
                Text(verbatim: deleteError)
                    .foregroundStyle(.red)
            }
        }
    }

    private func delete() {
        do {
            try model.deleteSchedule()
            deleteError = nil
        } catch {
            deleteError = error.localizedDescription
        }
    }
}

/// "Bells: School 57, imported 04.12.2026, edited in the editor 05.12.2026".
private struct FileStatusRow: View {
    let title: LocalizedStringKey
    let fileTitle: String?
    let isLoaded: Bool
    let status: ScheduleFileStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                if isLoaded {
                    Text(verbatim: fileTitle ?? "—")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Not imported")
                        .foregroundStyle(.secondary)
                }
            }
            if isLoaded, let imported = status.importedAt {
                Text("Imported \(imported.formatted(date: .numeric, time: .omitted))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if isLoaded, let edited = status.editedAt {
                Text("Edited in the app \(edited.formatted(date: .numeric, time: .omitted))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - About

private struct AboutSection: View {
    var body: some View {
        Section("About") {
            LabeledContent("Version", value: AppInfo.versionString)
            Link(destination: AppInfo.repositoryURL) {
                Label("Repository on GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
            }
            NavigationLink {
                DiagnosticsView()
            } label: {
                Label("Diagnostics", systemImage: "stethoscope")
            }
        }
    }
}

enum AppInfo {
    static let repositoryURL = URL(string: "https://github.com/Snyralee/zvonok")!

    static var versionString: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}
