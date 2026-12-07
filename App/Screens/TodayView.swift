import SwiftUI

/// "Today" (spec §5.1): a big ring as in the large widget, the day's lessons with breaks.
struct TodayView: View {
    @EnvironmentObject private var model: ScheduleModel
    /// "Change for today…" — the change editor for this date (spec §5.2.4).
    @State private var changeDate: ChangeSheetDate?
    @State private var lessonRequest: LessonActionRequest?

    var body: some View {
        NavigationStack {
            Group {
                if let engine = model.engine() {
                    TimelineView(.everyMinute) { context in
                        let now = AppClock.shifted(context.date)
                        TodayList(
                            engine: engine,
                            now: now,
                            changeToday: {
                                changeDate = ChangeSheetDate(date: LocalDay(now, calendar: engine.calendar))
                            },
                            lessonAction: { (date: LocalDay, lesson: ScheduledLesson, action: LessonMenuAction) in
                                lessonRequest = model.handleLessonMenu(action, lesson: lesson, date: date)
                            }
                        )
                    }
                } else {
                    OnboardingView()
                }
            }
            .navigationTitle("Today")
            .sheet(item: $changeDate) { (item: ChangeSheetDate) in
                NavigationStack {
                    ChangeEditorView(model: model, date: item.date, isSheet: true)
                }
                .modifier(AppTint())
                .environmentObject(model)
            }
            .lessonQuickActions($lessonRequest, model: model)
            .alert(item: $model.liveActivityMessage) { (message: LiveActivityMessage) in
                Alert(title: Text("Live Activity"), message: Text(verbatim: message.text))
            }
        }
    }
}

/// The date for the change sheet.
struct ChangeSheetDate: Identifiable {
    let date: LocalDay
    var id: LocalDay { date }
}

private struct TodayList: View {
    let engine: ScheduleEngine
    let now: Date
    let changeToday: () -> Void
    let lessonAction: (LocalDay, ScheduledLesson, LessonMenuAction) -> Void

    @EnvironmentObject private var model: ScheduleModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let state = engine.state(at: now)
        let content = WidgetContentBuilder(settings: model.settings).content(for: state)
        let palette = WidgetPalette(settings: model.settings, system: colorScheme, contrast: contrast)
        let tint = model.tint(for: colorScheme)

        List {
            if !model.store.isAvailable {
                SigningProblemSection()
            }

            Section {
                // iOS 26+: live glass (spec §5.3, §5.4); on iOS 16–25 a list tile.
                TodayCard(content: content, palette: palette)
                    .adaptiveGlassCard()
            }

            if let day = state.day {
                DaySection(
                    day: day,
                    calendar: engine.calendar,
                    now: now,
                    showRooms: model.settings.showRooms,
                    tint: tint,
                    onLessonAction: day.kind == .regular ? lessonAction : nil
                )
            }

            if let next = state.nextSchoolDay, showsNextDay(state.kind) {
                DaySection(
                    day: next,
                    calendar: engine.calendar,
                    showRooms: model.settings.showRooms,
                    tint: tint,
                    header: L10n.text("Next school day: \(AppDates.dayTitle(next.date, calendar: engine.calendar))")
                )
            }

            if state.day?.kind == .regular {
                Section {
                    Button(action: changeToday) {
                        Label("Change for today…", systemImage: "arrow.left.arrow.right")
                    }
                    .adaptiveGlassButton()
                }
            }

            // Spec §5 items 1 and 7: no Live Activity on iOS 16.0 — the button is hidden.
            if LiveActivityCompat.isAvailable {
                Section {
                    Button {
                        model.startLiveActivity()
                    } label: {
                        Label(
                            model.liveActivityRunning ? "Update Live Activity" : "Start Live Activity",
                            systemImage: "lock.iphone"
                        )
                        .adaptiveGlassProminentLabel()
                    }
                    // The screen's main button is filled (spec §5.4).
                    .adaptiveGlassButton(prominent: true)
                    if model.liveActivityRunning {
                        Button(role: .destructive) {
                            model.stopLiveActivity()
                        } label: {
                            Label("Stop Live Activity", systemImage: "xmark.circle")
                        }
                        .adaptiveGlassButton()
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .environment(\.defaultMinListRowHeight, 20)
    }

    private func showsNextDay(_ kind: ScheduleState.Kind) -> Bool {
        kind == .afterSchool || kind == .dayOff || kind == .holiday
    }
}

/// The ring card: the same texts as the large widget (`WidgetContentBuilder`).
/// On iOS 26+ live glass (`adaptiveGlassCard`), on iOS 16–25 a list tile.
private struct TodayCard: View {
    let content: WidgetContent
    let palette: WidgetPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                RingView(
                    diameter: 108,
                    stroke: 10,
                    ring: content.ring,
                    numberSize: 32,
                    unitSize: 12,
                    unitSpacing: 3.5,
                    palette: palette,
                    accessibilityLabel: content.accessibilityLabel
                )
                .animation(.adaptiveSmooth, value: content.ring)

                VStack(alignment: .leading, spacing: 3) {
                    CaptionText(caption: content.largeCaption, palette: palette)
                    HStack(spacing: 6) {
                        if content.titleMarked {
                            ChangeDot(size: 8)
                        }
                        Text(verbatim: content.headline)
                            .font(.title2.weight(.bold))
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                    }
                    if let subtitle = content.largeSubtitle {
                        Text(verbatim: subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if content.bellsChanged {
                        HStack(spacing: 5) {
                            ChangeDot(size: 6)
                            Text(verbatim: L10n.text("bells changed"))
                                .font(.caption.weight(.semibold))
                                .foregroundColor(WidgetPalette.changeOrange)
                        }
                        .padding(.top, 2)
                    }
                }
                Spacer(minLength: 0)
            }

            if let next = content.mediumNext {
                Divider()
                HStack(spacing: 10) {
                    NextBadge(icon: next.icon, palette: palette)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            if next.isMarked {
                                ChangeDot(size: 6)
                            }
                            Text(verbatim: next.title)
                                .font(.subheadline.weight(.semibold))
                        }
                        if let subtitle = next.subtitle {
                            Text(verbatim: subtitle)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 8)
    }
}

struct SigningProblemSection: View {
    var body: some View {
        Section {
            Label("The widget can't see the data: signing problem", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            NavigationLink("Diagnostics") { DiagnosticsView() }
        }
    }
}
