import SwiftUI
import UserNotifications
import WidgetKit

@main
struct ZvonokApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var model = ScheduleModel()

    init() {
        // Only for CI screenshots: does nothing without launch arguments.
        DemoMode.applyIfRequested()
        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .onOpenURL { url in
                    // "Open in Bell" from Files, Telegram, Mail (spec §3.3).
                    model.open(url: url)
                }
        }
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .active:
                model.reload()
                model.launchMaintenance()
                WidgetCenter.shared.reloadAllTimelines()
                // On opening — notifications 7 days ahead in the current language (spec §8, §10.1).
                model.rescheduleNotifications()
                // Live Activity: update it, or run a deferred start from Shortcuts (spec §7).
                model.liveActivityAppBecameActive()
            case .background:
                BackgroundRefresh.schedule()
            default:
                break
            }
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            await BackgroundRefresh.run()
        }
    }
}

/// The tab bar: Today · Week · Editor · Settings (spec §5).
/// Theme via `.preferredColorScheme`, accent via `.tint` on the root (spec §5.3).
struct RootView: View {
    @EnvironmentObject private var model: ScheduleModel

    var body: some View {
        Group {
            if DemoMode.screen == "widgets" {
                // Screenshot demo mode: straight to the widget preview.
                NavigationStack {
                    WidgetPreviewView()
                }
                .modifier(AppTint())
            } else {
                TintedTabs()
            }
        }
        .preferredColorScheme(model.settings.theme.colorScheme)
        .onAppear {
            if let tab = DemoMode.tab {
                model.tab = tab
            }
        }
        .sheet(item: $model.pendingImport) { pending in
            ImportView(pending: pending)
                .modifier(AppTint())
                .environmentObject(model)
        }
    }
}

private struct TintedTabs: View {
    @EnvironmentObject private var model: ScheduleModel

    var body: some View {
        TabView(selection: $model.tab) {
            TodayView()
                .tabItem { Label("Today", systemImage: "clock") }
                .tag(AppTab.today)
            WeekView()
                .tabItem { Label("Week", systemImage: "calendar") }
                .tag(AppTab.week)
            EditorView()
                .tabItem { Label("Editor", systemImage: "square.and.pencil") }
                .tag(AppTab.editor)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        // iOS 26+: the tab bar minimizes when scrolling down (spec §5.3, §5.4); on iOS 16–25 as before.
        .adaptiveTabBarMinimize()
        .modifier(AppTint())
    }
}

/// The accent from Settings for the current scheme (accent text from spec §6.2).
struct AppTint: ViewModifier {
    @EnvironmentObject private var model: ScheduleModel
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.tint(model.tint(for: colorScheme))
    }
}
