import SwiftUI
import WidgetKit

/// "Settings → About → Diagnostics": which App Group was resolved (spec §1.2, item 7).
struct DiagnosticsView: View {
    private let app = AppGroup.diagnostics
    @State private var heartbeat: WidgetHeartbeat?

    var body: some View {
        List {
            Section {
                if let resolved = app.resolved {
                    Label {
                        Text(verbatim: resolved).textSelection(.enabled)
                    } icon: {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                } else {
                    Label("The widget can't see the data: signing problem", systemImage: "xmark.octagon.fill")
                        .foregroundStyle(.red)
                }
            } header: {
                Text("App Group")
            }

            DiagnosticsSection(title: Text("App"), diagnostics: app)

            Section {
                if let heartbeat {
                    LabeledContent("Last update", value: heartbeat.date.formatted(date: .abbreviated, time: .standard))
                    LabeledContent("Sees the schedule", value: heartbeat.sawSchedule ? String(localized: "Yes") : String(localized: "No"))
                    LabeledContent("Timeline entries") {
                        Text(verbatim: "\(heartbeat.entries)")
                    }
                    LabeledContent("Same group as the app", value: heartbeat.diagnostics.resolved == app.resolved ? String(localized: "Yes") : String(localized: "No"))
                } else {
                    Text("The widget hasn't reported yet. Add it to the Home Screen and come back.")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Widget")
            }

            if let heartbeat {
                DiagnosticsSection(title: Text("Widget extension"), diagnostics: heartbeat.diagnostics)
            }

            Section {
                ShareLink(item: reportText) {
                    Label("Share diagnostics", systemImage: "square.and.arrow.up")
                }
                Button {
                    WidgetCenter.shared.reloadAllTimelines()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { load() }
                } label: {
                    Label("Refresh widgets", systemImage: "arrow.clockwise")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Diagnostics")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .refreshable { load() }
    }

    private var reportText: String {
        var text = "Zvonok \(AppInfo.versionString)\n\n[app]\n\(app.report)"
        if let heartbeat {
            text += "\n\n[widget] \(heartbeat.date.ISO8601Format())\n\(heartbeat.diagnostics.report)"
        } else {
            text += "\n\n[widget] no heartbeat"
        }
        return text
    }

    private func load() {
        heartbeat = AppGroupStore.shared.read(WidgetHeartbeat.self, from: WidgetHeartbeat.fileName)
    }
}

private struct DiagnosticsSection: View {
    let title: Text
    let diagnostics: AppGroupDiagnostics

    var body: some View {
        Section {
            LabeledContent("Bundle ID") {
                Text(verbatim: diagnostics.bundleIdentifier).textSelection(.enabled)
            }
            LabeledContent("Provisioning profile", value: diagnostics.hasProvisioningProfile ? (diagnostics.profileName ?? String(localized: "Yes")) : String(localized: "None"))
            if let team = diagnostics.teamIdentifier {
                LabeledContent("Team ID") { Text(verbatim: team) }
            }
            if let expiration = diagnostics.profileExpiration {
                LabeledContent("Signature valid until", value: expiration.formatted(date: .abbreviated, time: .shortened))
            }
            ForEach(diagnostics.candidates) { candidate in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Image(systemName: candidate.works ? "checkmark.circle.fill" : "xmark.circle")
                            .foregroundStyle(candidate.works ? .green : .secondary)
                        Text(verbatim: candidate.identifier)
                            .font(.footnote.monospaced())
                            .textSelection(.enabled)
                    }
                    Text(sourceTitle(candidate.source))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            title
        }
    }

    private func sourceTitle(_ source: AppGroupCandidate.Source) -> LocalizedStringKey {
        switch source {
        case .provisioningProfile: return "From embedded.mobileprovision"
        case .altStoreInfoPlist: return "From Info.plist (ALTAppGroups)"
        case .infoPlist: return "From Info.plist (AppGroupID)"
        case .bundleIdentifier: return "From bundle ID"
        }
    }
}
