import AppKit
import SwiftUI

/// The add and edit sheet for a custom shortcut. It records a real chord and
/// refuses one the catalogue, another custom shortcut or a global key already
/// uses; Replace clears that owner and takes the chord.
struct CustomShortcutSheet: View {
    @ObservedObject var model: SettingsModel
    let existing: CustomShortcut?
    let onClose: () -> Void

    @State private var name: String
    @State private var kind: CustomShortcutKind
    @State private var text: String
    @State private var target: RunCommandTarget
    @State private var binding: ShortcutBinding?
    @State private var conflict: ShortcutConflict?
    @State private var message: String?

    init(model: SettingsModel, existing: CustomShortcut?, onClose: @escaping () -> Void) {
        self.model = model
        self.existing = existing
        self.onClose = onClose
        _name = State(initialValue: existing?.name ?? "")
        _kind = State(initialValue: existing?.kind ?? .sendText)
        _text = State(initialValue: existing?.text ?? "")
        _target = State(initialValue: existing?.target ?? .newSession)
        _binding = State(initialValue: existing?.binding)
    }

    private var store: ShortcutPreferencesStore? { model.shortcutPreferences }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespaces)
    }

    private var canSave: Bool {
        !trimmedName.isEmpty && !text.isEmpty && binding != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.l) {
            Text(existing == nil ? "Add Custom Shortcut" : "Edit Custom Shortcut")
                .font(.headline)

            VStack(alignment: .leading, spacing: DesignTokens.Space.s) {
                field("Name") {
                    TextField("Name", text: $name)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Shortcut name")
                }
                field("Action") {
                    Picker("Action", selection: $kind) {
                        ForEach(CustomShortcutKind.allCases) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }
                if kind == .runCommand {
                    field("Open In") {
                        Picker("Open In", selection: $target) {
                            ForEach(RunCommandTarget.allCases) { target in
                                Text(target.title).tag(target)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                    }
                }
                field(textLabel) {
                    TextField(textPlaceholder, text: $text)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel(textLabel)
                }
                field("Shortcut") {
                    ShortcutRecorder(
                        title: trimmedName.isEmpty ? "Custom Shortcut" : trimmedName,
                        binding: binding
                    ) { recorded in
                        conflict = nil
                        message = nil
                        binding = recorded
                        if let recorded, let reason = model.rejection(for: recorded) {
                            message = reason
                        }
                    }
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
                }
            }

            if let message {
                Label(message, systemImage: "exclamationmark.circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let conflict {
                VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                    Text("Used by \(conflict.title). Replace?")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HStack(spacing: DesignTokens.Space.m) {
                        Button("Replace") { save(clearing: conflict) }
                            .buttonBorderShape(.capsule)
                        Button("Cancel") { self.conflict = nil }
                            .buttonBorderShape(.capsule)
                    }
                }
            }

            HStack {
                Spacer()
                Button("Cancel", action: onClose)
                    .keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
        }
        .padding(DesignTokens.Space.xxl)
        .frame(width: DesignTokens.SettingsShortcuts.sheetWidth)
    }

    private var textLabel: String {
        switch kind {
        case .sendText: "Text"
        case .runCommand: "Command"
        case .openURL: "URL"
        case .openFile: "Path"
        }
    }

    private var textPlaceholder: String {
        switch kind {
        case .sendText: "Text to send to the focused pane"
        case .runCommand: "Command to run in the shell"
        case .openURL: "https://example.com"
        case .openFile: "~/Documents"
        }
    }

    private func field<Content: View>(
        _ label: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Space.m) {
            Text(label)
                .frame(
                    width: DesignTokens.SettingsShortcuts.sheetLabelWidth,
                    alignment: .trailing
                )
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func save(clearing owner: ShortcutConflict? = nil) {
        guard canSave, let binding else { return }
        if owner == nil, let reason = model.rejection(for: binding) {
            message = reason
            return
        }
        if owner == nil, let found = model.conflict(for: binding, ignoringCustom: existing?.id) {
            conflict = found
            return
        }
        if let owner {
            model.clear(owner)
        }
        let shortcut = CustomShortcut(
            id: existing?.id ?? UUID(),
            name: trimmedName,
            binding: binding,
            kind: kind,
            text: text,
            target: target
        )
        if existing == nil {
            store?.add(shortcut)
        } else {
            store?.update(shortcut)
        }
        onClose()
    }
}
