import AppKit
@testable import DaVinciKit
import Foundation
import TerminalView

/// The theme library behind Settings > Themes: the built-in palettes, the
/// selection config keys, the three import formats and the files on disk.
@MainActor
enum ThemeGalleryChecks {
    static func run(_ check: (String, Bool) -> Void) {
        builtInChecks(check)
        selectionChecks(check)
        fileChecks(check)
        importChecks(check)
        storeChecks(check)
        configChecks(check)
    }

    private static func builtInChecks(_ check: (String, Bool) -> Void) {
        check(
            "themes: at least eight light and eight dark built-ins",
            BuiltInThemes.light.count >= 8 && BuiltInThemes.dark.count >= 8
        )
        check(
            "themes: every built-in has its gallery's appearance",
            BuiltInThemes.light.allSatisfy { $0.variant == .light }
                && BuiltInThemes.dark.allSatisfy { $0.variant == .dark }
        )
        let names = BuiltInThemes.all.map(\.name)
        check(
            "themes: built-in names are unique",
            Set(names).count == names.count
        )
        let readable = BuiltInThemes.all.allSatisfy { theme in
            guard theme.palette.ansi.count == 16 else { return false }
            let fg = ThemeContrast.ratio(theme.palette.foreground, theme.palette.background)
            let normal = theme.palette.ansi[0..<8].allSatisfy {
                ThemeContrast.ratio($0, theme.palette.background) >= Tone.minimumTextContrast
            }
            return fg >= Tone.minimumTextContrast && normal
        }
        check(
            "themes: foreground and normal ANSI clear the contrast floor",
            readable
        )
        check(
            "themes: the defaults stay Daylight and Midnight",
            BuiltInThemes.defaultLightName == "Daylight"
                && BuiltInThemes.defaultDarkName == "Midnight"
        )
    }

    private static func selectionChecks(_ check: (String, Bool) -> Void) {
        let custom = TerminalThemeDefinition(
            name: "Test Ember",
            variant: .dark,
            palette: BuiltInThemes.dark[1].palette,
            source: .custom
        )
        let changed = TerminalThemeSelection.configure(
            lightName: "Paper Lantern",
            darkName: "Test Ember",
            customThemes: [custom]
        )
        check("themes: a new selection reports one change", changed)
        check(
            "themes: a selection resolves a custom and a built-in name",
            TerminalThemeSelection.darkName == "Test Ember"
                && TerminalThemeSelection.lightName == "Paper Lantern"
                && TerminalThemeSelection.definition(for: .dark).name == "Test Ember"
        )
        check(
            "themes: repeating the same selection is a no-op",
            !TerminalThemeSelection.configure(
                lightName: "Paper Lantern",
                darkName: "Test Ember",
                customThemes: [custom]
            )
        )
        _ = TerminalThemeSelection.configure(
            lightName: "Missing Theme",
            darkName: "Missing Theme",
            customThemes: []
        )
        check(
            "themes: a missing name falls back to the shipped default",
            TerminalThemeSelection.lightName == BuiltInThemes.defaultLightName
                && TerminalThemeSelection.darkName == BuiltInThemes.defaultDarkName
        )
        _ = TerminalThemeSelection.configure(
            lightName: "Midnight",
            darkName: "Paper Lantern",
            customThemes: []
        )
        check(
            "themes: a theme from the wrong gallery does not resolve",
            TerminalThemeSelection.lightName == BuiltInThemes.defaultLightName
                && TerminalThemeSelection.darkName == BuiltInThemes.defaultDarkName
        )
    }

    private static func fileChecks(_ check: (String, Bool) -> Void) {
        let theme = BuiltInThemes.dark[2]
        do {
            let text = ThemeFile.render(theme)
            let parsed = try ThemeFile.parse(
                data: Data(text.utf8),
                fileName: "round-trip.toml"
            )
            check(
                "themes: our own format round-trips",
                parsed.name == theme.name
                    && parsed.variant == theme.variant
                    && parsed.palette == theme.palette
            )
        } catch {
            check("themes: our own format round-trips", false)
        }

        let simple = """
        background = "#f4f1ea"
        foreground = "#26231f"
        cursor-color = "#a7622d"
        selection-background = "#e3d9c8"
        palette = 0=#111111
        palette = 1=#aa2222
        palette = 2=#226622
        palette = 3=#886600
        palette = 4=#224488
        palette = 5=#662288
        palette = 6=#116666
        palette = 7=#555555
        """
        do {
            let parsed = try ThemeFile.parse(
                data: Data(simple.utf8),
                fileName: "warm-paper"
            )
            check(
                "themes: a plain palette file imports with its own name",
                parsed.name == "Warm Paper"
                    && parsed.variant == .light
                    && parsed.palette.ansi[1].hexString == "#aa2222"
                    && parsed.palette.ansi[15].hexString == "#26231f"
            )
        } catch {
            check("themes: a plain palette file imports with its own name", false)
        }

        do {
            let short = """
            name = "Short"
            background = "#101418"
            foreground = "#e8e8e8"
            """
            let parsed = try ThemeFile.parse(
                data: Data(short.utf8),
                fileName: "short.toml"
            )
            check(
                "themes: a short palette gets a complete readable fallback",
                parsed.palette.ansi.count == 16
                    && parsed.palette.ansi.allSatisfy {
                        ThemeContrast.ratio($0, parsed.palette.background)
                            >= Tone.minimumTextContrast
                    }
            )
        } catch {
            check("themes: a short palette gets a complete readable fallback", false)
        }
    }

    private static func importChecks(_ check: (String, Bool) -> Void) {
        func component(_ value: Double) -> [String: Any] {
            [
                "Red Component": value,
                "Green Component": value,
                "Blue Component": value,
                "Color Space": "sRGB",
            ]
        }
        var propertyList: [String: Any] = [
            "Background Color": [
                "Red Component": 0.06, "Green Component": 0.07, "Blue Component": 0.09,
            ],
            "Foreground Color": [
                "Red Component": 0.88, "Green Component": 0.89, "Blue Component": 0.9,
            ],
            "Cursor Color": [
                "Red Component": 0.4, "Green Component": 0.8, "Blue Component": 0.7,
            ],
            "Selection Color": [
                "Red Component": 0.2, "Green Component": 0.24, "Blue Component": 0.3,
            ],
        ]
        for index in 0..<16 {
            propertyList["Ansi \(index) Color"] = component(0.5)
        }
        do {
            let data = try PropertyListSerialization.data(
                fromPropertyList: propertyList,
                format: .xml,
                options: 0
            )
            let parsed = try ThemeFile.parse(data: data, fileName: "Night Blue.itermcolors")
            check(
                "themes: a property-list theme imports and classifies dark",
                parsed.name == "Night Blue"
                    && parsed.variant == .dark
                    && parsed.palette.ansi.count == 16
                    && parsed.palette.cursor.hexString == "#66ccb3"
            )
        } catch {
            check("themes: a property-list theme imports and classifies dark", false)
        }

        let malformed: [(String, Data)] = [
            ("empty", Data()),
            ("garbage", Data([0xFF, 0xFE, 0x00, 0x01])),
            ("no background", Data("foreground = \"#ffffff\"\n".utf8)),
            ("bad hex", Data("background = \"#zzzzzz\"\nforeground = \"#ffffff\"\n".utf8)),
            ("short hex", Data("background = \"#fff\"\nforeground = \"#ffffff\"\n".utf8)),
            (
                "bad plist",
                Data("<?xml version=\"1.0\"?><plist><dict></dict></plist>".utf8)
            ),
        ]
        var rejected = 0
        for (_, data) in malformed {
            do {
                _ = try ThemeFile.parse(data: data, fileName: "broken.itermcolors")
            } catch {
                rejected += 1
            }
        }
        check(
            "themes: malformed imports are rejected",
            rejected == malformed.count
        )
        check(
            "themes: a file name stays inside the folder",
            ThemeStore.fileStem("../../A/B") == "------A-B"
                && !ThemeStore.fileStem("../../A/B").contains("/")
        )
    }

    private static func storeChecks(_ check: (String, Bool) -> Void) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("davinci-theme-checks-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ThemeStore(directory: directory)
        let theme = TerminalThemeDefinition(
            name: "Harbor Test",
            variant: .dark,
            palette: BuiltInThemes.dark[3].palette,
            source: .custom
        )
        do {
            let saved = try store.save(theme)
            check("themes: a custom theme lands on disk", saved.name == "Harbor Test")
            let loaded = store.load()
            check(
                "themes: the saved theme loads back with its palette",
                loaded.count == 1 && loaded[0].palette == theme.palette
            )
            let duplicate = try store.save(
                TerminalThemeDefinition(
                    name: "Harbor Test",
                    variant: .dark,
                    palette: theme.palette,
                    source: .custom
                )
            )
            check(
                "themes: a duplicate name is numbered",
                duplicate.name == "Harbor Test 2" && store.load().count == 2
            )
            let edited = try store.save(
                TerminalThemeDefinition(
                    name: "Harbor Test",
                    variant: .dark,
                    palette: BuiltInThemes.dark[4].palette,
                    source: .custom
                ),
                replacing: "Harbor Test"
            )
            check(
                "themes: an edit replaces the file instead of adding one",
                edited.name == "Harbor Test" && store.load().count == 2
            )
            try store.delete(named: "Harbor Test")
            check(
                "themes: delete removes only the named theme",
                store.load().map(\.name) == ["Harbor Test 2"]
            )
        } catch {
            check("themes: a custom theme lands on disk", false)
            check("themes: the saved theme loads back with its palette", false)
            check("themes: a duplicate name is numbered", false)
            check("themes: an edit replaces the file instead of adding one", false)
            check("themes: delete removes only the named theme", false)
        }
        check(
            "themes: a custom name cannot take a built-in name",
            ThemeStore.uniqueName("Midnight", among: []) == "Midnight 2"
        )
    }

    private static func configChecks(_ check: (String, Bool) -> Void) {
        check(
            "themes: the config defaults keep Daylight and Midnight",
            AppConfig.default.themeLight == "Daylight"
                && AppConfig.default.themeDark == "Midnight"
        )
        do {
            let config = try ConfigLoader.parse(
                Data("theme.light = \"Paper Lantern\"\ntheme.dark = \"Deep Current\"\n".utf8)
            )
            check(
                "themes: config.toml reads both theme keys",
                config.themeLight == "Paper Lantern" && config.themeDark == "Deep Current"
            )
        } catch {
            check("themes: config.toml reads both theme keys", false)
        }
        var rejected = false
        do {
            _ = try ConfigLoader.parse(Data("theme.dark = \"\"\n".utf8))
        } catch {
            rejected = true
        }
        check("themes: an empty theme name is rejected", rejected)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("davinci-theme-config-\(UUID().uuidString).toml")
        defer { try? FileManager.default.removeItem(at: url) }
        let model = SettingsModel(url: url, config: .default)
        model.themeDark = "Deep Current"
        model.commitThemeDark()
        let deadline = Date().addingTimeInterval(2)
        while model.isSaving && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        if let data = try? Data(contentsOf: url),
           let saved = try? ConfigLoader.parse(data)
        {
            check(
                "themes: the settings model writes theme.dark",
                saved.themeDark == "Deep Current"
                    && saved.themeLight == AppConfig.default.themeLight
            )
        } else {
            check("themes: the settings model writes theme.dark", false)
        }
    }
}
