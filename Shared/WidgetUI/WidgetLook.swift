import SwiftUI

/// How the system draws the widget (spec §5.5, §6.2). Read from the environment by the wrapper
/// `adaptiveWidgetLook()` (Shared/Compat) so widget views don't check the iOS version.
struct WidgetLook: Hashable {
    /// Tinted / Clear mode (iOS 18/26): the system recolors the content itself,
    /// our colors only work as a mask.
    var isTinted = false
    /// The system draws our background (`showsWidgetContainerBackground`, iOS 17+).
    var hasBackground = true

    /// Gradients are replaced by a solid color.
    var usesSolidColors: Bool { isTinted || !hasBackground }

    static let standard = WidgetLook()
}

private struct WidgetLookKey: EnvironmentKey {
    static let defaultValue = WidgetLook.standard
}

extension EnvironmentValues {
    var widgetLook: WidgetLook {
        get { self[WidgetLookKey.self] }
        set { self[WidgetLookKey.self] = newValue }
    }
}
