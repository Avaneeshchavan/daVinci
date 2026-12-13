import SwiftUI
import TerminalView

/// Themes: the effective palette and the two palettes daVinci ships. The
/// colour scheme itself is a control on the Interface page, and it is shown
/// there exactly once.
struct ThemesPane: View {
    @ObservedObject var model: SettingsModel
    var query = ""

    @Environment(\.colorScheme) private var colorScheme

    private var effectiveCaption: String {
        switch model.appearance {
        case .system:
            return effectiveVariant == .dark
                ? "System appearance, currently Midnight."
                : "System appearance, currently Daylight."
        case .light:
            return "Always Daylight."
        case .dark:
            return "Always Midnight."
        }
    }

    private var effectiveVariant: TerminalThemeVariant {
        ThemePreviewResolver.variant(for: model.appearance, colorScheme: colorScheme)
    }

    var body: some View {
        SettingsForm(model: model) {
            SettingsSection("Effective Palette") {
                ThemePreview(variant: effectiveVariant)
                Text(effectiveCaption)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            SettingsSection("Shipped Themes") {
                HStack(alignment: .top, spacing: DesignTokens.Space.m) {
                    ShippedThemeCard(name: "Daylight", variant: .light)
                    ShippedThemeCard(name: "Midnight", variant: .dark)
                }
            } footer: {
                SettingsFooterNote(
                    "The terminal palette follows the appearance, set in Interface. daVinci ships these two palettes."
                )
            }
        }
    }
}

/// An informational card for one of the two palettes daVinci ships.
private struct ShippedThemeCard: View {
    let name: String
    let variant: TerminalThemeVariant

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.s) {
            ThemePreview(variant: variant)
            Text(name)
                .font(.body)
        }
        .padding(DesignTokens.Space.s)
        .background(
            RoundedRectangle(
                cornerRadius: DesignTokens.Radius.settingsCard,
                style: .continuous
            )
            .fill(Color(nsColor: DesignTokens.Surface.window))
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: DesignTokens.Radius.settingsCard,
                style: .continuous
            )
            .strokeBorder(
                Color(nsColor: .separatorColor),
                lineWidth: DesignTokens.Line.paneEdge
            )
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name) terminal palette")
    }
}
