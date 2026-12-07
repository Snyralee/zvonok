import SwiftUI
import UIKit

/// Theme of the widgets and the app (spec §6.2).
enum ThemeMode: String, Codable, CaseIterable, Identifiable {
    case auto, light, dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return L10n.text("Auto")
        case .light: return L10n.text("Light")
        case .dark: return L10n.text("Dark")
        }
    }

    /// For `.preferredColorScheme` in the app (spec §5.3): `nil` — follow the system.
    var colorScheme: ColorScheme? {
        switch self {
        case .auto: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    /// Whether the palette is dark for the `system` color scheme.
    func isDark(system: ColorScheme) -> Bool {
        switch self {
        case .auto: return system == .dark
        case .light: return false
        case .dark: return true
        }
    }
}

/// Accents from Settings (spec §6.2, table).
enum AccentPreset: String, Codable, CaseIterable, Identifiable {
    case ice, mint, sunset, lilac, garnet, mono

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ice: return L10n.text("Ice")
        case .mint: return L10n.text("Mint")
        case .sunset: return L10n.text("Sunset")
        case .lilac: return L10n.text("Lilac")
        case .garnet: return L10n.text("Garnet")
        case .mono: return L10n.text("Mono")
        }
    }

    /// Ring gradient: color 1 → color 2.
    func ring(dark: Bool) -> (Color, Color) {
        switch self {
        case .ice: return (Color(hex: 0x5EE7FF), Color(hex: 0x7A5CFF))
        case .mint: return (Color(hex: 0x7DFFB0), Color(hex: 0x16B8A6))
        case .sunset: return (Color(hex: 0xFFCF5C), Color(hex: 0xFF6A3D))
        case .lilac: return (Color(hex: 0xFF8AD8), Color(hex: 0xA35CFF))
        case .garnet: return (Color(hex: 0xFF6B6B), Color(hex: 0xFF2D55))
        case .mono: return dark ? (Color(hex: 0xFFFFFF), Color(hex: 0x9AA0AA)) : (Color(hex: 0x3A3D44), Color(hex: 0x15151A))
        }
    }

    /// Colors for the background glow and tiles — always as in the dark theme (`--a1`, `--a2` in the design).
    var baseColors: (Color, Color) { ring(dark: true) }

    /// Accent text.
    func text(dark: Bool) -> Color {
        Color(hex: textHex(dark: dark))
    }

    /// Accent text with Increase Contrast (spec §5.5): lighter on dark, darker on light.
    func text(dark: Bool, increasedContrast: Bool) -> Color {
        guard increasedContrast else { return text(dark: dark) }
        let hex = textHex(dark: dark)
        return Color(hex: dark ? Color.blend(hex, with: 0xFFFFFF, amount: 0.35) : Color.blend(hex, with: 0x000000, amount: 0.3))
    }

    func textHex(dark: Bool) -> UInt32 {
        switch self {
        case .ice: return dark ? 0x7FE3FF : 0x4B39D6
        case .mint: return dark ? 0x7DFFB0 : 0x0B8A7C
        case .sunset: return dark ? 0xFFB35C : 0xE0501F
        case .lilac: return dark ? 0xFF9EE0 : 0x8A3FE0
        case .garnet: return dark ? 0xFF7B8A : 0xD81B40
        case .mono: return dark ? 0xFFFFFF : 0x3A3D44
        }
    }
}

/// Settings shared by the app and widgets (`settings.json` in the App Group).
/// Unknown and missing fields get default values,
/// so later stages can add settings without migrations.
struct AppSettings: Codable, Hashable {
    static let fileName = "settings.json"

    var theme: ThemeMode = .auto
    var accent: AccentPreset = .ice
    var showRooms = true

    // Notifications (spec §5 items 3 and 8). Off by default: permission is asked on first enable.
    var notificationsEnabled = false
    /// "N minutes before a lesson": 0, 1, 2, 3, 5, 10.
    var notifyMinutesBefore = 5
    /// "At the end of a lesson".
    var notifyLessonEnd = false

    /// Live Activity (spec §5 item 3): start when the app opens on a school day.
    var liveActivityAutoStart = false

    static let notifyMinuteChoices = [0, 1, 2, 3, 5, 10]

    init(
        theme: ThemeMode = .auto,
        accent: AccentPreset = .ice,
        showRooms: Bool = true,
        notificationsEnabled: Bool = false,
        notifyMinutesBefore: Int = 5,
        notifyLessonEnd: Bool = false,
        liveActivityAutoStart: Bool = false
    ) {
        self.theme = theme
        self.accent = accent
        self.showRooms = showRooms
        self.notificationsEnabled = notificationsEnabled
        self.notifyMinutesBefore = notifyMinutesBefore
        self.notifyLessonEnd = notifyLessonEnd
        self.liveActivityAutoStart = liveActivityAutoStart
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        theme = (try? container.decodeIfPresent(ThemeMode.self, forKey: .theme)) ?? .auto
        accent = (try? container.decodeIfPresent(AccentPreset.self, forKey: .accent)) ?? .ice
        showRooms = (try? container.decodeIfPresent(Bool.self, forKey: .showRooms)) ?? true
        notificationsEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .notificationsEnabled)) ?? false
        let minutes = (try? container.decodeIfPresent(Int.self, forKey: .notifyMinutesBefore)) ?? 5
        notifyMinutesBefore = Self.notifyMinuteChoices.contains(minutes) ? minutes : 5
        notifyLessonEnd = (try? container.decodeIfPresent(Bool.self, forKey: .notifyLessonEnd)) ?? false
        liveActivityAutoStart = (try? container.decodeIfPresent(Bool.self, forKey: .liveActivityAutoStart)) ?? false
    }

    static func load(from store: AppGroupStore = .shared) -> AppSettings {
        store.read(AppSettings.self, from: fileName) ?? AppSettings()
    }

    func save(to store: AppGroupStore = .shared) throws {
        try store.write(self, to: Self.fileName)
    }
}

/// Widget palette for the chosen theme and accent (spec §6.2, variables from the design).
struct WidgetPalette {
    let isDark: Bool
    let accent: AccentPreset
    /// Ring: color 1 → color 2.
    let ring1: Color
    let ring2: Color
    /// `--a1`, `--a2` — segments, tiles, the "next" icon.
    let a1: Color
    let a2: Color
    /// `--ac` — accent text.
    let accentText: Color
    let foreground: Color
    let track: Color
    let soft: Color
    let line: Color
    /// Solid theme color (iOS 26+ and the base of the underlay).
    let surface: Color
    let border: Color

    /// With Increase Contrast (spec §5.5) — colors with their increased-contrast variant.
    let increasedContrast: Bool

    /// The change mark is a fixed system orange, independent of the accent.
    /// With Increase Contrast the increased-contrast variant of system orange is used
    /// (light theme `#C93400`, dark `#FFB340`); otherwise always `#FF9F0A`.
    static let changeOrange = Color(UIColor { (traits: UITraitCollection) -> UIColor in
        guard traits.accessibilityContrast == .high else { return UIColor(hex: 0xFF9F0A) }
        return traits.userInterfaceStyle == .dark ? UIColor(hex: 0xFFB340) : UIColor(hex: 0xC93400)
    })

    var cancelRed: Color {
        if increasedContrast {
            return isDark ? Color(hex: 0xFF9A9A) : Color(hex: 0xB5121B)
        }
        return isDark ? Color(hex: 0xFF6B6B) : Color(hex: 0xE0383E)
    }

    /// Muted text (`.mu` in the design).
    static let mutedOpacity = 0.62
    static let mutedOpacityHighContrast = 0.8

    /// The scheme the widget is drawn in (the theme may be forced).
    var colorScheme: ColorScheme { isDark ? .dark : .light }

    init(theme: ThemeMode, accent: AccentPreset, system: ColorScheme, increasedContrast: Bool = false) {
        let dark = theme.isDark(system: system)
        isDark = dark
        self.accent = accent
        self.increasedContrast = increasedContrast
        let ring = accent.ring(dark: dark)
        ring1 = ring.0
        ring2 = ring.1
        // In the light theme a white Mono is invisible on the underlay — use the ring colors.
        let base = (!dark && accent == .mono) ? ring : accent.baseColors
        a1 = base.0
        a2 = base.1
        accentText = accent.text(dark: dark, increasedContrast: increasedContrast)
        // Increase Contrast: the track, tiles and separators are more visible.
        let boost = increasedContrast ? 1.8 : 1.0
        if dark {
            foreground = .white
            track = Color.white.opacity(0.13 * boost)
            soft = Color.white.opacity(0.10 * boost)
            line = Color.white.opacity(0.12 * boost)
            surface = Color(hex: 0x0E0C16)
            border = Color.white.opacity(0.13)
        } else {
            foreground = Color(hex: 0x15151A)
            track = Color.black.opacity(0.08 * boost)
            soft = Color.black.opacity(0.05 * boost)
            line = Color.black.opacity(0.08 * boost)
            surface = Color(hex: 0xF6F5FA)
            border = Color.white.opacity(0.70)
        }
    }

    init(settings: AppSettings, system: ColorScheme, contrast: ColorSchemeContrast = .standard) {
        self.init(theme: settings.theme, accent: settings.accent, system: system, increasedContrast: contrast == .increased)
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension Color {
    /// A mix of two `0xRRGGBB` colors: `amount` = 0 — the first, 1 — the second.
    static func blend(_ first: UInt32, with second: UInt32, amount: Double) -> UInt32 {
        func channel(_ value: UInt32, _ shift: UInt32) -> Double { Double((value >> shift) & 0xFF) }
        func mix(_ shift: UInt32) -> UInt32 {
            let value = channel(first, shift) * (1 - amount) + channel(second, shift) * amount
            return UInt32(max(0, min(255, value.rounded()))) << shift
        }
        return mix(16) | mix(8) | mix(0)
    }

    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}
