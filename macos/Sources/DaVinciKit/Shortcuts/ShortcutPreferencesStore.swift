import AppKit
import Foundation

/// Holds the shortcuts file's global keys and custom shortcuts. The standard
/// actions stay in `SettingsModel`; this store owns the two tables that file
/// cannot express and tells the app when either changes.
@MainActor
public final class ShortcutPreferencesStore: ObservableObject {
    @Published public private(set) var preferences: ShortcutPreferences
    @Published public private(set) var loadErrors: [ShortcutConfigError] = []
    @Published public private(set) var saveError: String?

    public let fileURL: URL
    public var onChange: ((ShortcutPreferences) -> Void)?

    private let queue = DispatchQueue(label: "davinci.shortcuts.write")

    public init(fileURL: URL = ShortcutPreferencesFile.defaultURL()) {
        self.fileURL = fileURL
        if FileManager.default.fileExists(atPath: fileURL.path) {
            let result = ShortcutPreferencesFile.load(at: fileURL)
            self.preferences = result.preferences
            self.loadErrors = result.errors
        } else {
            self.preferences = .empty
        }
    }

    public var hasCustomShortcuts: Bool { !preferences.custom.isEmpty }
    public var hasGlobalShortcuts: Bool { !preferences.global.isEmpty }

    public func globalBinding(for action: GlobalShortcutAction) -> ShortcutBinding? {
        preferences.global[action]
    }

    public func setGlobal(_ action: GlobalShortcutAction, to binding: ShortcutBinding?) {
        var next = preferences
        next.global[action] = binding
        update(next)
    }

    public func add(_ shortcut: CustomShortcut) {
        var next = preferences
        next.custom.append(shortcut)
        update(next)
    }

    public func update(_ shortcut: CustomShortcut) {
        var next = preferences
        guard let index = next.custom.firstIndex(where: { $0.id == shortcut.id }) else { return }
        next.custom[index] = shortcut
        update(next)
    }

    public func remove(_ shortcut: CustomShortcut) {
        var next = preferences
        next.custom.removeAll { $0.id == shortcut.id }
        update(next)
    }

    public func restoreDefaults() {
        update(.empty)
    }

    /// The action currently using a chord in this file, for the inline
    /// conflict warning. The standard catalogue is checked by the model.
    public func custom(using binding: ShortcutBinding, except id: UUID? = nil) -> CustomShortcut? {
        preferences.custom.first { $0.binding == binding && $0.id != id }
    }

    public func global(using binding: ShortcutBinding) -> GlobalShortcutAction? {
        preferences.global.first { $0.value == binding }?.key
    }

    /// The custom or global shortcut that already holds a chord. The standard
    /// catalogue is checked by the caller, which owns its registry.
    public func owner(of binding: ShortcutBinding, ignoring id: UUID? = nil) -> ShortcutConflict? {
        if let custom = custom(using: binding, except: id) {
            return .custom(custom.id, custom.name)
        }
        if let global = global(using: binding) {
            return .global(global)
        }
        return nil
    }

    /// Write the current value now, for Open Shortcuts File. The normal save
    /// path stays asynchronous; this only makes sure the file exists before
    /// another app opens it.
    public func saveNow() {
        try? ShortcutPreferencesFile.write(preferences, to: fileURL)
    }

    /// Reads and validates another shortcuts file without touching the store.
    /// The caller applies the result only when the user confirms.
    public func read(from url: URL) -> Result<ShortcutPreferences, ShortcutPreferencesError> {
        guard let data = try? Data(contentsOf: url) else {
            return .failure(ShortcutPreferencesError("The file could not be read."))
        }
        let result = ShortcutPreferencesFile.parse(data)
        guard result.errors.isEmpty else {
            return .failure(
                ShortcutPreferencesError(
                    result.errors.prefix(3).map(\.description).joined(separator: "\n")
                )
            )
        }
        return .success(result.preferences)
    }

    public func replace(with next: ShortcutPreferences) {
        update(next)
    }

    public func export(to url: URL) -> Result<Void, ShortcutPreferencesError> {
        do {
            try ShortcutPreferencesFile.write(preferences, to: url)
            return .success(())
        } catch {
            return .failure(ShortcutPreferencesError("The shortcuts could not be written."))
        }
    }

    private func update(_ next: ShortcutPreferences) {
        let previous = preferences
        preferences = next
        saveError = nil
        let url = fileURL
        queue.async { [weak self] in
            let outcome: Result<Void, Error>
            do {
                try ShortcutPreferencesFile.write(next, to: url)
                outcome = .success(())
            } catch {
                outcome = .failure(error)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                switch outcome {
                case .success:
                    self.onChange?(next)
                case .failure:
                    self.preferences = previous
                    self.saveError = "The shortcuts file could not be saved."
                }
            }
        }
    }
}
