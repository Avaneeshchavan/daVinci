import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Shortcuts: the whole catalogue, the global keys and the user's own
/// shortcuts. Every row records a real chord and every change reaches the
/// registry, the menu bar or the shortcuts file through `SettingsModel`.
struct ShortcutsPane: View {
    @ObservedObject var model: SettingsModel
    let query: String

    @State private var filter: String
    @State private var conflict: ConflictPrompt?
    @State private var rejection: Rejection?
    @State private var editor: CustomShortcutEditor?
    @State private var fileError: String?

    init(model: SettingsModel, query: String = "") {
        self.model = model
        self.query = query
        _filter = State(initialValue: query)
    }

    private var store: ShortcutPreferencesStore? { model.shortcutPreferences }

    private static let filterTitle = "Filter Shortcuts\u{2026}"

    var body: some View {
        SettingsForm(model: model) {
            Section {
                TextField(
                    Self.filterTitle,
                    text: $filter,
                    prompt: Text(Self.filterTitle)
                )
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
                .accessibilityLabel(Self.filterTitle)
                SettingsFooterNote(
                    "Shortcuts set here override the config file. "
                        + "Type a key like cmd+k to see what it does."
                )
            }

            globalSection
            actionSections
            customSection

            if let fileError {
                Section {
                    Label(fileError, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }
            if let saveError = store?.saveError {
                Section {
                    Label(saveError, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }
        }
        .onChange(of: query) { _, next in
            if filter.isEmpty { filter = next }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Restore Default Shortcuts\u{2026}") { confirmRestore() }
                    Divider()
                    Button("Import Shortcuts\u{2026}") { importShortcuts() }
                    Button("Export Shortcuts\u{2026}") { exportShortcuts() }
                    Button("Open Shortcuts File") { openShortcutsFile() }
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
                .menuIndicator(.hidden)
                .help("Shortcut file actions")
            }
        }
        .sheet(item: $editor) { editor in
            CustomShortcutSheet(
                model: model,
                existing: editor.shortcut,
                onClose: { self.editor = nil }
            )
        }
    }

    // MARK: - Sections

    private var globalSection: some View {
        let rows = GlobalShortcutAction.allCases.filter {
            ShortcutSearch.matches(
                filter,
                title: $0.title,
                detail: $0.detail,
                binding: model.shortcutPreferences?.globalBinding(for: $0)
            )
        }
        return Group {
            if !rows.isEmpty {
                Section {
                    ForEach(rows) { action in
                        globalRow(action)
                        if let conflict, conflict.target == .global(action) {
                            conflictRow(conflict)
                        }
                        if let rejection, rejection.target == .global(action) {
                            messageRow(rejection.message)
                        }
                    }
                } header: {
                    Text("Global")
                } footer: {
                    SettingsFooterNote(
                        "These work from any app, even when daVinci is in the background."
                    )
                }
            }
        }
    }

    @ViewBuilder private var actionSections: some View {
        ForEach(ShortcutAction.Group.allCases) { group in
            let visible = group.actions.filter {
                ShortcutSearch.matches(
                    filter,
                    action: $0,
                    binding: model.currentShortcut(for: $0)
                )
            }
            if !visible.isEmpty {
                Section {
                    ForEach(visible) { action in
                        actionRow(action)
                        if let conflict, conflict.target == .action(action) {
                            conflictRow(conflict)
                        }
                        if let rejection, rejection.target == .action(action) {
                            messageRow(rejection.message)
                        }
                    }
                } header: {
                    Text(group.rawValue)
                }
            }
        }
    }

    private var customSection: some View {
        let shortcuts = store?.preferences.custom.filter {
            ShortcutSearch.matches(filter, title: $0.name, detail: $0.detail, binding: $0.binding)
        } ?? []
        return Group {
            if store != nil, !(filterningCustomAway(shortcuts)) {
                Section {
                    ForEach(shortcuts) { shortcut in
                        customRow(shortcut)
                    }
                    HStack {
                        Spacer()
                        Button("Add Custom Shortcut\u{2026}") {
                            editor = CustomShortcutEditor(shortcut: nil)
                        }
                        .buttonBorderShape(.capsule)
                    }
                } header: {
                    Text("Custom")
                } footer: {
                    SettingsFooterNote(
                        "Send text, run a command or open a file with your own key. "
                            + "Custom shortcuts are saved in the shortcuts file."
                    )
                }
            }
        }
    }

    /// While a query is typed, an empty Custom section would still show its
    /// button and hide the fact that nothing matches.
    private func filterningCustomAway(_ shortcuts: [CustomShortcut]) -> Bool {
        !filter.trimmingCharacters(in: .whitespaces).isEmpty && shortcuts.isEmpty
    }

    // MARK: - Rows

    private func actionRow(_ action: ShortcutAction) -> some View {
        let binding = model.currentShortcut(for: action)
        return ShortcutRowView(
            title: action.title,
            detail: action.detail,
            binding: binding,
            accessibilityTitle: action.title,
            onRecord: { record($0, for: action) }
        )
        .contextMenu {
            Button("Reset to Default") { model.restoreDefaultShortcut(action) }
                .disabled(binding == model.defaultShortcut(for: action))
            Button("Clear") { apply(nil, to: .action(action)) }
                .disabled(binding == nil)
        }
    }

    private func globalRow(_ action: GlobalShortcutAction) -> some View {
        let binding = store?.globalBinding(for: action)
        return ShortcutRowView(
            title: action.title,
            detail: action.detail,
            binding: binding,
            accessibilityTitle: action.title,
            onRecord: { record($0, for: action) }
        )
        .contextMenu {
            Button("Clear") { apply(nil, to: .global(action)) }
                .disabled(binding == nil)
        }
    }

    private func customRow(_ shortcut: CustomShortcut) -> some View {
        HStack(spacing: DesignTokens.Space.m) {
            VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
                Text(shortcut.name)
                Text(shortcut.detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: DesignTokens.Space.m)
            Text(shortcut.binding.display)
                .font(.body)
                .fontWeight(.medium)
                .lineLimit(1)
                .padding(.horizontal, DesignTokens.Space.s)
                .frame(
                    width: DesignTokens.SettingsShortcuts.recorderWidth,
                    height: DesignTokens.SettingsShortcuts.recorderHeight
                )
                .background(
                    RoundedRectangle(
                        cornerRadius: DesignTokens.Radius.control,
                        style: .continuous
                    )
                    .fill(Color(nsColor: DesignTokens.SettingsShortcuts.recorderFill))
                )
                .accessibilityLabel("\(shortcut.name) shortcut")
                .accessibilityValue(shortcut.binding.description)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            editor = CustomShortcutEditor(shortcut: shortcut)
        }
        .contextMenu {
            Button("Edit\u{2026}") { editor = CustomShortcutEditor(shortcut: shortcut) }
            Button("Delete", role: .destructive) { store?.remove(shortcut) }
        }
    }

    private func conflictRow(_ prompt: ConflictPrompt) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
            Text("Used by \(prompt.owner.title). Replace?")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: DesignTokens.Space.m) {
                Button("Replace") { replace(prompt) }
                    .buttonBorderShape(.capsule)
                Button("Cancel") { conflict = nil }
                    .buttonBorderShape(.capsule)
            }
        }
        .padding(.leading, DesignTokens.Space.xxs)
    }

    private func messageRow(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.circle")
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    // MARK: - Recording

    private enum Target: Equatable {
        case action(ShortcutAction)
        case global(GlobalShortcutAction)
    }

    private struct ConflictPrompt: Equatable {
        let target: Target
        let binding: ShortcutBinding
        let owner: ShortcutConflict
    }

    private struct Rejection: Equatable {
        let target: Target
        let message: String
    }

    private func record(_ binding: ShortcutBinding?, for action: ShortcutAction) {
        record(binding, target: .action(action))
    }

    private func record(_ binding: ShortcutBinding?, for action: GlobalShortcutAction) {
        record(binding, target: .global(action))
    }

    private func record(_ binding: ShortcutBinding?, target: Target) {
        conflict = nil
        rejection = nil
        guard let binding else {
            apply(nil, to: target)
            return
        }
        if let reason = model.rejection(for: binding) {
            rejection = Rejection(target: target, message: reason)
            return
        }
        let excluded: ShortcutAction?
        if case .action(let action) = target { excluded = action } else { excluded = nil }
        if let owner = model.conflict(for: binding, excluding: excluded) {
            conflict = ConflictPrompt(target: target, binding: binding, owner: owner)
            return
        }
        apply(binding, to: target)
    }

    private func apply(_ binding: ShortcutBinding?, to target: Target) {
        switch target {
        case .action(let action):
            model.setShortcut(action, to: binding)
        case .global(let action):
            store?.setGlobal(action, to: binding)
        }
    }

    private func replace(_ prompt: ConflictPrompt) {
        conflict = nil
        switch prompt.target {
        case .action(let action):
            if case .action(let other) = prompt.owner {
                model.replaceShortcut(action, with: prompt.binding, clearing: other)
            } else {
                model.clear(prompt.owner)
                model.setShortcut(action, to: prompt.binding)
            }
        case .global(let action):
            model.clear(prompt.owner)
            store?.setGlobal(action, to: prompt.binding)
        }
    }

    // MARK: - File menu

    private func confirmRestore() {
        let alert = NSAlert()
        alert.messageText = "Restore Default Shortcuts?"
        alert.informativeText =
            "Every action returns to its shipped key and your custom shortcuts are removed."
        alert.addButton(withTitle: "Restore")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        model.restoreAllDefaultShortcuts()
        store?.restoreDefaults()
    }

    private func importShortcuts() {
        guard let store else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [
            UTType(filenameExtension: "toml") ?? .plainText,
            .plainText,
        ]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        switch store.read(from: url) {
        case .success(let preferences):
            store.replace(with: preferences)
        case .failure(let error):
            fileError = error.message
        }
    }

    private func exportShortcuts() {
        guard let store else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = ShortcutPreferencesFile.fileName
        panel.allowedContentTypes = [UTType(filenameExtension: "toml") ?? .plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if case .failure(let error) = store.export(to: url) {
            fileError = error.message
        }
    }

    private func openShortcutsFile() {
        guard let store else { return }
        store.saveNow()
        if !NSWorkspace.shared.open(store.fileURL) {
            NSWorkspace.shared.activateFileViewerSelecting([store.fileURL])
        }
    }
}

/// One catalogue row: the command on the left and the same recorder on the
/// right. The recorder draws its own pill; hover adds the clear control, and
/// the context menu offers the same two actions as a right-click on the key.
private struct ShortcutRowView: View {
    let title: String
    let detail: String
    let binding: ShortcutBinding?
    let accessibilityTitle: String
    let onRecord: (ShortcutBinding?) -> Void

    @State private var hovered = false
    @State private var recording = false

    var body: some View {
        HStack(spacing: DesignTokens.Space.m) {
            VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
                Text(title)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: DesignTokens.Space.m)
            ZStack(alignment: .trailing) {
                ShortcutRecorder(
                    title: accessibilityTitle,
                    binding: binding,
                    onChange: onRecord,
                    onRecordingChange: { state in
                        recording = state
                        if state { hovered = false }
                    }
                )
                .frame(
                    width: DesignTokens.SettingsShortcuts.recorderWidth,
                    height: DesignTokens.SettingsShortcuts.recorderHeight
                )
                if hovered, binding != nil, !recording {
                    Button {
                        onRecord(nil)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("Clear Shortcut")
                    .accessibilityLabel("Clear \(accessibilityTitle) shortcut")
                    .padding(.trailing, DesignTokens.Space.s)
                }
            }
            .background(
                RoundedRectangle(
                    cornerRadius: DesignTokens.Radius.control,
                    style: .continuous
                )
                .fill(
                    Color(
                        nsColor: binding == nil
                            ? DesignTokens.SettingsShortcuts.recorderUnboundFill
                            : DesignTokens.SettingsShortcuts.recorderFill
                    )
                )
            )
            .overlay {
                if recording {
                    RoundedRectangle(
                        cornerRadius: DesignTokens.Radius.control,
                        style: .continuous
                    )
                    .strokeBorder(
                        Color(nsColor: .controlAccentColor),
                        lineWidth: DesignTokens.SettingsShortcuts.recorderRing
                    )
                }
            }
            .onHover { hovered = $0 }
            .accessibilityElement(children: .contain)
        }
    }
}

/// The one filter for shortcut rows. The window's search field and the pane's
/// own field share it, so a search for a key shows the matching actions.
public enum ShortcutFilter {
    public static func matches(
        _ query: String,
        action: ShortcutAction,
        binding: ShortcutBinding?
    ) -> Bool {
        ShortcutSearch.matches(query, action: action, binding: binding)
    }

    @MainActor
    public static func matches(_ query: String, model: SettingsModel) -> Bool {
        ShortcutAction.allCases.contains {
            matches(query, action: $0, binding: model.currentShortcut(for: $0))
        }
    }
}

/// The editor the sheet edits: a new shortcut when `shortcut` is nil, the
/// existing row otherwise.
struct CustomShortcutEditor: Identifiable {
    let id = UUID()
    let shortcut: CustomShortcut?
}
