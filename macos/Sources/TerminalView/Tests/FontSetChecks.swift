import CoreText
import Foundation

/// A font installed while the app runs must be used at once. The end-to-end
/// check registers the bundled JetBrains Mono for this process, which posts
/// the same CoreText change an installer's font does.
@MainActor
enum FontSetChecks {
    static func run(_ check: (String, Bool) -> Void) {
        TerminalFontSet.startObserving()
        var posts = 0
        let observer = NotificationCenter.default.addObserver(
            forName: TerminalFontSet.didChange,
            object: nil,
            queue: nil
        ) { _ in posts += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }

        _ = TerminalFallbackFonts.postScriptName(covering: "A")
        let filled = TerminalFallbackFonts.cachedAnswerCount
        posts = 0
        TerminalFontSet.fontsChanged()
        TerminalFontSet.fontsChanged()
        TerminalFontSet.fontsChanged()
        check(
            "font set: a change drops every cached fallback answer",
            filled > 0 && TerminalFallbackFonts.cachedAnswerCount == 0
        )
        spin(until: { posts > 0 }, seconds: 1)
        spin(until: { false }, seconds: 0.2)
        check("font set: changes in one turn post one redraw", posts == 1)

        let family = "JetBrains Mono"
        guard TerminalFontFaces.faces(family: family).isEmpty else {
            print("skip: font set end to end — \(family) is already installed")
            return
        }
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // TerminalView
            .deletingLastPathComponent() // Sources
            .deletingLastPathComponent() // macos
            .deletingLastPathComponent()
            .appendingPathComponent("third_party/fonts/jetbrains-mono/JetBrainsMono-Regular.ttf")
        posts = 0
        let registered = CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        spin(until: { posts > 0 }, seconds: 3)
        check(
            "font set: registering a font posts a change and its family resolves",
            registered && posts > 0 && TerminalFont(family: family).regularFace?.postScriptName
                == "JetBrainsMono-Regular"
        )
        posts = 0
        let removed = CTFontManagerUnregisterFontsForURL(url as CFURL, .process, nil)
        spin(until: { posts > 0 }, seconds: 3)
        check(
            "font set: removing it posts a change and the family falls back",
            removed && posts > 0 && TerminalFontFaces.faces(family: family).isEmpty
                && TerminalFont(family: family).regularFace == TerminalFont().regularFace
        )
    }

    private static func spin(until done: () -> Bool, seconds: TimeInterval) {
        let deadline = Date().addingTimeInterval(seconds)
        while !done(), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }
}
