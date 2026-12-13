import AppKit
import Foundation

/// A command that works while another app is in front. These are not menu
/// items, so they have no `ShortcutAction`; they live in the shortcuts file
/// beside the per-action overrides and are off until the user records one.
public enum GlobalShortcutAction: String, CaseIterable, Hashable, Sendable, Identifiable {
    case toggleVisibility = "toggle-visibility"
    case newWindow = "new-window"
    case commandPalette = "command-palette"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .toggleVisibility: "Show or Hide daVinci"
        case .newWindow: "New Window"
        case .commandPalette: "Command Palette\u{2026}"
        }
    }

    public var detail: String {
        switch self {
        case .toggleVisibility: "Bring daVinci forward, or hide it again"
        case .newWindow: "Open a new terminal window"
        case .commandPalette: "Search every pane, session and command"
        }
    }

    public var symbol: String {
        switch self {
        case .toggleVisibility: "eye"
        case .newWindow: "macwindow.badge.plus"
        case .commandPalette: "magnifyingglass"
        }
    }
}

/// What a user-made shortcut does. The raw value is written in the shortcuts
/// file, which is untrusted input, so an unknown value is dropped.
public enum CustomShortcutKind: String, CaseIterable, Sendable, Identifiable {
    case sendText = "send-text"
    case runCommand = "run-command"
    case openURL = "open-url"
    case openFile = "open-file"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sendText: "Send Text"
        case .runCommand: "Run Command"
        case .openURL: "Open URL"
        case .openFile: "Open File"
        }
    }
}

/// Where a run-command shortcut starts the shell.
public enum RunCommandTarget: String, CaseIterable, Sendable, Identifiable {
    case newSession = "new-session"
    case splitRight = "split-right"
    case splitDown = "split-down"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .newSession: "New Session"
        case .splitRight: "Split Right"
        case .splitDown: "Split Down"
        }
    }
}

/// The command that already holds a chord. One namespace covers the catalogue,
/// the global keys and the custom shortcuts, so the recorder can say exactly
/// who would lose the key.
public enum ShortcutConflict: Equatable, Sendable {
    case action(ShortcutAction)
    case global(GlobalShortcutAction)
    case custom(UUID, String)

    /// The owner's name, as the inline warning shows it.
    public var title: String {
        switch self {
        case .action(let action): action.title
        case .global(let global): global.title
        case .custom(_, let name): name
        }
    }
}

/// One user-made shortcut. The binding is unique across every shortcut, so a
/// custom chord can never shadow a built-in one silently.
public struct CustomShortcut: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var binding: ShortcutBinding
    public var kind: CustomShortcutKind
    public var text: String
    public var target: RunCommandTarget

    public init(
        id: UUID = UUID(),
        name: String,
        binding: ShortcutBinding,
        kind: CustomShortcutKind,
        text: String,
        target: RunCommandTarget = .newSession
    ) {
        self.id = id
        self.name = name
        self.binding = binding
        self.kind = kind
        self.text = text
        self.target = target
    }

    public var detail: String {
        switch kind {
        case .sendText: "Send text to the focused pane"
        case .runCommand: "Run a command in a \(target.title.lowercased())"
        case .openURL: "Open a URL"
        case .openFile: "Open a file"
        }
    }
}

/// Everything in the shortcuts file that is not a `shortcut.<action>` line:
/// the global bindings and the user's custom shortcuts.
public struct ShortcutPreferences: Equatable, Sendable {
    public var global: [GlobalShortcutAction: ShortcutBinding]
    public var custom: [CustomShortcut]

    public init(
        global: [GlobalShortcutAction: ShortcutBinding] = [:],
        custom: [CustomShortcut] = []
    ) {
        self.global = global
        self.custom = custom
    }

    public static let empty = ShortcutPreferences()

    public var isEmpty: Bool { global.isEmpty && custom.isEmpty }
}

/// A shortcuts-file failure the pane can show as one sentence.
public struct ShortcutPreferencesError: Error, Equatable, Sendable, CustomStringConvertible {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var description: String { message }
}

/// The shortcuts file's own syntax. Standard actions stay in `config.toml`
/// under `shortcut.<action>`; this file holds the two tables that file cannot
/// express, so a hand edit of either never rewrites the other.
public enum ShortcutPreferencesFile {
    public static let fileName = "shortcuts.toml"
    public static let maxBytes = 128 * 1024
    public static let maxCustomShortcuts = 200
    public static let maxNameBytes = 120
    public static let maxTextBytes = 4096

    public static func defaultURL(
        beside configURL: URL = ConfigFile.defaultURL()
    ) -> URL {
        configURL.deletingLastPathComponent().appendingPathComponent(fileName)
    }

    public static let defaultFile = """
        # daVinci shortcuts. The standard actions are rebound in config.toml;
        # this file holds global keys and your own shortcuts. Every key is off
        # until you record one in Settings.

        [global]
        # toggle-visibility = "cmd+shift+space"
        # new-window = "cmd+shift+n"
        # command-palette = "cmd+shift+k"
        """

    public struct Result: Equatable, Sendable {
        public let preferences: ShortcutPreferences
        public let errors: [ShortcutConfigError]

        public init(preferences: ShortcutPreferences, errors: [ShortcutConfigError]) {
            self.preferences = preferences
            self.errors = errors
        }
    }

    /// Parse the file defensively. A bad line is reported and skipped; the
    /// valid shortcuts still apply, so a hand edit can never lose them all.
    public static func parse(_ data: Data) -> Result {
        guard data.count <= maxBytes else {
            return Result(
                preferences: .empty,
                errors: [ShortcutConfigError(line: 1, reason: "file is larger than \(maxBytes) bytes")]
            )
        }
        guard var text = String(data: data, encoding: .utf8) else {
            return Result(
                preferences: .empty,
                errors: [ShortcutConfigError(line: 1, reason: "file is not valid UTF-8")]
            )
        }
        if text.hasPrefix("\u{FEFF}") {
            text.removeFirst()
        }

        var preferences = ShortcutPreferences.empty
        var errors: [ShortcutConfigError] = []
        var section = Section.none
        var draft: [String: String] = [:]
        var draftLine = 0
        var seenGlobal = Set<GlobalShortcutAction>()

        func finishCustom(_ line: Int) {
            guard section == .custom else { return }
            defer { draft = [:] }
            guard let custom = custom(from: draft, line: line, errors: &errors) else { return }
            guard preferences.custom.count < maxCustomShortcuts else {
                errors.append(
                    ShortcutConfigError(
                        line: line,
                        reason: "only \(maxCustomShortcuts) custom shortcuts are kept"
                    )
                )
                return
            }
            if let existing = preferences.custom.first(where: { $0.binding == custom.binding }) {
                errors.append(
                    ShortcutConfigError(
                        line: line,
                        reason:
                            "\(custom.binding.display) is already used by "
                            + "\(existing.name)"
                    )
                )
                return
            }
            preferences.custom.append(custom)
        }

        let normalized =
            text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        for (offset, rawLine) in normalized.split(separator: "\n", omittingEmptySubsequences: false)
            .enumerated()
        {
            let lineNumber = offset + 1
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }

            if line.hasPrefix("[[") && line.hasSuffix("]]") {
                finishCustom(draftLine == 0 ? lineNumber : draftLine)
                let name = line.dropFirst(2).dropLast(2).trimmingCharacters(in: .whitespaces)
                section = name == "custom" ? .custom : .unknown
                if section == .unknown {
                    errors.append(
                        ShortcutConfigError(
                            line: lineNumber,
                            reason: "unknown table \"\(name)\""
                        )
                    )
                }
                draft = [:]
                draftLine = lineNumber
                continue
            }
            if line.hasPrefix("[") && line.hasSuffix("]") {
                finishCustom(draftLine == 0 ? lineNumber : draftLine)
                let name = line.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
                section = name == "global" ? .global : .unknown
                if section == .unknown {
                    errors.append(
                        ShortcutConfigError(
                            line: lineNumber,
                            reason: "unknown table \"\(name)\""
                        )
                    )
                }
                draft = [:]
                draftLine = lineNumber
                continue
            }

            guard let equals = line.firstIndex(of: "=") else {
                errors.append(
                    ShortcutConfigError(line: lineNumber, reason: "expected key = value")
                )
                continue
            }
            let key = line[..<equals].trimmingCharacters(in: .whitespaces)
            let rawValue = String(line[line.index(after: equals)...])
            do {
                let value = try unquote(rawValue.trimmingCharacters(in: .whitespaces))
                switch section {
                case .global:
                    guard let action = GlobalShortcutAction(rawValue: key) else {
                        errors.append(
                            ShortcutConfigError(
                                line: lineNumber,
                                reason: "unknown global action \"\(key)\""
                            )
                        )
                        continue
                    }
                    guard seenGlobal.insert(action).inserted else {
                        errors.append(
                            ShortcutConfigError(
                                line: lineNumber,
                                reason: "duplicate global shortcut for \(action.title)"
                            )
                        )
                        continue
                    }
                    preferences.global[action] = try binding(value)
                case .custom:
                    guard draft[key] == nil else {
                        errors.append(
                            ShortcutConfigError(
                                line: lineNumber,
                                reason: "duplicate field \"\(key)\""
                            )
                        )
                        continue
                    }
                    draft[key] = value
                case .none:
                    continue
                case .unknown:
                    continue
                }
            } catch let error as ShortcutBindingError {
                errors.append(
                    ShortcutConfigError(line: lineNumber, reason: "\(key) \(error.description)")
                )
            } catch {
                errors.append(
                    ShortcutConfigError(line: lineNumber, reason: "\"\(key)\" must be a quoted string")
                )
            }
        }
        finishCustom(draftLine)

        return Result(preferences: preferences, errors: errors)
    }

    public static func load(at url: URL) -> Result {
        guard let data = try? Data(contentsOf: url) else {
            return Result(preferences: .empty, errors: [])
        }
        return parse(data)
    }

    public static func render(
        _ preferences: ShortcutPreferences,
        configURL: URL = ConfigFile.defaultURL()
    ) -> Data {
        _ = configURL
        var lines = [
            "# daVinci shortcuts. The standard actions are rebound in config.toml;",
            "# this file holds global keys and your own shortcuts.",
            "",
            "[global]",
        ]
        for action in GlobalShortcutAction.allCases {
            let value = preferences.global[action]?.description ?? "none"
            lines.append("\(action.rawValue) = \"\(value)\"")
        }
        for shortcut in preferences.custom {
            lines.append("")
            lines.append("[[custom]]")
            lines.append("id = \"\(shortcut.id.uuidString)\"")
            lines.append("name = \(quote(shortcut.name))")
            lines.append("key = \"\(shortcut.binding.description)\"")
            lines.append("kind = \"\(shortcut.kind.rawValue)\"")
            lines.append("text = \(quote(shortcut.text))")
            if shortcut.kind == .runCommand {
                lines.append("target = \"\(shortcut.target.rawValue)\"")
            }
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    public static func write(_ preferences: ShortcutPreferences, to url: URL) throws {
        let data = render(preferences, configURL: url)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
    }

    private enum Section {
        case none
        case global
        case custom
        case unknown
    }

    private static func custom(
        from fields: [String: String],
        line: Int,
        errors: inout [ShortcutConfigError]
    ) -> CustomShortcut? {
        guard !fields.isEmpty else { return nil }
        guard let name = fields["name"]?.trimmingCharacters(in: .whitespaces), !name.isEmpty else {
            errors.append(ShortcutConfigError(line: line, reason: "a custom shortcut needs a name"))
            return nil
        }
        guard name.utf8.count <= maxNameBytes else {
            errors.append(ShortcutConfigError(line: line, reason: "a custom shortcut name is too long"))
            return nil
        }
        guard let key = fields["key"], let binding = try? ShortcutBinding.parse(key) else {
            errors.append(
                ShortcutConfigError(
                    line: line,
                    reason: "custom shortcut \"\(name)\" has an invalid key"
                )
            )
            return nil
        }
        guard let rawKind = fields["kind"], let kind = CustomShortcutKind(rawValue: rawKind) else {
            errors.append(
                ShortcutConfigError(
                    line: line,
                    reason: "custom shortcut \"\(name)\" has an unknown action"
                )
            )
            return nil
        }
        let text = fields["text"] ?? ""
        guard !text.isEmpty else {
            errors.append(
                ShortcutConfigError(
                    line: line,
                    reason: "custom shortcut \"\(name)\" needs text, a command or a path"
                )
            )
            return nil
        }
        guard text.utf8.count <= maxTextBytes else {
            errors.append(
                ShortcutConfigError(
                    line: line,
                    reason: "custom shortcut \"\(name)\" is too long"
                )
            )
            return nil
        }
        let target = fields["target"].flatMap(RunCommandTarget.init(rawValue:)) ?? .newSession
        let id = fields["id"].flatMap(UUID.init(uuidString:)) ?? UUID()
        return CustomShortcut(
            id: id,
            name: name,
            binding: binding,
            kind: kind,
            text: text,
            target: target
        )
    }

    private static func binding(_ value: String) throws -> ShortcutBinding? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed.lowercased() == "none" { return nil }
        return try ShortcutBinding.parse(trimmed)
    }

    private static func unquote(_ value: String) throws -> String {
        guard value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") else {
            throw ShortcutBindingError.notAString
        }
        var result = ""
        var escaped = false
        for character in value.dropFirst().dropLast() {
            if escaped {
                switch character {
                case "\\": result.append("\\")
                case "\"": result.append("\"")
                case "n": result.append("\n")
                case "t": result.append("\t")
                case "r": result.append("\r")
                case "e": result.append("\u{1B}")
                default: throw ShortcutBindingError.invalidEscape(String(character))
                }
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "\"" {
                throw ShortcutBindingError.notAString
            } else {
                result.append(character)
            }
        }
        guard !escaped else { throw ShortcutBindingError.trailingEscape }
        return result
    }

    private static func quote(_ value: String) -> String {
        var result = "\""
        for character in value {
            switch character {
            case "\\": result += "\\\\"
            case "\"": result += "\\\""
            case "\n": result += "\\n"
            case "\t": result += "\\t"
            case "\r": result += "\\r"
            case "\u{1B}": result += "\\e"
            default: result.append(character)
            }
        }
        return result + "\""
    }
}

/// The user's text is a literal; these escapes are the only ones interpreted.
public enum CustomShortcutText {
    public static func expand(_ text: String) -> String {
        var result = ""
        var escaped = false
        for character in text {
            if escaped {
                switch character {
                case "n": result.append("\n")
                case "t": result.append("\t")
                case "r": result.append("\r")
                case "e": result.append("\u{1B}")
                case "\\": result.append("\\")
                default:
                    result.append("\\")
                    result.append(character)
                }
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else {
                result.append(character)
            }
        }
        if escaped { result.append("\\") }
        return result
    }

    /// The shell receives the whole line, so an unfinished escape stays text.
    public static func command(_ text: String) -> String {
        expand(text) + "\r"
    }
}

/// Keys the system owns. Recording one is refused with a reason rather than
/// silently doing nothing.
public enum ShortcutReserved {
    public static let bindings: [(ShortcutBinding, String)] = [
        (ShortcutBinding(.command, .q), "Command-Q quits the app"),
        (ShortcutBinding(.command, .tab), "Command-Tab switches apps"),
        (ShortcutBinding(.command, .space), "Command-Space opens Spotlight"),
    ]

    public static func reason(for binding: ShortcutBinding) -> String? {
        bindings.first { $0.0 == binding }?.1
    }

    public static func isReserved(_ binding: ShortcutBinding) -> Bool {
        reason(for: binding) != nil
    }
}

/// The one search rule for the Shortcuts page. A query matches an action's
/// name, its description, or the keys it is bound to, written as `cmd+k`,
/// `⌘K` or `ctrl shift d`.
public enum ShortcutSearch {
    public static func matches(
        _ query: String,
        title: String,
        detail: String = "",
        binding: ShortcutBinding?
    ) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return true }

        let fields = [title, detail, binding?.description ?? "", binding?.display ?? ""]
        if fields.contains(where: { $0.localizedCaseInsensitiveContains(needle) }) {
            return true
        }
        let queryTokens = tokens(in: needle)
        guard !queryTokens.isEmpty else { return false }
        let keys = tokens(in: binding?.display ?? "")
            + tokens(in: binding?.description ?? "")
        if keys.isEmpty { return false }
        return queryTokens.allSatisfy { token in
            keys.contains { $0 == token }
        }
    }

    public static func matches(
        _ query: String,
        action: ShortcutAction,
        binding: ShortcutBinding?
    ) -> Bool {
        matches(query, title: action.title, detail: action.detail, binding: binding)
    }

    private static func tokens(in text: String) -> [String] {
        var result: [String] = []
        var current = ""
        func flush() {
            if !current.isEmpty {
                result.append(current.lowercased())
                current = ""
            }
        }
        for character in text.lowercased() {
            switch character {
            case " ", "\t", "+":
                flush()
            case "\u{2303}", "\u{2325}", "\u{21E7}", "\u{2318}":
                flush()
                result.append(String(character))
            default:
                current.append(character)
            }
        }
        flush()
        return result
    }
}
