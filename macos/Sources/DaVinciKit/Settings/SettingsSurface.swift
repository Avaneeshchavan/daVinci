import AppKit
import SwiftUI

/// The Settings surfaces for one appearance, derived from the effective
/// terminal palette background. The window, the sidebar and the cards share
/// one base, so a theme or appearance change moves the whole shell in one
/// redraw. Increase Contrast is read when a tone resolves, and `revision`
/// makes SwiftUI re-read it when the system posts an accessibility change.
struct SettingsSurface: Equatable {
    var dark: Bool
    /// `window.tintWithTheme`: false keeps the neutral system grouped tones
    /// and lets the sidebar material show without a tint.
    var tinted = true
    var revision = 0

    var content: Color { color(.content) }
    var card: Color { color(.card) }
    var searchField: Color { color(.searchField) }
    var field: Color { color(.field) }
    var control: Color { color(.control) }
    var selection: Color { color(.selection) }
    var hover: Color { color(.hover) }

    /// The sidebar tint over the behind-window material. The material still
    /// shows the desktop; the tint settles the measured native tone.
    var sidebarOverlay: Color {
        guard tinted else { return .clear }
        return color(.sidebar).opacity(
            dark
                ? DesignTokens.Settings.sidebarTintAlphaDark
                : DesignTokens.Settings.sidebarTintAlphaLight
        )
    }

    func color(_ tone: DesignTokens.Settings.Surface.Tone) -> Color {
        Color(
            nsColor: DesignTokens.Settings.Surface.resolve(tone, dark: dark, tinted: tinted)
        )
    }
}

private struct SettingsSurfaceKey: EnvironmentKey {
    static let defaultValue = SettingsSurface(dark: false)
}

extension EnvironmentValues {
    /// The derived Settings tones. `SettingsView` sets it once for the sidebar,
    /// the detail column and every card.
    var settingsSurface: SettingsSurface {
        get { self[SettingsSurfaceKey.self] }
        set { self[SettingsSurfaceKey.self] = newValue }
    }
}
