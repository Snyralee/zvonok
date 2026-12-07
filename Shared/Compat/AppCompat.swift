import SwiftUI

// Liquid Glass in the app (spec §1.3, §5.3–5.5). All #available checks live only here.
// On iOS 16–25 the wrappers change nothing: the app looks as it does now, native for its version.
// App-only: this file is not part of the widget extension (project.yml).

extension View {
    /// The ring card on Today (spec §5.3, §5.4): on iOS 26+ live glass
    /// `.glassEffect(.regular.interactive(), in: .rect(cornerRadius: 28))` instead of a list tile;
    /// with Reduce Motion it does not react to touch (squeeze and bounce are motion).
    /// On iOS 16–25 a regular list tile (`secondarySystemGroupedBackground`).
    func adaptiveGlassCard(cornerRadius: CGFloat = 28) -> some View {
        modifier(GlassCard(cornerRadius: cornerRadius))
    }

    /// Action button (spec §1.3 `adaptiveGlassButton`, §5.4): on iOS 26+ a glass capsule
    /// `.glass` / `.glassProminent` (one prominent button per screen), a list row without its own tile.
    /// On iOS 16–25 a regular button row in the list, as now.
    @ViewBuilder
    func adaptiveGlassButton(prominent: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            Group {
                if prominent {
                    self.buttonStyle(.glassProminent)
                } else {
                    self.buttonStyle(.glass)
                }
            }
            .controlSize(.large)
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
        } else {
            self
        }
    }

    /// Label of the prominent (filled) button on iOS 26+: dark text on the light accent of the dark theme
    /// (`#00212B`, as in designs/native-ui.html), white on the dark accent of the light theme.
    /// Applied to the button's `label`; changes nothing on iOS 16–25.
    func adaptiveGlassProminentLabel() -> some View {
        modifier(GlassProminentLabel())
    }

    /// The tab bar minimizes when scrolling down (spec §5.3, §5.4) — iOS 26+.
    @ViewBuilder
    func adaptiveTabBarMinimize() -> some View {
        if #available(iOS 26.0, *) {
            self.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }

    /// A panel over the "wallpaper" on the widget preview screen: system glass on iOS 26+
    /// (no hand-made imitation, spec §5.5), a material on iOS 16–25, as now.
    @ViewBuilder
    func adaptivePanelBackground(cornerRadius: CGFloat) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        } else {
            self.background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }
}

private struct GlassProminentLabel: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.foregroundStyle(colorScheme == .dark ? Color(hex: 0x00212B) : Color.white)
        } else {
            content
        }
    }
}

private struct GlassCard: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .glassEffect(reduceMotion ? .regular : .regular.interactive(), in: .rect(cornerRadius: cornerRadius))
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
        } else {
            content
        }
    }
}
