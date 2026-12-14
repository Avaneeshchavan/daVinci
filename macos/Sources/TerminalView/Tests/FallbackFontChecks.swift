import CoreGraphics
import CoreText
import Foundation

/// The fallback names no family and no codepoint, so neither do these checks:
/// each one finds its subject among the fonts installed on the machine and
/// prints a skip when the machine has none.
@MainActor
enum FallbackFontChecks {
    static func run(_ check: (String, Bool) -> Void) {
        rankingChecks(check)
        scalarChecks(check)
        let primary = CTFontCreateWithName("Menlo" as CFString, 13, nil)
        unchangedLineChecks(check, primary: primary)
        cascadeFitChecks(check, primary: primary)
        guard let subject = Subject.find(primary: primary) else {
            print("skip: fallback lookup — no installed face covers a LastResort codepoint")
            return
        }
        lookupChecks(check, primary: primary, subject: subject)
        cacheChecks(check, subject: subject)
        fitChecks(check, subject: subject)
    }

    private static func rankingChecks(_ check: (String, Bool) -> Void) {
        func face(_ name: String, mono: Bool, bold: Bool = false, italic: Bool = false)
            -> TerminalFallbackFace {
            TerminalFallbackFace(
                postScriptName: name,
                family: name,
                monospaced: mono,
                bold: bold,
                italic: italic
            )
        }
        let monoRegular = face("Zeta-Mono", mono: true)
        let monoBold = face("Alpha-Bold", mono: true, bold: true)
        let monoItalic = face("Beta-Italic", mono: true, italic: true)
        check(
            "fallback: the mono regular face wins",
            TerminalFallbackFonts.choose(from: [monoBold, monoItalic, monoRegular]) == monoRegular
        )
        check(
            "fallback: a monospaced face beats a plain proportional one",
            TerminalFallbackFonts.choose(from: [face("Aaa-Plain", mono: false), monoBold])
                == monoBold
        )
        check(
            "fallback: the first PostScript name is stable",
            TerminalFallbackFonts.choose(from: [monoRegular, face("Aardvark-Mono", mono: true)])?
                .postScriptName == "Aardvark-Mono"
        )
        check(
            "fallback: LastResort is never chosen",
            TerminalFallbackFonts.choose(from: [face("LastResort", mono: true)]) == nil
        )
        check(
            "fallback: no candidates choose nothing",
            TerminalFallbackFonts.choose(from: []) == nil
        )
    }

    private static func scalarChecks(_ check: (String, Bool) -> Void) {
        check(
            "fallback: a presentation selector is not required of the face",
            TerminalFallbackFonts.requiredScalars(of: "\u{2602}\u{FE0F}").map(\.value) == [0x2602]
        )
        check(
            "fallback: a combining mark is not required of the face",
            TerminalFallbackFonts.requiredScalars(of: "e\u{0301}").map(\.value) == [0x65]
        )
        check(
            "fallback: a cluster of selectors alone still asks for something",
            TerminalFallbackFonts.requiredScalars(of: "\u{FE0F}").map(\.value) == [0xFE0F]
        )
    }

    /// The common path must not cost a second shape.
    private static func unchangedLineChecks(_ check: (String, Bool) -> Void, primary: CTFont) {
        let attributed = NSMutableAttributedString(
            string: "plain text",
            attributes: [NSAttributedString.Key(kCTFontAttributeName as String): primary]
        )
        let line = CTLineCreateWithAttributedString(attributed)
        let resolved = TerminalFallbackFonts.resolvingLastResort(in: attributed, line: line)
        check("fallback: a line without LastResort is returned as is", resolved === line)
    }

    private static func lookupChecks(
        _ check: (String, Bool) -> Void,
        primary: CTFont,
        subject: Subject
    ) {
        let text = "A" + subject.cluster + "B"
        let attributed = NSMutableAttributedString(
            string: text,
            attributes: [NSAttributedString.Key(kCTFontAttributeName as String): primary]
        )
        let before = runs(of: CTLineCreateWithAttributedString(attributed))
        check(
            "fallback: CoreText alone draws the subject with LastResort",
            before.contains { $0.name == "LastResort" }
        )

        let line = TerminalFallbackFonts.resolvingLastResort(
            in: attributed,
            line: CTLineCreateWithAttributedString(attributed)
        )
        let after = runs(of: line)
        let primaryName = CTFontCopyPostScriptName(primary) as String
        check("fallback: no LastResort run is left", !after.contains { $0.name == "LastResort" })
        check(
            "fallback: Latin keeps the primary face",
            after.filter { !$0.fallback }.allSatisfy { $0.name == primaryName }
        )
        check(
            "fallback: the subject draws from the installed face that covers it",
            after.contains { $0.fallback && $0.name == subject.face }
        )
    }

    private static func cacheChecks(_ check: (String, Bool) -> Void, subject: Subject) {
        let clock = ContinuousClock()
        TerminalFallbackFonts.invalidate()
        var cold: String?
        let coldTime = clock.measure {
            cold = TerminalFallbackFonts.postScriptName(covering: subject.cluster)
        }
        var warm: String?
        let warmTime = clock.measure {
            warm = TerminalFallbackFonts.postScriptName(covering: subject.cluster)
        }
        print(
            "fallback: lookup \(milliseconds(coldTime)) ms cold, "
                + "\(milliseconds(warmTime)) ms cached"
        )
        check("fallback: the answer is cached", cold == warm && cold == subject.face)
        check("fallback: a cached answer costs no registry query", warmTime < coldTime)
    }

    /// A face found for coverage may be wider than a cell. Its ink must stay
    /// inside the cells the engine gave the character.
    private static func fitChecks(_ check: (String, Bool) -> Void, subject: Subject) {
        print("fallback: \(subject.face) advance \(subject.advance) pt")
        checkFits(check, cluster: subject.cluster, name: "the installed fallback glyph")
    }

    /// CoreText's own cascade can pick a face for a supplementary private-use
    /// icon whose ink is wider than its advance. That glyph is fitted too.
    private static func cascadeFitChecks(_ check: (String, Bool) -> Void, primary: CTFont) {
        let cellWidth = TerminalMetrics(font: TerminalFont(family: "Menlo", size: 13)).cellWidth
        let primaryName = CTFontCopyPostScriptName(primary) as String
        let candidates = Subject.coveredPrivateUse(UInt32(0xF0000)...0xF1FFF)
        let wide = candidates.lazy.compactMap { value -> String? in
            guard let scalar = Unicode.Scalar(value) else { return nil }
            let cluster = String(scalar)
            let face = CTFontCreateForString(
                primary,
                cluster as CFString,
                CFRange(location: 0, length: cluster.utf16.count)
            )
            let name = CTFontCopyPostScriptName(face) as String
            guard name != "LastResort", name != primaryName else { return nil }
            var characters = Array(cluster.utf16)
            var glyphs = [CGGlyph](repeating: 0, count: characters.count)
            guard CTFontGetGlyphsForCharacters(face, &characters, &glyphs, characters.count)
            else { return nil }
            let ink = CTFontGetBoundingRectsForGlyphs(face, .horizontal, &glyphs, nil, 1)
            return ink.maxX > cellWidth ? cluster : nil
        }.first
        guard let wide else {
            print("skip: fallback cascade fit — no cascade face draws a private-use glyph past its cell")
            return
        }
        checkFits(check, cluster: wide, name: "a cascade private-use glyph")
    }

    private static func checkFits(_ check: (String, Bool) -> Void, cluster: String, name: String) {
        let renderer = CoreTextTerminalRenderer(font: TerminalFont(family: "Menlo", size: 13))
        let metrics = renderer.metrics
        let columns = 4
        let bounds = CGRect(
            x: 0,
            y: 0,
            width: CGFloat(columns) * metrics.cellWidth,
            height: metrics.cellHeight
        )
        let cells = [TerminalCell(text: cluster)]
            + Array(repeating: TerminalCell(text: " "), count: columns - 1)
        let frame = TerminalFrame(
            columns: columns,
            rows: 1,
            screenRows: [TerminalRow(cells: cells)]
        )
        guard let ink = inkColumns(renderer, frame: frame, bounds: bounds, scale: 2) else {
            check("fallback: the fit render has a context", false)
            return
        }
        let cellPixels = Int((metrics.cellWidth * 2).rounded())
        print("fallback: \(name) inks columns \(ink.lowerBound)..<\(ink.upperBound) of a \(cellPixels) px cell")
        check("fallback: \(name) draws", !ink.isEmpty)
        // One pixel of antialiasing past the edge is invisible.
        check("fallback: \(name) stays inside its cell", ink.upperBound <= cellPixels + 1)
    }

    // MARK: - Helpers

    /// A cluster the primary face and CoreText's cascade draw with
    /// LastResort, and the installed face that covers it. The widest such
    /// glyph is preferred so the fit check has something to fit.
    private struct Subject {
        let cluster: String
        let face: String
        let advance: CGFloat

        static func find(primary: CTFont) -> Subject? {
            var best: Subject?
            for value in coveredPrivateUse(UInt32(0xE000)...0xF8FF).prefix(64) {
                guard let scalar = Unicode.Scalar(value) else { continue }
                let cluster = String(scalar)
                let system = CTFontCreateForString(
                    primary,
                    cluster as CFString,
                    CFRange(location: 0, length: cluster.utf16.count)
                )
                guard (CTFontCopyPostScriptName(system) as String) == "LastResort" else { continue }
                guard let name = TerminalFallbackFonts.postScriptName(covering: cluster) else {
                    continue
                }
                let advance = advanceOf(cluster, face: name)
                if best == nil || advance > best!.advance {
                    best = Subject(cluster: cluster, face: name, advance: advance)
                }
                // One wider than a cell exercises the fit; stop there.
                if advance > CTFontGetSize(primary) { break }
            }
            return best
        }

        /// Private-use codepoints some installed face covers, read from the
        /// faces' own character sets so the scan costs no registry query.
        static func coveredPrivateUse(_ range: ClosedRange<UInt32>) -> [UInt32] {
            let collection = CTFontCollectionCreateFromAvailableFonts(nil)
            let descriptors = CTFontCollectionCreateMatchingFontDescriptors(collection)
                as? [CTFontDescriptor] ?? []
            var covered = Set<UInt32>()
            for descriptor in descriptors {
                let font = CTFontCreateWithFontDescriptor(descriptor, 13, nil)
                guard (CTFontCopyPostScriptName(font) as String) != "LastResort" else { continue }
                let set = CTFontCopyCharacterSet(font)
                for value in range where CFCharacterSetIsLongCharacterMember(set, value) {
                    covered.insert(value)
                }
            }
            return covered.sorted()
        }

        private static func advanceOf(_ cluster: String, face name: String) -> CGFloat {
            let font = CTFontCreateWithName(name as CFString, 13, nil)
            var characters = Array(cluster.utf16)
            var glyphs = [CGGlyph](repeating: 0, count: characters.count)
            _ = CTFontGetGlyphsForCharacters(font, &characters, &glyphs, characters.count)
            var advances = [CGSize](repeating: .zero, count: glyphs.count)
            _ = CTFontGetAdvancesForGlyphs(font, .horizontal, &glyphs, &advances, glyphs.count)
            return advances.reduce(0) { $0 + $1.width }
        }
    }

    private static func runs(of line: CTLine) -> [(name: String, fallback: Bool)] {
        (CTLineGetGlyphRuns(line) as? [CTRun] ?? []).compactMap { run in
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard let value = attributes[kCTFontAttributeName as String] else { return nil }
            let object = value as CFTypeRef
            guard CFGetTypeID(object) == CTFontGetTypeID() else { return nil }
            let name = CTFontCopyPostScriptName(unsafeDowncast(object, to: CTFont.self)) as String
            return (name, attributes[TerminalFallbackFonts.runAttribute.rawValue] != nil)
        }
    }

    /// The pixel columns holding anything other than the background.
    private static func inkColumns(
        _ renderer: CoreTextTerminalRenderer,
        frame: TerminalFrame,
        bounds: CGRect,
        scale: CGFloat
    ) -> Range<Int>? {
        let width = Int((bounds.width * scale).rounded())
        let height = Int((bounds.height * scale).rounded())
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue
            | CGBitmapInfo.byteOrder32Little.rawValue
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else { return false }
            context.scaleBy(x: scale, y: scale)
            renderer.draw(frame, in: context, bounds: bounds, showCursor: false)
            return true
        }
        guard drawn else { return nil }
        let background = Array(pixels[(width - 1) * 4..<(width * 4)])
        var first = width
        var last = -1
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                let differs = (0..<3).contains {
                    abs(Int(pixels[offset + $0]) - Int(background[$0])) > 24
                }
                if differs {
                    first = min(first, x)
                    last = max(last, x)
                }
            }
        }
        return last < first ? 0..<0 : first..<(last + 1)
    }

    private static func milliseconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1e15
    }
}
