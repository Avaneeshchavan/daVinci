import AppKit
import SwiftUI

/// The settings sections in sidebar order. Each pane lists only controls the
/// app actually reads, so search terms come from those controls.
enum SettingsPane: String, CaseIterable, Identifiable, Hashable {
    case server
    case general
    case machines
    case interface
    case terminal
    case shortcuts
    case notifications
    case developer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .server: "Server"
        case .general: "General"
        case .interface: "Interface"
        case .terminal: "Terminal"
        case .shortcuts: "Shortcuts"
        case .notifications: "Notifications"
        case .machines: "Remote Hosts"
        case .developer: "Developer"
        }
    }

    /// The sidebar row's SF Symbol. The glyphs are the outline or regular
    /// variants, as the system's own settings icons are, so a tile reads as
    /// an object rather than a filled badge. The Interface and Terminal rows
    /// draw their own composed art instead.
    var symbol: String {
        switch self {
        case .server: "server.rack"
        case .general: "gear"
        case .interface: "macwindow"
        case .terminal: "chevron.right"
        case .shortcuts: "command"
        case .notifications: "bell.badge"
        case .machines: "globe"
        case .developer: "hammer.fill"
        }
    }

    /// How a tile draws its glyph: a single outline symbol, or the composed
    /// Interface window and Terminal prompt.
    enum TileArt: Equatable {
        case symbol
        case interfaceWindow
        case terminalPrompt
    }

    var tileArt: TileArt {
        switch self {
        case .interface: .interfaceWindow
        case .terminal: .terminalPrompt
        default: .symbol
        }
    }

    /// A tile's fill. A tinted tile uses one system category colour's own
    /// gradient with a white symbol; the near-black tile uses a coloured or
    /// multicolour symbol.
    enum TileStyle: Equatable {
        case tinted(NSColor)
        case dark
    }

    var tileStyle: TileStyle {
        switch self {
        case .server: .tinted(DesignTokens.Color.settingsTileIndigo)
        case .general: .tinted(DesignTokens.Color.settingsTileGrey)
        case .interface: .dark
        case .terminal: .dark
        case .shortcuts: .dark
        case .notifications: .tinted(DesignTokens.Settings.tileOrangeRed)
        case .machines: .tinted(DesignTokens.Color.settingsTilePurple)
        case .developer: .tinted(DesignTokens.Settings.tileSteel)
        }
    }

    /// The tile's base fill. The two near-black utility tiles use their own
    /// graphite and green-black tones; every other tile is its system tint.
    var tileFill: NSColor {
        switch self {
        case .interface: DesignTokens.Color.settingsTileDark
        case .terminal: DesignTokens.Settings.tileTerminal
        case .shortcuts: DesignTokens.Settings.tileGraphite
        default: tileColor
        }
    }

    /// The symbol colour on a tile. The Terminal prompt is the system green;
    /// every other glyph is white.
    var tileSymbolColor: NSColor {
        switch self {
        case .terminal: DesignTokens.Color.settingsTileGreen
        default: DesignTokens.Color.settingsTileSymbol
        }
    }

    /// A per-symbol optical scale on the shared tile symbol size, so a thin
    /// window glyph and a heavy gear read at the same size in every tile.
    var tileSymbolScale: CGFloat {
        switch self {
        case .server, .general: 1.0
        case .machines: 1.05
        case .interface: 1.0
        case .terminal: 1.0
        case .shortcuts: 1.0
        case .notifications: 1.0
        case .developer: 0.95
        }
    }

    /// The representative tile colour, for checks that every row has a tile.
    var tileColor: NSColor {
        switch tileStyle {
        case .tinted(let color): color
        case .dark: DesignTokens.Color.settingsTileDark
        }
    }

    /// The controls the pane presents. Checks use this to keep a setting in
    /// one pane, and the search terms are derived from the same list.
    var controls: Set<SettingsControl> {
        switch self {
        case .server: []
        case .general: [.showWindowOnLaunch]
        case .interface: [
            .appearance, .tintWithTheme, .paneMaterial, .paneSpacing,
            .dimInactivePanes, .paneDimAmount, .paneHeaderControls,
            .restoreWindowFrames, .themeImport,
        ]
        case .terminal: [
            .fontFamily, .fontStyle, .fontSize, .fontLineHeight,
            .copyOnSelect, .saveHistory, .cursorColor, .cursorStyle,
            .cursorBlink, .cursorForceStyle, .minimumContrast, .displayP3,
            .hidePointerWhileTyping,
        ]
        case .machines: [.sshAgent]
        case .notifications: [
            .notificationPosition, .notificationSystem, .notificationBadge,
            .notificationSounds, .notificationVolume,
        ]
        case .shortcuts: []
        case .developer: [.developerMode]
        }
    }

    /// The first sidebar row. It is drawn as a two-line status row rather than
    /// one of the group rows, so Server appears once and leads the list.
    static let statusPane: SettingsPane = .server

    /// Sidebar groups, separated by a gap as in System Settings. Server is not
    /// here; the status row above the groups owns it.
    static let groups: [[SettingsPane]] = [
        [.general, .machines],
        [.interface],
        [.terminal, .shortcuts, .notifications],
        [.developer],
    ]

    private var sectionKeywords: [String] {
        switch self {
        case .server: ["daemon", "server", "local", "status", "socket", "log", "version", "pid", "running"]
        case .general:
            ["version", "update", "check", "launch", "window", "start", "login", "open at login"]
        case .interface:
            ["window", "restore", "position", "size", "appearance", "tint", "theme", "spacing", "dim"]
        case .terminal: [
            "family", "size", "line", "height", "monospaced", "weight", "text",
            "cursor", "selection", "history", "scrollback", "contrast", "display", "p3",
        ]
        case .shortcuts:
            ["keyboard", "keys", "binding", "chord", "record"]
                + ShortcutAction.allCases.map(\.title)
        case .notifications: [
            "toast", "position", "alerts", "activity", "progress", "badge",
            "dock", "sound", "volume", "working", "failed", "done",
            "permission", "system",
        ]
        case .machines: ["ssh", "remote", "machines", "host", "identity", "key", "connect", "agent"]
        case .developer: ["config", "toml", "file", "finder", "socket", "diagnostics", "debug", "log"]
        }
    }

    private var keywords: [String] {
        sectionKeywords + controls.flatMap(\.keywords)
    }

    func matches(_ query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return true }
        return ([title] + keywords).contains { $0.localizedCaseInsensitiveContains(needle) }
    }
}

/// One editable setting. The raw name is the search term and the check label;
/// the view presents it with a system control.
enum SettingsControl: String, CaseIterable, Sendable {
    case appearance
    case tintWithTheme
    case themeImport
    case restoreWindowFrames
    case dimInactivePanes
    case paneDimAmount
    case paneMaterial
    case paneHeaderControls
    case paneSpacing
    case fontFamily
    case fontStyle
    case fontSize
    case fontLineHeight
    case copyOnSelect
    case saveHistory
    case cursorColor
    case cursorStyle
    case cursorBlink
    case cursorForceStyle
    case minimumContrast
    case displayP3
    case hidePointerWhileTyping
    case sshAgent
    case showWindowOnLaunch
    case developerMode
    case notificationPosition
    case notificationSystem
    case notificationBadge
    case notificationSounds
    case notificationVolume

    var keywords: [String] {
        switch self {
        case .appearance: ["appearance", "light", "dark", "system", "auto", "mode"]
        case .tintWithTheme: ["tint", "theme", "background", "neutral", "chrome"]
        case .themeImport: ["theme", "import", "file", "palette", "custom"]
        case .restoreWindowFrames: ["remember", "restore", "position", "size"]
        case .dimInactivePanes: ["dim", "inactive", "focus", "unfocused", "panes"]
        case .paneDimAmount: ["dim", "amount", "strength", "inactive", "focus", "panes"]
        case .paneMaterial: ["material", "glass", "paper", "translucent", "transparent", "panes"]
        case .paneHeaderControls: ["header", "controls", "hover", "focused", "always", "panes"]
        case .paneSpacing: ["spacing", "gap", "comfortable", "compact", "panes"]
        case .fontFamily: ["font", "family", "choose", "monospaced"]
        case .fontStyle: ["font", "style", "face", "weight", "regular", "bold"]
        case .fontSize: ["font", "size", "points", "text"]
        case .fontLineHeight: ["line", "height", "spacing", "leading", "rows"]
        case .copyOnSelect: ["copy", "selection", "clipboard"]
        case .saveHistory: ["save", "history", "scrollback", "restore"]
        case .cursorColor: ["cursor", "colour", "color", "accent", "text"]
        case .cursorStyle: ["cursor", "style", "shape", "block", "bar", "underline"]
        case .cursorBlink: ["cursor", "blink", "animation", "speed", "slow", "fast"]
        case .cursorForceStyle: ["cursor", "force", "style", "shape", "program"]
        case .minimumContrast: ["contrast", "readability", "text", "colours", "colors"]
        case .displayP3: ["display", "p3", "colour", "color", "gamut", "wide"]
        case .hidePointerWhileTyping: ["pointer", "mouse", "cursor", "typing", "hide"]
        case .sshAgent: ["ssh", "agent", "socket", "keys", "identity", "authentication"]
        case .showWindowOnLaunch: ["launch", "startup", "window", "show"]
        case .developerMode: ["developer", "debug", "diagnostics"]
        case .notificationPosition: ["toast", "position", "corner", "placement", "alert"]
        case .notificationSystem: ["system", "notification", "alert", "permission"]
        case .notificationBadge: ["badge", "dock", "icon", "count"]
        case .notificationSounds: ["sound", "audio", "alert", "play"]
        case .notificationVolume: ["volume", "sound", "loud", "quiet"]
        }
    }
}

extension AppearanceMode {
    var settingsTitle: String {
        switch self {
        case .system: "Auto"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}
