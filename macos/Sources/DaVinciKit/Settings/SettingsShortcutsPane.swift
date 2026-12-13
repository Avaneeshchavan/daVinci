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
    @State private var rejection: Rejection?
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
            SettingsFieldSection {
                SettingsFilterField(title: Self.filterTitle, text: $filter)
            } footer: {
                SettingsFooterNote(
                    "Shortcuts set here override the config file. "
                        + "Type a key like cmd+k to see what it does."
                )
            }

            globalSection
            actionSections

            if showsNoResults {
                // A header-only section draws no card, so the system search
                // view sits on the content background exactly where the
                // grouped sections would start.
                Section(
                    content: { EmptyView() },
                    header: {
                        ContentUnavailableView.search(text: trimmedFilter)
                            .textCase(nil)
                            .frame(maxWidth: .infinity)
                            // The empty state is not a section heading, so it
                            // gives back the header's top gap and one notch
                            // more to sit 32 pt under the field's hint.
                            .padding(
                                .top,
                                -(DesignTokens.Settings.sectionHeaderGap
                                    + DesignTokens.Space.xs)
                            )
                    }
                )
            }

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
    }

    // MARK: - Sections

    private var trimmedFilter: String {
        filter.trimmingCharacters(in: .whitespaces)
    }

    /// The native search empty state appears exactly when a non-empty filter
    /// leaves no global row and no action row, and goes as soon as one does.
    private var showsNoResults: Bool {
        Self.showsNoResults(filter: filter, model: model)
    }

    static func showsNoResults(filter: String, model: SettingsModel) -> Bool {
        let trimmed = filter.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        let globalMatches = GlobalShortcutAction.allCases.contains {
            ShortcutSearch.matches(
                trimmed,
                title: $0.title,
                detail: $0.detail,
                binding: model.shortcutPreferences?.globalBinding(for: $0)
            )
        }
        guard !globalMatches else { return false }
        return !ShortcutAction.allCases.contains {
            ShortcutSearch.matches(
                trimmed,
                action: $0,
                binding: model.currentShortcut(for: $0)
            )
        }
    }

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
                SettingsSection("Global") {
                    ForEach(rows) { action in
                        globalRow(action)
                    }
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
                SettingsSection(group.rawValue) {
                    ForEach(visible) { action in
                        actionRow(action)
                    }
                }
            }
        }
    }

    // MARK: - Rows

    private func actionRow(_ action: ShortcutAction) -> some View {
        let binding = model.currentShortcut(for: action)
        return ShortcutRowView(
            title: action.title,
            detail: action.detail,
            binding: binding,
            message: rejection?.target == .action(action) ? rejection?.message : nil,
            accessibilityTitle: action.title,
            onRecord: { record($0, for: action) },
            onInvalid: {
                rejection = Rejection(
                    target: .action(action),
                    message: ShortcutRecorderDisplay.invalidChordMessage
                )
            },
            onCancel: { rejection = nil }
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
            message: rejection?.target == .global(action) ? rejection?.message : nil,
            accessibilityTitle: action.title,
            onRecord: { record($0, for: action) },
            onInvalid: {
                rejection = Rejection(
                    target: .global(action),
                    message: ShortcutRecorderDisplay.invalidChordMessage
                )
            },
            onCancel: { rejection = nil }
        )
        .contextMenu {
            Button("Clear") { apply(nil, to: .global(action)) }
                .disabled(binding == nil)
        }
    }

    // MARK: - Recording

    private struct ConflictPrompt {
        let target: ShortcutTarget
        let binding: ShortcutBinding
        let owner: ShortcutConflict
    }

    private struct Rejection: Equatable {
        let target: ShortcutTarget
        let message: String
    }

    private func record(_ binding: ShortcutBinding?, for action: ShortcutAction) {
        record(binding, target: .action(action))
    }

    private func record(_ binding: ShortcutBinding?, for action: GlobalShortcutAction) {
        record(binding, target: .global(action))
    }

    private func record(_ binding: ShortcutBinding?, target: ShortcutTarget) {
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
            presentConflict(
                ConflictPrompt(target: target, binding: binding, owner: owner)
            )
            return
        }
        apply(binding, to: target)
    }

    private func apply(_ binding: ShortcutBinding?, to target: ShortcutTarget) {
        switch target {
        case .action(let action):
            model.setShortcut(action, to: binding)
        case .global(let action):
            store?.setGlobal(action, to: binding)
        }
    }

    /// The native window-modal sheet for a chord that is already bound. The
    /// accept button moves the chord; Cancel keeps both actions unchanged.
    private func presentConflict(_ prompt: ConflictPrompt) {
        let alert = NSAlert()
        let targetTitle = prompt.target.title
        alert.messageText = "\(prompt.binding.display) is assigned to \(prompt.owner.title)."
        alert.informativeText = sourceSentence(prompt.owner)
            + " Use it for \(targetTitle) instead?"
        alert.addButton(withTitle: "Use for \(targetTitle)")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning
        let model = self.model
        let store = self.store
        let complete: (NSApplication.ModalResponse) -> Void = { response in
            MainActor.assumeIsolated {
                ShortcutConflictResolution.apply(
                    accept: response == .alertFirstButtonReturn,
                    target: prompt.target,
                    binding: prompt.binding,
                    owner: prompt.owner,
                    model: model,
                    store: store
                )
            }
        }
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow else {
            complete(alert.runModal())
            return
        }
        alert.beginSheetModal(for: window, completionHandler: complete)
    }

    /// Where the owner's binding came from, in our own words. The model knows
    /// the shipped defaults, so the sentence can say whether the other action
    /// came from the app or from the user's settings.
    private func sourceSentence(_ owner: ShortcutConflict) -> String {
        switch owner {
        case .action(let action):
            return model.currentShortcut(for: action) == model.defaultShortcut(for: action)
                ? "It is the shipped default for \(action.title)."
                : "It is set in your shortcuts."
        case .global:
            return "It is a global shortcut."
        case .custom:
            return "It is one of your custom shortcuts."
        }
    }

    // MARK: - File menu

    private func confirmRestore() {
        let alert = NSAlert()
        alert.messageText = "Restore Default Shortcuts?"
        alert.informativeText = "Every action returns to its shipped key."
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

/// The row whose chord is being changed. Both the catalogue and the global
/// keys record the same way.
enum ShortcutTarget: Equatable {
    case action(ShortcutAction)
    case global(GlobalShortcutAction)

    var title: String {
        switch self {
        case .action(let action): action.title
        case .global(let global): global.title
        }
    }
}

/// The decision the conflict sheet applies. Kept apart from the alert so the
/// accept and cancel paths are testable without a window: accepting moves the
/// chord and unbinds the other action; cancel does nothing.
@MainActor
enum ShortcutConflictResolution {
    static func apply(
        accept: Bool,
        target: ShortcutTarget,
        binding: ShortcutBinding,
        owner: ShortcutConflict,
        model: SettingsModel,
        store: ShortcutPreferencesStore?
    ) {
        guard accept else { return }
        switch target {
        case .action(let action):
            if case .action(let other) = owner {
                model.replaceShortcut(action, with: binding, clearing: other)
            } else {
                model.clear(owner)
                model.setShortcut(action, to: binding)
            }
        case .global(let action):
            model.clear(owner)
            store?.setGlobal(action, to: binding)
        }
    }
}

/// One catalogue row: the command on the left and the same recorder on the
/// right. The recorder is a rounded rectangle, not the capsule a bordered
/// button takes. While recording it is a quiet field with the live held
/// modifiers at its leading edge and a clear button at its trailing edge.
/// An invalid chord shows one inline sentence under the title in the same
/// card row.
private struct ShortcutRowView: View {
    let title: String
    let detail: String
    let binding: ShortcutBinding?
    var message: String?
    let accessibilityTitle: String
    let onRecord: (ShortcutBinding?) -> Void
    var onInvalid: () -> Void = {}
    var onCancel: () -> Void = {}

    @State private var hovered = false
    @State private var recording = false
    @State private var heldModifiers = ""
    @State private var stopRequests = 0

    private var shape: RoundedRectangle {
        RoundedRectangle(
            cornerRadius: DesignTokens.SettingsShortcuts.recorderRadius,
            style: .continuous
        )
    }

    var body: some View {
        HStack(spacing: DesignTokens.Space.m) {
            VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
                Text(title)
                    .lineLimit(1)
                if let message {
                    HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Space.xs) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .accessibilityHidden(true)
                        Text(message)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: DesignTokens.Space.m)
            ZStack(alignment: .trailing) {
                ShortcutRecorder(
                    title: accessibilityTitle,
                    binding: binding,
                    onChange: onRecord,
                    onRecordingChange: { state in
                        recording = state
                        if state {
                            hovered = false
                        } else {
                            heldModifiers = ""
                        }
                    },
                    onDisplayChange: { heldModifiers = $0 },
                    onInvalid: onInvalid,
                    onCancel: onCancel,
                    stopRequests: stopRequests
                )
                if recording {
                    Text(heldModifiers)
                        .font(Font(DesignTokens.SettingsShortcuts.recorderFont))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, DesignTokens.Space.m)
                        .padding(.trailing, DesignTokens.SettingsShortcuts.recorderClearHit)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    Button {
                        stopRequests += 1
                        onRecord(nil)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .frame(
                        width: DesignTokens.SettingsShortcuts.recorderClearHit,
                        height: DesignTokens.SettingsShortcuts.recorderClearHit
                    )
                    .help("Clear Shortcut")
                    .accessibilityLabel("Clear \(accessibilityTitle) shortcut")
                    .padding(.trailing, DesignTokens.Space.xs)
                } else if hovered, binding != nil {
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
            .frame(
                width: DesignTokens.SettingsShortcuts.recorderWidth,
                height: DesignTokens.SettingsShortcuts.recorderHeight
            )
            .background(shape.fill(fieldFill))
            .overlay {
                if recording {
                    shape
                        .strokeBorder(
                            Color(nsColor: .separatorColor),
                            lineWidth: DesignTokens.SettingsShortcuts.recorderRing
                        )
                    shape
                        .inset(by: DesignTokens.SettingsShortcuts.recorderRing)
                        .strokeBorder(
                            Color(
                                nsColor: DesignTokens.SettingsShortcuts.recorderRingInnerColor
                            ),
                            lineWidth: DesignTokens.SettingsShortcuts.recorderRingInner
                        )
                }
            }
            .onHover { hovered = $0 }
            .accessibilityElement(children: .contain)
        }
        .help(detail)
        .settingsRowChrome(twoLine: message != nil)
    }

    /// A bound chord uses the lighter fill; an unbound row stays a step
    /// darker; recording settles between the two with the graphite ring.
    private var fieldFill: Color {
        let color: NSColor
        if recording {
            color = DesignTokens.SettingsShortcuts.recorderRecordingFill
        } else if binding == nil {
            color = DesignTokens.SettingsShortcuts.recorderUnboundFill
        } else {
            color = DesignTokens.SettingsShortcuts.recorderFill
        }
        return Color(nsColor: color)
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
