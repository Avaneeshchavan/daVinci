import Foundation
import TerminalView

/// The folder beside `config.toml` that holds one theme per file. Reading and
/// writing happen on a background queue; only the parsed themes come back to
/// the main actor. A file that fails to parse is skipped, so one bad hand edit
/// cannot hide the rest of the library.
public struct ThemeStore: Sendable {
    /// Posted after a create, edit, duplicate or delete writes the library.
    public static let didChange = Notification.Name("davinci.themes.libraryDidChange")

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// The themes folder beside the config file. A test or a smoke run that
    /// redirects `DAVINCI_STATE_DIR` redirects its themes with it.
    public static func defaultDirectory(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        ConfigFile.defaultURL(environment: environment)
            .deletingLastPathComponent()
            .appendingPathComponent("themes", isDirectory: true)
    }

    public func load() -> [TerminalThemeDefinition] {
        guard
            let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path)
        else {
            return []
        }
        var themes: [TerminalThemeDefinition] = []
        for name in names where name.lowercased().hasSuffix(".toml") {
            let url = directory.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: url),
                  let theme = try? ThemeFile.parse(data: data, fileName: name)
            else { continue }
            themes.append(theme)
        }
        return themes.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Save a theme and return the definition with the name the library can
    /// hold. `replacing` is the old name during an edit, so that theme keeps
    /// its name and its file is replaced instead of duplicated.
    @discardableResult
    public func save(
        _ theme: TerminalThemeDefinition,
        replacing oldName: String? = nil
    ) throws -> TerminalThemeDefinition {
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let existing = load().filter { $0.name != oldName }
        let name = Self.uniqueName(theme.name, among: existing)
        let saved = TerminalThemeDefinition(
            name: name,
            variant: theme.variant,
            palette: theme.palette,
            source: .custom
        )
        if let oldName, oldName != name,
           let old = existingFile(named: oldName) {
            try? FileManager.default.removeItem(at: old)
        }
        try Data(ThemeFile.render(saved).utf8).write(
            to: fileURL(for: name),
            options: [.atomic]
        )
        NotificationCenter.default.post(name: Self.didChange, object: nil)
        return saved
    }

    public func delete(named name: String) throws {
        guard let url = existingFile(named: name) else { return }
        try FileManager.default.removeItem(at: url)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// The file that holds this theme. A theme name is display text; the file
    /// name is a sanitised form of it, so a slash can never escape the folder.
    public func fileURL(for name: String) -> URL {
        directory.appendingPathComponent(Self.fileStem(name) + ".toml")
    }

    public func existingFile(named name: String) -> URL? {
        guard
            let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path)
        else { return nil }
        for file in names where file.lowercased().hasSuffix(".toml") {
            let url = directory.appendingPathComponent(file)
            guard let data = try? Data(contentsOf: url),
                  let theme = try? ThemeFile.parse(data: data, fileName: file),
                  theme.name == name
            else { continue }
            return url
        }
        return nil
    }

    /// A name no built-in or existing custom theme already uses. An edit
    /// passes its own name in `among`'s exclusion, so keeping a name is free.
    public static func uniqueName(
        _ base: String,
        among existing: [TerminalThemeDefinition]
    ) -> String {
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = trimmed.isEmpty ? "Untitled Theme" : String(trimmed.prefix(80))
        let taken = Set(
            (BuiltInThemes.all.map(\.name) + existing.map(\.name))
        )
        guard taken.contains(fallback) else { return fallback }
        var number = 2
        while taken.contains("\(fallback) \(number)") {
            number += 1
        }
        return "\(fallback) \(number)"
    }

    public static func fileStem(_ name: String) -> String {
        var stem = ""
        for scalar in name.unicodeScalars {
            let allowed = CharacterSet.alphanumerics.contains(scalar)
                || scalar == " " || scalar == "-" || scalar == "_"
            stem.append(allowed ? Character(scalar) : "-")
        }
        stem = stem.trimmingCharacters(in: .whitespaces)
        if stem.isEmpty { stem = "theme" }
        return String(stem.prefix(60))
    }
}
