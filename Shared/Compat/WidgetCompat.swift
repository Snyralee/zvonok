import AppIntents
import SwiftUI
import WidgetKit

// All #available checks live only in Shared/Compat (spec §1.3).

enum WidgetCompat {
    /// Buttons on the widget (`Button(intent:)`, spec §6.1) — since iOS 17. None on iOS 16.
    static var supportsInteractiveButtons: Bool {
        if #available(iOS 17.0, *) {
            return true
        }
        return false
    }

    /// iOS 26+: the widget background is the solid theme color; glass and transparency come from the system (spec §5.5, §6.2).
    static var usesSystemWidgetGlass: Bool {
        if #available(iOS 26.0, *) {
            return true
        }
        return false
    }
}

extension View {
    /// Widget background (spec §1.3, §6.2):
    /// - iOS 26+: `containerBackground` with the solid theme color — glass and transparency come from the system;
    /// - iOS 17–25: `containerBackground` with the `underlay`;
    /// - iOS 16: the underlay beneath the content in a `ZStack`.
    @ViewBuilder
    func adaptiveWidgetBackground<Underlay: View>(solid: Color, @ViewBuilder underlay: () -> Underlay) -> some View {
        if #available(iOS 26.0, *) {
            self.containerBackground(for: .widget) { solid }
        } else if #available(iOS 17.0, *) {
            self.containerBackground(for: .widget) { underlay() }
        } else {
            ZStack {
                underlay()
                self
            }
        }
    }

    /// A button on the widget (spec §1.3, `adaptiveWidgetButton`): `Button(intent:)` since iOS 17,
    /// no button on iOS 16. `interactive == false` — appearance only (the in-app preview).
    @ViewBuilder
    func adaptiveWidgetButton<Intent: AppIntent>(_ intent: Intent, interactive: Bool = true) -> some View {
        if #available(iOS 17.0, *) {
            if interactive {
                Button(intent: intent) { self }
                    .buttonStyle(.plain)
            } else {
                self
            }
        } else {
            EmptyView()
        }
    }

    /// Widget rendering mode (spec §5.5): `widgetRenderingMode` (fullColor / accented / vibrant)
    /// and `showsWidgetContainerBackground` (iOS 17+) → `\.widgetLook` for the widget views.
    @ViewBuilder
    func adaptiveWidgetLook() -> some View {
        if #available(iOS 17.0, *) {
            modifier(WidgetLookReader17())
        } else {
            modifier(WidgetLookReader16())
        }
    }

    /// Day change in the large widget (spec §5.4): `.push` since iOS 17, a crossfade with Reduce Motion.
    /// Widgets are not animated on iOS 16 — nothing changes.
    @ViewBuilder
    func adaptiveDayTransition<ID: Hashable>(id: ID, step: Int) -> some View {
        if #available(iOS 17.0, *) {
            modifier(DayTransition17(id: id, step: step))
        } else {
            self
        }
    }

    /// Digits (spec §5.4): `.contentTransition(.numericText())` since iOS 17; on iOS 16 and with
    /// Reduce Motion — a plain change (crossfade).
    func adaptiveNumericTransition(countsDown: Bool = true) -> some View {
        modifier(NumericTransition(countsDown: countsDown))
    }
}

extension Animation {
    /// System curve (spec §5.4): `.smooth` since iOS 17, `.easeInOut` on iOS 16.
    static var adaptiveSmooth: Animation {
        if #available(iOS 17.0, *) {
            return .smooth
        }
        return .easeInOut
    }
}

private struct WidgetLookReader16: ViewModifier {
    @Environment(\.widgetRenderingMode) private var renderingMode

    func body(content: Content) -> some View {
        content.environment(\.widgetLook, WidgetLook(isTinted: renderingMode != .fullColor, hasBackground: true))
    }
}

@available(iOS 17.0, *)
private struct WidgetLookReader17: ViewModifier {
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var showsBackground

    func body(content: Content) -> some View {
        content.environment(\.widgetLook, WidgetLook(isTinted: renderingMode != .fullColor, hasBackground: showsBackground))
    }
}

@available(iOS 17.0, *)
private struct DayTransition17<ID: Hashable>: ViewModifier {
    let id: ID
    let step: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .id(id)
            .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.push(from: step < 0 ? .leading : .trailing))
    }
}

private struct NumericTransition: ViewModifier {
    let countsDown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            if reduceMotion {
                content
            } else {
                content.contentTransition(.numericText(countsDown: countsDown))
            }
        } else {
            content
        }
    }
}

extension View {
    /// Lock screen widgets (spec §6.3): the widget draws the `AccessoryWidgetBackground` itself,
    /// but on iOS 17+ the system needs a `containerBackground` — we give it an empty one.
    @ViewBuilder
    func adaptiveAccessoryBackground() -> some View {
        if #available(iOS 17.0, *) {
            self.containerBackground(for: .widget) { Color.clear }
        } else {
            self
        }
    }
}

extension WidgetConfiguration {
    /// On iOS 17+ the system adds its own margins around the widget; our paddings are our own, per the design.
    func adaptiveContentMarginsDisabled() -> some WidgetConfiguration {
        if #available(iOS 17.0, *) {
            return self.contentMarginsDisabled()
        } else {
            return self
        }
    }
}
