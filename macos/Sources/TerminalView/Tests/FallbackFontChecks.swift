import CoreText
import Foundation

enum FallbackFontChecks {
    static func run(_ check: (String, Bool) -> Void) {
        rankingChecks(check)
        cascadeChecks(check)
        cacheChecks(check)
    }

    private static func rankingChecks(_ check: (String, Bool) -> Void) {
        let monoRegular = TerminalFallbackFace(
            postScriptName: "Zeta-Mono",
            family: "Zeta",
            monospaced: true,
            bold: false,
            italic: false
        )
        let monoBold = TerminalFallbackFace(
            postScriptName: "Alpha-Bold",
            family: "Alpha",
            monospaced: true,
            bold: true,
            italic: false
        )
        let monoItalic = TerminalFallbackFace(
            postScriptName: "Beta-Italic",
            family: "Beta",
            monospaced: true,
            bold: false,
            italic: true
        )
        check(
            "fallback: the mono regular face wins",
            TerminalFallbackFonts.choose(from: [monoBold, monoItalic, monoRegular])
                == monoRegular
        )

        let plainProportional = TerminalFallbackFace(
            postScriptName: "Aaa-Plain",
            family: "Aaa",
            monospaced: false,
            bold: false,
            italic: false
        )
        check(
            "fallback: a monospaced face beats a plain proportional one",
            TerminalFallbackFonts.choose(from: [plainProportional, monoBold]) == monoBold
        )
        check(
            "fallback: a plain face is chosen only within the best weight",
            TerminalFallbackFonts.choose(from: [monoBold, monoItalic])?.postScriptName
                == "Alpha-Bold"
        )

        let secondMono = TerminalFallbackFace(
            postScriptName: "Zeta-Mono",
            family: "Zeta",
            monospaced: true,
            bold: false,
            italic: false
        )
        let firstMono = TerminalFallbackFace(
            postScriptName: "Aardvark-Mono",
            family: "Aardvark",
            monospaced: true,
            bold: false,
            italic: false
        )
        check(
            "fallback: the first PostScript name is stable",
            TerminalFallbackFonts.choose(from: [secondMono, firstMono]) == firstMono
        )

        let lastResort = TerminalFallbackFace(
            postScriptName: "LastResort",
            family: "LastResort",
            monospaced: true,
            bold: false,
            italic: false
        )
        check(
            "fallback: LastResort is never chosen",
            TerminalFallbackFonts.choose(from: [lastResort]) == nil
        )
        check(
            "fallback: no candidates choose nothing",
            TerminalFallbackFonts.choose(from: []) == nil
        )
    }

    /// The probe codepoints are private use, so no family name appears here.
    private static func cascadeChecks(_ check: (String, Bool) -> Void) {
        let menlo = CTFontCreateWithName("Menlo" as CFString, 13, nil)
        let target = "你"
        let face = CTFontCreateForString(
            menlo,
            target as CFString,
            CFRange(location: 0, length: target.utf16.count)
        )
        let faceName = CTFontCopyPostScriptName(face) as String
        let menloName = CTFontCopyPostScriptName(menlo) as String
        guard faceName != "LastResort", faceName != menloName else {
            print("skip: fallback cascade — no installed face covers \(target)")
            return
        }

        let descriptor = CTFontCopyFontDescriptor(face)
        let font = TerminalFont(
            family: "Menlo",
            size: 13,
            fallbackDescriptors: [descriptor]
        )
        let text = "A\(target)"
        let attributed = NSAttributedString(
            string: text,
            attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font.regular]
        )
        let line = CTLineCreateWithAttributedString(attributed as CFAttributedString)
        let runs = CTLineGetGlyphRuns(line) as? [CTRun] ?? []

        var latinName: String?
        var targetName: String?
        for run in runs {
            let range = CTRunGetStringRange(run)
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard range.length > 0,
                  let value = attributes[kCTFontAttributeName as String]
            else { continue }
            let object = value as CFTypeRef
            guard CFGetTypeID(object) == CTFontGetTypeID() else { continue }
            let runFont = unsafeDowncast(object, to: CTFont.self)
            let name = CTFontCopyPostScriptName(runFont) as String
            if range.location == 0 {
                latinName = name
            }
            if range.location == 1 {
                targetName = name
            }
        }
        check("fallback: Latin keeps the primary face", latinName == menloName)
        check("fallback: the cascade supplies the missing glyph", targetName == faceName)

        probeCascadeChecks(check)

        for scale in [CGFloat(1), 2] {
            let cascaded = TerminalMetrics(
                font: TerminalFont(
                    family: "Menlo",
                    size: 13,
                    fallbackDescriptors: [descriptor]
                ),
                displayScale: scale
            )
            let plain = TerminalMetrics(
                font: TerminalFont(family: "Menlo", size: 13, fallbackDescriptors: []),
                displayScale: scale
            )
            check(
                "fallback: the cascade keeps the \(Int(scale))x grid",
                cascaded == plain
            )
        }
    }

    /// A descriptor answered by a character-set query is bound to that set.
    /// The cascade must cover every probe, not only the one that found the
    /// face. This needs an installed symbol font, so CI prints a skip.
    private static func probeCascadeChecks(_ check: (String, Bool) -> Void) {
        let fallbacks = TerminalFallbackFonts.descriptors()
        guard let descriptor = fallbacks.first,
              let faceName = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String
        else {
            print("skip: fallback probes — no installed symbol font")
            return
        }
        let font = TerminalFont(family: "Menlo", size: 13, fallbackDescriptors: fallbacks)
        let text = "\u{F179}\u{E0B0}\u{F015}\u{E0A0}"
        let attributed = NSAttributedString(
            string: text,
            attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font.regular]
        )
        let line = CTLineCreateWithAttributedString(attributed as CFAttributedString)
        let names = (CTLineGetGlyphRuns(line) as? [CTRun] ?? []).compactMap { run -> String? in
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard let value = attributes[kCTFontAttributeName as String] else { return nil }
            let object = value as CFTypeRef
            guard CFGetTypeID(object) == CTFontGetTypeID() else { return nil }
            return CTFontCopyPostScriptName(unsafeDowncast(object, to: CTFont.self)) as String
        }
        check(
            "fallback: every probe draws from the chosen face",
            !names.isEmpty && names.allSatisfy { $0 == faceName }
        )
    }

    private static func cacheChecks(_ check: (String, Bool) -> Void) {
        let clock = ContinuousClock()
        TerminalFallbackFonts.invalidate()
        var first: [CTFontDescriptor] = []
        let cold = clock.measure {
            first = TerminalFallbackFonts.descriptors()
        }
        let warm = clock.measure {
            _ = TerminalFallbackFonts.descriptors()
        }
        let again = TerminalFallbackFonts.descriptors()
        let postScriptNames = first.compactMap {
            CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String
        }
        print(
            "fallback: discovery \(milliseconds(cold)) ms for "
                + "\(postScriptNames) face(s), cached \(milliseconds(warm)) ms"
        )
        check(
            "fallback: the lookup is cached",
            postScriptNames == names(of: again)
        )
        check(
            "fallback: the cascade holds at most one face",
            first.count <= 1
        )
    }

    private static func names(of descriptors: [CTFontDescriptor]) -> [String] {
        descriptors.compactMap {
            CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String
        }
    }

    private static func milliseconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1e15
    }
}
