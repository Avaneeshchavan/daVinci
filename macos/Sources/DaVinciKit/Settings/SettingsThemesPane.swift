import AppKit
import SwiftUI
import TerminalView

/// Themes: a gallery of light themes and a gallery of dark themes, each with
/// the palette that appearance uses. Custom themes live beside `config.toml`;
/// the Import card accepts a theme file. Appearance itself belongs to
/// Interface; this pane only chooses the colors.
struct ThemesPane: View {
    @ObservedObject var model: SettingsModel
    var query = ""

    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var gallery = ThemeGalleryModel()
    @State private var editor: ThemeEditorState?
    @State private var deleteCandidate: TerminalThemeDefinition?

    private struct ThemeEditorState: Identifiable {
        let id = UUID()
        let title: String
        let base: TerminalThemeDefinition
        let replacing: String?
    }

    private var filter: SettingsSearchFilter {
        SettingsSearchFilter(query: query, pane: .themes)
    }

    private var showsLight: Bool { filter.shows(.themeLight) }
    private var showsDark: Bool { filter.shows(.themeDark) }
    private var showsImport: Bool { filter.shows(.themeImport) }

    private var activeVariant: TerminalThemeVariant {
        colorScheme == .dark ? .dark : .light
    }

    private func customThemes(for variant: TerminalThemeVariant) -> [TerminalThemeDefinition] {
        gallery.customThemes.filter { $0.variant == variant }
    }

    private func selectedName(for variant: TerminalThemeVariant) -> String {
        variant == .dark ? model.themeDark : model.themeLight
    }

    private func selectedDefinition(for variant: TerminalThemeVariant) -> TerminalThemeDefinition {
        let pool = TerminalThemeSelection.builtInThemes(for: variant)
            + customThemes(for: variant)
        return pool.first { $0.name == selectedName(for: variant) }
            ?? (variant == .dark ? BuiltInThemes.midnight : BuiltInThemes.daylight)
    }

    var body: some View {
        SettingsForm(model: model) {
            if showsLight {
                themeSection(
                    title: "Light Mode",
                    variant: .light,
                    isActive: activeVariant == .light
                )
            }
            if showsDark {
                themeSection(
                    title: "Dark Mode",
                    variant: .dark,
                    isActive: activeVariant == .dark
                )
            }
            if showsImport {
                importSection
            }
            if filter.filtersControls, !showsLight, !showsDark, !showsImport {
                SettingsNoMatches(query: query)
            }
        }
        .sheet(item: $editor) { state in
            ThemeEditorSheet(title: state.title, base: state.base) { theme in
                gallery.save(theme, replacing: state.replacing)
            }
        }
        .alert(
            "Delete Theme?",
            isPresented: Binding(
                get: { deleteCandidate != nil },
                set: { if !$0 { deleteCandidate = nil } }
            ),
            presenting: deleteCandidate
        ) { theme in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                delete(theme)
            }
        } message: { theme in
            Text("\u{201C}\(theme.name)\u{201D} will be removed from the themes folder.")
        }
        .onAppear { reconcileSelection() }
        .onChange(of: gallery.customThemes) { _, _ in reconcileSelection() }
    }

    private func themeSection(
        title: String,
        variant: TerminalThemeVariant,
        isActive: Bool
    ) -> some View {
        let builtIns = TerminalThemeSelection.builtInThemes(for: variant)
        let customs = customThemes(for: variant)
        return Section {
            ThemeGalleryRow(
                label: "Built-in",
                themes: builtIns,
                selectedName: selectedName(for: variant),
                onSelect: { select($0, variant: variant) }
            )
            if !customs.isEmpty {
                ThemeGalleryRow(
                    label: "Custom",
                    themes: customs,
                    selectedName: selectedName(for: variant),
                    onSelect: { select($0, variant: variant) },
                    onEdit: { theme in
                        editor = ThemeEditorState(
                            title: "Edit Theme",
                            base: theme,
                            replacing: theme.name
                        )
                    },
                    onDuplicate: { gallery.duplicate($0) },
                    onReveal: { gallery.reveal($0) },
                    onDelete: { deleteCandidate = $0 }
                )
            }
        } header: {
            HStack(spacing: 0) {
                Text(title)
                    .font(.headline)
                if isActive {
                    Text(" \u{2014} Active")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: DesignTokens.Space.m)
                Button {
                    newTheme(variant: variant)
                } label: {
                    Label("New", systemImage: "plus.circle")
                }
                .buttonStyle(.borderless)
                .font(.body)
                .accessibilityLabel("New \(title.lowercased()) theme")
            }
        }
    }

    private var importSection: some View {
        Section {
            SettingsControlRow(
                title: "Import a theme file",
                detail: "Themes are filed under Light or Dark by their background colour."
            ) {
                Button("Import…") {
                    ThemeImporter.present(store: gallery.store) { _ in
                        gallery.reload()
                    }
                }
                .buttonBorderShape(.capsule)
            }
        } header: {
            Text("Import Theme")
                .font(.headline)
        }
    }

    private func select(_ theme: TerminalThemeDefinition, variant: TerminalThemeVariant) {
        switch variant {
        case .light:
            model.themeLight = theme.name
            model.commitThemeLight()
        case .dark:
            model.themeDark = theme.name
            model.commitThemeDark()
        }
    }

    private func newTheme(variant: TerminalThemeVariant) {
        editor = ThemeEditorState(
            title: "New Theme",
            base: selectedDefinition(for: variant),
            replacing: nil
        )
    }

    private func delete(_ theme: TerminalThemeDefinition) {
        gallery.delete(theme)
        if model.themeLight == theme.name {
            model.themeLight = BuiltInThemes.defaultLightName
            model.commitThemeLight()
        }
        if model.themeDark == theme.name {
            model.themeDark = BuiltInThemes.defaultDarkName
            model.commitThemeDark()
        }
    }

    /// A custom theme can disappear while it is selected, either here or in
    /// another window. Fall back to the shipped default so the config never
    /// keeps a name the gallery cannot show.
    private func reconcileSelection() {
        for variant in [TerminalThemeVariant.light, .dark] {
            let name = selectedName(for: variant)
            let pool = TerminalThemeSelection.builtInThemes(for: variant)
                + customThemes(for: variant)
            guard !pool.contains(where: { $0.name == name }) else { continue }
            select(
                variant == .dark ? BuiltInThemes.midnight : BuiltInThemes.daylight,
                variant: variant
            )
        }
    }
}
