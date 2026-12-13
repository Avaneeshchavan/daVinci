import CoreText
import Foundation

/// The installed face that covers the private-use glyphs a prompt prints.
/// macOS maps none of the probe codepoints to a system face, so CoreText's
/// cascade answers LastResort even when a symbol font is installed. Matching a
/// font descriptor against the probe characters finds that face without
/// naming any family.
public enum TerminalFallbackFonts {
    /// Powerline separators and the Nerd Font icons a status prompt prints.
    /// A face only qualifies when it covers all four, which is what a symbol
    /// font does.
    static let probes: [UInt32] = [0xE0B0, 0xE0A0, 0xF015, 0xF179]

    /// One face keeps icon weight and width consistent across the prompt.
    /// The lookup is cached because the font set changes only when a font is
    /// installed or removed.
    public static func descriptors() -> [CTFontDescriptor] {
        lock.lock()
        if let cached {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let built = build()

        lock.lock()
        defer { lock.unlock() }
        if let cached {
            return cached
        }
        cached = built
        return built
    }

    /// Drops the cached face so the next lookup sees a changed font set.
    public static func invalidate() {
        lock.lock()
        cached = nil
        lock.unlock()
    }

    /// Ranks the faces that cover the probes. Monospaced wins, then a face
    /// that is neither bold nor italic, then the first PostScript name so the
    /// choice is stable.
    static func choose(from faces: [TerminalFallbackFace]) -> TerminalFallbackFace? {
        let usable = faces.filter { $0.postScriptName != "LastResort" }
        let monospaced = usable.filter(\.monospaced)
        let pool = monospaced.isEmpty ? usable : monospaced
        let plain = pool.filter { !$0.bold && !$0.italic }
        let ranked = plain.isEmpty ? pool : plain
        return ranked.sorted { $0.postScriptName < $1.postScriptName }.first
    }

    // MARK: - Lookup

    private struct Match {
        let face: TerminalFallbackFace
        let descriptor: CTFontDescriptor
    }

    private static func build() -> [CTFontDescriptor] {
        let perProbe = probes.map(matches(for:))
        guard let separatorProbe = perProbe.first else { return [] }

        var common = Set(separatorProbe.map(\.face.postScriptName))
        for probe in perProbe.dropFirst() {
            common.formIntersection(probe.map(\.face.postScriptName))
        }

        let candidates = common.isEmpty
            ? separatorProbe
            : perProbe.flatMap { $0 }.filter { common.contains($0.face.postScriptName) }
        guard let chosen = choose(from: candidates.map(\.face)) else { return [] }
        guard let match = candidates.first(where: {
            $0.face.postScriptName == chosen.postScriptName
        }) else { return [] }
        return [match.descriptor]
    }

    private static func matches(for codepoint: UInt32) -> [Match] {
        guard let scalar = UnicodeScalar(codepoint) else { return [] }
        let characters = CFCharacterSetCreateWithCharactersInString(
            nil,
            String(scalar) as CFString
        )
        let query = CTFontDescriptorCreateWithAttributes(
            [kCTFontCharacterSetAttribute: characters] as CFDictionary
        )
        let descriptors = CTFontDescriptorCreateMatchingFontDescriptors(query, nil)
            as? [CTFontDescriptor] ?? []
        return descriptors.compactMap { descriptor in
            let font = CTFontCreateWithFontDescriptor(descriptor, 12, nil)
            let name = CTFontCopyPostScriptName(font) as String
            guard name != "LastResort" else { return nil }
            let traits = CTFontGetSymbolicTraits(font)
            let face = TerminalFallbackFace(
                postScriptName: name,
                family: CTFontCopyFamilyName(font) as String,
                monospaced: traits.contains(.traitMonoSpace),
                bold: traits.contains(.traitBold),
                italic: traits.contains(.traitItalic)
            )
            return Match(face: face, descriptor: descriptor)
        }
    }

    private static let lock = NSLock()
    // The lock guards the cache; CTFontDescriptor is immutable.
    nonisolated(unsafe) private static var cached: [CTFontDescriptor]?
}

/// The facts the fallback ranking needs about one installed face. Pure so it
/// can be tested with fixtures.
struct TerminalFallbackFace: Equatable, Sendable {
    let postScriptName: String
    let family: String
    let monospaced: Bool
    let bold: Bool
    let italic: Bool
}
