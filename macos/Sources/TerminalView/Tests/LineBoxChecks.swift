import CoreGraphics
import CoreText
import Foundation

/// Glyphs drawn to fill their face's line box fill the cell; other glyphs
/// are untouched. Subjects come from the installed fonts' own outlines, so
/// no codepoint or family is named, and a machine without one prints a skip.
@MainActor
enum LineBoxChecks {
    static func run(_ check: (String, Bool) -> Void) {
        ordinaryTextChecks(check)
        let menlo = CTFontCreateWithName("Menlo" as CFString, 13, nil)
        if let filler = findLineBoxGlyph(primary: menlo) {
            for lineHeight in [CGFloat(0), 20] {
                fillChecks(check, filler: filler, lineHeight: lineHeight)
            }
        } else {
            print("skip: line box — no installed face draws a private-use glyph across its line box")
        }
        if let tall = findTallFallbackGlyph(primary: menlo) {
            tallFaceChecks(check, cluster: tall)
        } else {
            print("skip: line box — no fallback face has a line taller than the cell")
        }
    }

    /// Letters, digits, punctuation, CJK and emoji never fill their face's
    /// line box, so ordinary text keeps its own size and baseline.
    private static func ordinaryTextChecks(_ check: (String, Bool) -> Void) {
        let ascii = String((0x21...0x7E).map { Character(Unicode.Scalar(UInt8($0))) })
        for font in [TerminalFont(family: "Menlo", size: 13), TerminalFont(size: 13)] {
            for face in [font.regular, font.bold, font.italic, font.boldItalic] {
                let name = CTFontCopyPostScriptName(face) as String
                for text in [ascii, "你好世界", "😀👍🏽"] {
                    let fillers = shapedRuns(text, face: face).filter { run in
                        lineBox(run) != nil
                    }
                    check(
                        "line box: \(name) draws \(text.unicodeScalars.count) ordinary characters unchanged",
                        fillers.isEmpty
                    )
                }
            }
        }
    }

    private static func fillChecks(_ check: (String, Bool) -> Void, filler: LineBoxGlyph, lineHeight: CGFloat) {
        let cluster = filler.cluster
        let renderer = CoreTextTerminalRenderer(
            font: TerminalFont(family: "Menlo", size: 13, lineHeightPercent: lineHeight)
        )
        let metrics = renderer.metrics
        guard let ink = ink(of: cluster, renderer: renderer) else {
            check("line box: the render has a context", false)
            return
        }
        let cell = CGRect(
            x: (metrics.cellWidth * 2).rounded(),
            y: (metrics.cellHeight * 2).rounded(),
            width: (metrics.cellWidth * 2).rounded(),
            height: (metrics.cellHeight * 2).rounded()
        )
        print(
            "line box: U+\(String(filler.cluster.unicodeScalars.first!.value, radix: 16, uppercase: true)) "
                + "overshoot \(filler.leading)/\(filler.trailing), \(lineHeight)% line, cell \(cell), ink \(ink)"
        )
        // One pixel of antialiasing at an edge is invisible.
        check(
            "line box: a line-box glyph reaches every edge of a \(Int(lineHeight))% cell",
            ink.minX <= cell.minX + 1 && ink.maxX >= cell.maxX - 1
                && ink.minY <= cell.minY + 1 && ink.maxY >= cell.maxY - 1
        )
        // Ink the font drew past its box keeps the same fraction of the
        // cell: that overlap is how a font hides the seam between segments.
        check(
            "line box: a line-box glyph overlaps its neighbours only by the font's own overshoot",
            ink.minX >= cell.minX - (filler.leading * cell.width).rounded(.up) - 1
                && ink.maxX <= cell.maxX + (filler.trailing * cell.width).rounded(.up) + 1
                && ink.minY >= cell.minY - (filler.below * cell.height).rounded(.up) - 1
                && ink.maxY <= cell.maxY + (filler.above * cell.height).rounded(.up) + 1
        )
    }

    private static func tallFaceChecks(_ check: (String, Bool) -> Void, cluster: String) {
        let renderer = CoreTextTerminalRenderer(font: TerminalFont(family: "Menlo", size: 13))
        let height = (renderer.metrics.cellHeight * 2).rounded()
        guard let ink = ink(of: cluster, renderer: renderer) else {
            check("line box: the render has a context", false)
            return
        }
        print("line box: tall-face glyph ink \(ink), row \(height)..<\(2 * height) px")
        check(
            "line box: a fallback face's tall line is fitted to the row",
            !ink.isEmpty && ink.minY >= height - 1 && ink.maxY <= 2 * height + 1
        )
    }

    // MARK: - Subjects

    /// A private-use cluster the renderer draws from a face whose glyph fills
    /// that face's line box.
    struct LineBoxGlyph {
        let cluster: String
        /// Ink past the glyph's advance, as fractions of the advance, and
        /// past its face's descent and ascent, as fractions of that line.
        let leading: CGFloat
        let trailing: CGFloat
        let below: CGFloat
        let above: CGFloat
    }

    private static func findLineBoxGlyph(primary: CTFont) -> LineBoxGlyph? {
        for value in privateUse(primary: primary).prefix(400) {
            guard let (cluster, font) = fallback(value, primary: primary) else { continue }
            var characters = Array(cluster.utf16)
            var glyphs = [CGGlyph](repeating: 0, count: characters.count)
            guard CTFontGetGlyphsForCharacters(font, &characters, &glyphs, characters.count) else { continue }
            var advances = [CGSize](repeating: .zero, count: glyphs.count)
            CTFontGetAdvancesForGlyphs(font, .horizontal, &glyphs, &advances, glyphs.count)
            let fills = CoreTextTerminalRenderer.lineBoxGlyphs(
                font: font,
                glyphs: [glyphs[0]],
                advances: [advances[0]],
                tolerance: 0.25
            )
            guard fills?.first == true, advances[0].width > 0 else { continue }
            let ink = CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyphs, nil, 1)
            let ascent = CTFontGetAscent(font)
            let descent = CTFontGetDescent(font)
            return LineBoxGlyph(
                cluster: cluster,
                leading: max(0, -ink.minX) / advances[0].width,
                trailing: max(0, ink.maxX - advances[0].width) / advances[0].width,
                below: max(0, -descent - ink.minY) / (ascent + descent),
                above: max(0, ink.maxY - ascent) / (ascent + descent)
            )
        }
        return nil
    }

    /// A private-use cluster drawn from a face whose line is taller than the
    /// cell and whose glyph, at its natural size, would leave the row.
    private static func findTallFallbackGlyph(primary: CTFont) -> String? {
        let cellHeight = TerminalMetrics(font: TerminalFont(family: "Menlo", size: 13)).cellHeight
        for value in privateUse(primary: primary).prefix(400) {
            guard let (cluster, font) = fallback(value, primary: primary) else { continue }
            guard CTFontGetAscent(font) + CTFontGetDescent(font) > cellHeight else { continue }
            var characters = Array(cluster.utf16)
            var glyphs = [CGGlyph](repeating: 0, count: characters.count)
            guard CTFontGetGlyphsForCharacters(font, &characters, &glyphs, characters.count) else { continue }
            let ink = CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyphs, nil, 1)
            if ink.height > cellHeight { return cluster }
        }
        return nil
    }

    private static func fallback(_ value: UInt32, primary: CTFont) -> (String, CTFont)? {
        guard let scalar = Unicode.Scalar(value) else { return nil }
        let cluster = String(scalar)
        guard let font = TerminalFallbackFonts.face(covering: cluster, size: CTFontGetSize(primary))
        else { return nil }
        return (cluster, font)
    }

    /// Private-use codepoints some installed face covers and the primary
    /// face and CoreText's cascade leave to LastResort.
    private static func privateUse(primary: CTFont) -> [UInt32] {
        let collection = CTFontCollectionCreateFromAvailableFonts(nil)
        let descriptors = CTFontCollectionCreateMatchingFontDescriptors(collection)
            as? [CTFontDescriptor] ?? []
        var covered = Set<UInt32>()
        for descriptor in descriptors {
            let font = CTFontCreateWithFontDescriptor(descriptor, 13, nil)
            guard (CTFontCopyPostScriptName(font) as String) != "LastResort" else { continue }
            let set = CTFontCopyCharacterSet(font)
            for value in UInt32(0xE000)...0xF8FF where CFCharacterSetIsLongCharacterMember(set, value) {
                covered.insert(value)
            }
        }
        return covered.sorted().filter { value in
            guard let scalar = Unicode.Scalar(value) else { return false }
            let cluster = String(scalar)
            let system = CTFontCreateForString(
                primary,
                cluster as CFString,
                CFRange(location: 0, length: cluster.utf16.count)
            )
            return (CTFontCopyPostScriptName(system) as String) == "LastResort"
        }
    }

    // MARK: - Helpers

    private static func shapedRuns(_ text: String, face: CTFont) -> [CTRun] {
        let attributed = NSAttributedString(
            string: text,
            attributes: [NSAttributedString.Key(kCTFontAttributeName as String): face]
        )
        let line = CTLineCreateWithAttributedString(attributed)
        return CTLineGetGlyphRuns(line) as? [CTRun] ?? []
    }

    private static func lineBox(_ run: CTRun) -> [Bool]? {
        let count = CTRunGetGlyphCount(run)
        guard count > 0 else { return nil }
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var advances = [CGSize](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
        CTRunGetAdvances(run, CFRange(location: 0, length: count), &advances)
        let attributes = CTRunGetAttributes(run) as NSDictionary
        guard let value = attributes[kCTFontAttributeName as String] else { return nil }
        let object = value as CFTypeRef
        guard CFGetTypeID(object) == CTFontGetTypeID() else { return nil }
        return CoreTextTerminalRenderer.lineBoxGlyphs(
            font: unsafeDowncast(object, to: CTFont.self),
            glyphs: glyphs,
            advances: advances,
            tolerance: 0.25
        )
    }

    /// The ink rectangle, in device pixels with y growing upward from the
    /// grid's bottom, of `cluster` drawn alone in the centre of a 3 × 3 grid,
    /// so ink that leaves its cell in any direction is seen.
    private static func ink(of cluster: String, renderer: CoreTextTerminalRenderer) -> CGRect? {
        let metrics = renderer.metrics
        let columns = 3
        let bounds = CGRect(
            x: 0,
            y: 0,
            width: CGFloat(columns) * metrics.cellWidth,
            height: 3 * metrics.cellHeight
        )
        let blank = TerminalRow(cells: Array(repeating: TerminalCell(text: " "), count: columns))
        let frame = TerminalFrame(
            columns: columns,
            rows: 3,
            screenRows: [
                blank,
                TerminalRow(cells: [
                    TerminalCell(text: " "),
                    TerminalCell(text: cluster),
                    TerminalCell(text: " "),
                ]),
                blank,
            ]
        )
        let scale: CGFloat = 2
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
        let background = Array(pixels[0..<4])
        var minX = width, maxX = -1, minY = height, maxY = -1
        for row in 0..<height {
            for x in 0..<width {
                let offset = (row * width + x) * 4
                let differs = (0..<3).contains {
                    abs(Int(pixels[offset + $0]) - Int(background[$0])) > 24
                }
                guard differs else { continue }
                // Bitmap rows run top-down; flip to the renderer's y-up.
                let y = height - 1 - row
                minX = min(minX, x)
                maxX = max(maxX, x + 1)
                minY = min(minY, y)
                maxY = max(maxY, y + 1)
            }
        }
        guard maxX >= minX else { return .zero }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}
