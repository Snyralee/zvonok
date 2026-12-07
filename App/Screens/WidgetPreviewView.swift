import SwiftUI

/// A widget in the app — drawn by the same code as on the home screen.
struct WidgetPreviewCard: View {
    let size: HomeWidgetSize
    let state: ScheduleState
    let settings: AppSettings
    /// The large widget on another day (‹ › buttons): the day and the shift from today.
    var selectedDay: DaySchedule?
    var dayOffset = 0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let palette = WidgetPalette(settings: settings, system: colorScheme, contrast: contrast)
        let content = makeContent()
        // The ‹ › buttons — as on the widget (iOS 17+), but without an action in the preview.
        let controls: WidgetDayControls? = size == .large && WidgetCompat.supportsInteractiveButtons && content.kind != .noData
            ? WidgetDayControls(isShifted: selectedDay != nil, interactive: false)
            : nil
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        ZStack {
            // iOS 26+: a real widget has the solid theme color under its content, the glass comes from the system.
            if WidgetCompat.usesSystemWidgetGlass {
                palette.surface
            } else {
                WidgetUnderlay(palette: palette)
            }
            HomeWidgetView(size: size, content: content, palette: palette, dayControls: controls)
                .environment(\.colorScheme, palette.colorScheme)
        }
        .frame(width: size.designSize.width, height: size.designSize.height)
        .containerShape(shape)
        .clipShape(shape)
        .shadow(color: .black.opacity(0.18), radius: 12, y: 8)
    }

    private func makeContent() -> WidgetContent {
        let builder = WidgetContentBuilder(settings: settings)
        if size == .large, let selectedDay {
            return builder.dayContent(for: selectedDay, offset: dayOffset)
        }
        return builder.content(for: state, problem: AppGroup.containerURL == nil ? .noAppGroup : nil)
    }
}

/// Lock screen widgets by the same code (spec §6.3): the line above the clock, circular and rectangular.
/// The background is as in the design: white 14 % on a dark wallpaper.
struct LockPreview: View {
    let state: ScheduleState
    let settings: AppSettings

    var body: some View {
        let content = WidgetContentBuilder(settings: settings).lockContent(for: state, problem: AppGroup.containerURL == nil ? .noAppGroup : nil)
        VStack(spacing: 14) {
            Text("Lock Screen")
                .font(.footnote.weight(.semibold))
                .foregroundColor(.white.opacity(0.7))
            LockInlineView(content: content)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .lineLimit(1)
                .frame(width: 240)
            HStack(spacing: 14) {
                LockCircularView(content: content)
                    .frame(width: 72, height: 72)
                    .background(Circle().fill(Color.white.opacity(0.14)))
                LockRectangularView(content: content)
                    .frame(width: 160, height: 72)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.14)))
            }
        }
        .padding(18)
        .background(
            LinearGradient(colors: [Color(hex: 0x1B1530), Color(hex: 0x3A2A5C)], startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .environment(\.colorScheme, .dark)
    }
}

/// The Live Activity banner by the same code (spec §7): as now and as after a bell without an update.
/// The system timer and bar run only on the real clock, so at a chosen time
/// (`frozen`) they are drawn static at that moment.
struct LiveActivityPreview: View {
    let engine: ScheduleEngine?
    let settings: AppSettings
    let now: Date
    var frozen = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = WidgetPalette(settings: settings, system: colorScheme)
        VStack(spacing: 10) {
            Text("Live Activity")
                .font(.footnote.weight(.semibold))
                .foregroundColor(.white.opacity(0.7))
            if let update = LessonActivityPlanner.plan(engine: engine, settings: settings, now: now).update {
                banner(update.state, isStale: false, palette: palette)
                Text("After the bell without an update")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.7))
                banner(update.state, isStale: true, palette: palette)
            } else {
                Text("Not shown now: no lessons left today")
                    .font(.footnote)
                    .foregroundColor(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
            }
        }
        .padding(14)
        .frame(width: HomeWidgetSize.large.designSize.width + 28)
        .background(
            LinearGradient(colors: [Color(hex: 0x1B1530), Color(hex: 0x3A2A5C)], startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
    }

    private func banner(_ state: LessonActivityState, isStale: Bool, palette: WidgetPalette) -> some View {
        LessonActivityBanner(state: state, isStale: isStale, palette: palette, frozenAt: frozen ? now : nil)
            .background(palette.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// "Settings → Widgets → Preview": all sizes at any moment of the day,
/// to check the states without waiting for a bell.
struct WidgetPreviewView: View {
    @EnvironmentObject private var model: ScheduleModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var followNow = true
    @State private var date = AppClock.now()

    var body: some View {
        let engine = model.engine()
        TimelineView(.everyMinute) { context in
            let now = followNow ? AppClock.shifted(context.date) : date
            let state = engine.map { $0.state(at: now) } ?? ScheduleState(kind: .noData, date: now)
            // Screenshot demo mode: the large widget on another day (‹ › buttons).
            let dayOffset = DemoMode.widgetDayOffset
            let selectedDay = dayOffset == 0 ? nil : engine.map { (engine: ScheduleEngine) -> DaySchedule in
                engine.day(LocalDay(now, calendar: engine.calendar).adding(days: dayOffset))
            }
            ScrollView {
                VStack(spacing: 20) {
                    if !DemoMode.isActive {
                        controls
                    }
                    // The day view in demo mode — the large widget right at the top of the screen.
                    ForEach(dayOffset == 0 ? HomeWidgetSize.allCases : [.large], id: \.self) { size in
                        WidgetPreviewCard(size: size, state: state, settings: model.settings, selectedDay: selectedDay, dayOffset: dayOffset)
                    }
                    LockPreview(state: state, settings: model.settings)
                    // The system timer and bar run on the real clock: with a shifted clock
                    // (a chosen time or demo mode) they are drawn static.
                    LiveActivityPreview(engine: engine, settings: model.settings, now: now, frozen: !followNow || AppClock.offset != 0)
                }
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity)
            }
            .background(wallpaper.ignoresSafeArea())
        }
        .navigationTitle("Widget preview")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var controls: some View {
        VStack(spacing: 10) {
            Toggle("Current time", isOn: $followNow)
            if !followNow {
                DatePicker("Date and time", selection: $date)
                HStack {
                    Button {
                        date = date.addingTimeInterval(-10 * 60)
                    } label: {
                        Label("−10 min", systemImage: "gobackward.10")
                    }
                    Spacer()
                    Button {
                        date = date.addingTimeInterval(10 * 60)
                    } label: {
                        Label("+10 min", systemImage: "goforward.10")
                    }
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(14)
        .adaptivePanelBackground(cornerRadius: 16)
        .frame(width: HomeWidgetSize.large.designSize.width)
    }

    /// A wallpaper as in the design (dark and light), so the underlay reads the same as on the home screen.
    private var wallpaper: some View {
        let dark = model.settings.theme.isDark(system: colorScheme)
        return ZStack {
            if dark {
                Color(hex: 0x140C2C)
                RadialGradient(colors: [Color(hex: 0x8A3FFC), .clear], center: UnitPoint(x: 0.2, y: 0.8), startRadius: 0, endRadius: 320)
                RadialGradient(colors: [Color(hex: 0xFF5F8F), .clear], center: UnitPoint(x: 0.8, y: 0.2), startRadius: 0, endRadius: 280)
            } else {
                LinearGradient(colors: [Color(hex: 0xF3ECE4), Color(hex: 0xDFE6F5)], startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [Color(hex: 0xFFE1C4), .clear], center: UnitPoint(x: 0.15, y: 0.2), startRadius: 0, endRadius: 300)
                RadialGradient(colors: [Color(hex: 0xC9DCFF), .clear], center: UnitPoint(x: 0.85, y: 0.8), startRadius: 0, endRadius: 320)
            }
        }
    }
}

/// The accent picker row: six circles with the ring gradient.
struct AccentPicker: View {
    @Binding var selection: AccentPreset

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Accent")
                Spacer()
                Text(verbatim: selection.title)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 0) {
                ForEach(AccentPreset.allCases) { accent in
                    Button {
                        selection = accent
                    } label: {
                        swatch(accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: accent.title))
                    .accessibilityAddTraits(selection == accent ? .isSelected : [])
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func swatch(_ accent: AccentPreset) -> some View {
        let colors = accent.ring(dark: true)
        return Circle()
            .fill(LinearGradient(colors: [colors.0, colors.1], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
            .frame(width: 30, height: 30)
            .padding(4)
            .overlay(Circle().strokeBorder(selection == accent ? Color.accentColor : Color.clear, lineWidth: 2))
    }
}
