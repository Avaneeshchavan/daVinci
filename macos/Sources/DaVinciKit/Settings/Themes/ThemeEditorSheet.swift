import AppKit
import SwiftUI
import TerminalView

/// The create/edit sheet for a custom theme. It edits a full palette: four
/// base colours and the sixteen ANSI entries, with the same card the gallery
/// shows as the live preview.
struct ThemeEditorSheet: View {
    let title: String
    let variant: TerminalThemeVariant
    let onSave: (TerminalThemeDefinition) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var background: Color
    @State private var foreground: Color
    @State private var cursor: Color
    @State private var selection: Color
    @State private var ansi: [Color]

    init(
        title: String,
        base: TerminalThemeDefinition,
        onSave: @escaping (TerminalThemeDefinition) -> Void
    ) {
        self.title = title
        self.variant = base.variant
        self.onSave = onSave
        _name = State(initialValue: base.name)
        _background = State(initialValue: base.palette.background.swiftUIColor)
        _foreground = State(initialValue: base.palette.foreground.swiftUIColor)
        _cursor = State(initialValue: base.palette.cursor.swiftUIColor)
        _selection = State(initialValue: base.palette.selection.swiftUIColor)
        _ansi = State(initialValue: base.palette.ansi.map(\.swiftUIColor))
    }

    private var draftPalette: TerminalPalette {
        let background = Self.rgba(background)
        let foreground = Self.rgba(foreground)
        let cursor = Self.rgba(cursor)
        let inks = [RGBAColor(gray: 0), RGBAColor(gray: 1), foreground, background]
        let cursorText = inks.max {
            ThemeContrast.ratio($0, cursor) < ThemeContrast.ratio($1, cursor)
        } ?? RGBAColor(gray: 0)
        return TerminalPalette(
            foreground: foreground,
            background: background,
            cursor: cursor,
            cursorText: cursorText,
            selection: Self.rgba(selection),
            ansi: ansi.map(Self.rgba)
        )
    }

    private var draftTheme: TerminalThemeDefinition {
        TerminalThemeDefinition(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            variant: variant,
            palette: draftPalette,
            source: .custom
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.xxl) {
            Text(title)
                .font(.headline)
            TextField("Theme name", text: $name)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Theme name")

            HStack(spacing: DesignTokens.Space.l) {
                ColorPicker(
                    "Background",
                    selection: $background,
                    supportsOpacity: false
                )
                ColorPicker(
                    "Text",
                    selection: $foreground,
                    supportsOpacity: false
                )
                ColorPicker(
                    "Cursor",
                    selection: $cursor,
                    supportsOpacity: false
                )
                ColorPicker(
                    "Selection",
                    selection: $selection,
                    supportsOpacity: false
                )
            }

            VStack(alignment: .leading, spacing: DesignTokens.Space.m) {
                Text("Normal")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                swatches(0..<8)
                Text("Bright")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                swatches(8..<16)
            }

            HStack {
                Spacer()
                ThemeCardContent(palette: draftPalette)
                Spacer()
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    onSave(draftTheme)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(DesignTokens.Space.xxl)
        .frame(width: DesignTokens.SettingsThemes.editorWidth)
    }

    private func swatches(_ range: Range<Int>) -> some View {
        HStack(spacing: DesignTokens.SettingsThemes.editorSwatchSpacing) {
            ForEach(range, id: \.self) { index in
                ColorPicker(
                    "ANSI \(index)",
                    selection: $ansi[index],
                    supportsOpacity: false
                )
                .labelsHidden()
                .frame(
                    width: DesignTokens.SettingsThemes.editorSwatch,
                    height: DesignTokens.SettingsThemes.editorSwatch
                )
            }
        }
    }

    private static func rgba(_ color: Color) -> RGBAColor {
        let resolved = NSColor(color).usingColorSpace(.sRGB) ?? .black
        return RGBAColor(
            red: resolved.redComponent,
            green: resolved.greenComponent,
            blue: resolved.blueComponent,
            alpha: resolved.alphaComponent
        )
    }
}
