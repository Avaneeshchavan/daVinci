import AppKit
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import Metal

/// The faces and weights a family offers, and the measured glyph quality. The histogram check
/// renders the same 12 pt line through the Metal path and through CoreText,
/// then compares how many pixels sit on an edge and how much ink the line
/// uses. The committed PNGs are the evidence; `UPDATE_GOLDENS=1` rewrites
/// them so a reviewer can see the exact frames the numbers came from.
@MainActor
enum GlyphWeightChecks {
    private static let sample = "The quick brown fox 0123456789 {}[]()<>/\\|"
    private static let scale: CGFloat = 2
    private static let size: CGFloat = TerminalFont.defaultSize

    static func run(_ check: (String, Bool, String) -> Void) {
        weightChecks(check)
        histogramChecks(check)
    }

    // MARK: - Weights

    /// Every expectation comes from the faces the font itself publishes: the
    /// system family and Menlo, the app's default, each checked face by face
    /// and weight by weight.
    private static func weightChecks(_ check: (String, Bool, String) -> Void) {
        for family in ["", "Menlo"] {
            familyChecks(family, check)
        }
        check(
            "weight: a family that is not installed draws the system face",
            TerminalFont(family: "No Such Family 7f3a").regularFace?.postScriptName
                == TerminalFont().regularFace?.postScriptName,
            "\(String(describing: TerminalFont(family: "No Such Family 7f3a").regularFace))"
        )
    }

    private static func familyChecks(_ family: String, _ check: (String, Bool, String) -> Void) {
        let label = family.isEmpty ? "system" : family
        let base = TerminalFont(family: family, size: size)
        let faces = base.faces
        func postScript(_ font: CTFont) -> String { CTFontCopyPostScriptName(font) as String }
        check("weight: \(label) publishes fixed-pitch faces", !faces.isEmpty, "\(faces.count)")
        guard !faces.isEmpty else { return }

        let normal = TerminalFontFaces.match(TerminalFontFaces.normalWeight, in: faces.filter { !$0.italic })
        check(
            "weight: \(label) draws its normal face when nothing is set",
            base.regularFace == normal && base.cssWeight == Int(TerminalFontFaces.normalWeight),
            "\(postScript(base.regular)) at \(base.cssWeight)"
        )

        for face in faces {
            let chosen = TerminalFont(family: family, size: size, face: face.postScriptName)
            check(
                "weight: \(label) style \(face.styleName) draws that face",
                chosen.regularFace == face
                    && TerminalFontFaces.describe(chosen.regular).postScriptName == face.postScriptName
                    && chosen.cssWeight == Int(face.weight.rounded()),
                "\(postScript(chosen.regular)) at \(chosen.cssWeight)"
            )
            let byStyleName = TerminalFont(family: family, size: size, face: face.styleName)
            check(
                "weight: \(label) style name \(face.styleName) reads the same face",
                faces.first { $0.styleName == face.styleName } == byStyleName.regularFace,
                "\(String(describing: byStyleName.regularFace))"
            )
        }

        let cell = TerminalMetrics(font: base, displayScale: scale).cellWidth
        for italic in [false, true] {
            let slant = faces.filter { $0.italic == italic }
            guard !slant.isEmpty else { continue }
            for weight in TerminalFontFaces.weights(in: faces, italic: italic) {
                let slantBase = slant.first.map {
                    TerminalFont(family: family, size: size, face: $0.postScriptName)
                } ?? base
                let setting = slantBase.setting(choosing: weight)
                let font = TerminalFont(family: family, size: size, weight: setting.weight, face: setting.face)
                let face = font.regularFace
                let style = italic ? "italic" : "upright"
                check(
                    "weight: \(label) \(style) offers \(weight) and draws at it",
                    face != nil && font.cssWeight == weight && face?.italic == italic,
                    "\(postScript(font.regular)) at \(font.cssWeight)"
                )
                let boldWeight = TerminalFont.cssWeight(of: font.bold)
                let heavier = slant.contains { $0.weight > Double(weight) + 0.5 || $0.weightAxis.map { $0.upperBound > Double(weight) } == true }
                check(
                    "weight: \(label) \(style) \(weight) bolds with a heavier face when the family has one",
                    heavier ? boldWeight > weight : boldWeight >= weight,
                    "bold \(postScript(font.bold)) at \(boldWeight)"
                )
                check(
                    "weight: \(label) \(style) \(weight) keeps the cell",
                    TerminalMetrics(font: font, displayScale: scale).cellWidth == cell,
                    "\(TerminalMetrics(font: font, displayScale: scale).cellWidth) vs \(cell)"
                )
            }
        }
    }

    // MARK: - Histogram

    private static func histogramChecks(_ check: (String, Bool, String) -> Void) {
        for (name, palette) in [
            ("dark", TerminalPalette.reference),
            ("light", TerminalTheme.palette(for: .light)),
        ] {
            histogramCheck(name: name, palette: palette, check: check)
        }
    }

    private static func histogramCheck(
        name: String,
        palette: TerminalPalette,
        check: (String, Bool, String) -> Void
    ) {
        let font = TerminalFont()
        let postScript = CTFontCopyPostScriptName(font.regular) as String
        let metrics = TerminalMetrics(font: font, displayScale: scale)
        let characters = Array(sample)
        let cells = characters.map { TerminalCell(text: String($0)) }
        let frame = TerminalFrame(
            columns: cells.count,
            rows: 1,
            screenRows: [TerminalRow(cells: cells)],
            cursor: nil,
            defaultForeground: .defaultForeground,
            defaultBackground: .defaultBackground,
            images: []
        )
        let bounds = CGRect(
            x: 0,
            y: 0,
            width: CGFloat(cells.count) * metrics.cellWidth,
            height: metrics.cellHeight
        )

        let reference = CoreTextTerminalRenderer(
            font: font,
            palette: palette,
            displayScale: scale
        )
        let catalog = FontCatalog(primaryFamily: postScript, size: size)
        let atlas = GlyphAtlas(rasterizer: CoreTextGlyphRasterizer(catalog: catalog))
        guard let metal = MetalTerminalRenderer(
            reference: reference,
            catalog: catalog,
            atlas: atlas,
            pixelScale: scale
        ) else {
            check(
                "glyph weight: offscreen Metal render",
                true,
                "skipped: MTLCreateSystemDefaultDevice returned nil"
            )
            return
        }
        guard let actual = metal.render(frame, in: bounds, pixelScale: scale) else {
            check("glyph weight: offscreen Metal render", false, "render returned nil")
            return
        }
        guard let expected = nativeRender(
            text: sample,
            font: font.regular,
            palette: palette,
            bounds: bounds
        ) else {
            check("glyph weight: native CoreText render", false, "context or line failed")
            return
        }

        let actualCoverage = coverage(of: actual, palette: palette)
        let expectedCoverage = coverage(of: expected, palette: palette)
        let actualStats = histogram(actualCoverage)
        let expectedStats = histogram(expectedCoverage)
        let goldens = goldenDirectory()

        if ProcessInfo.processInfo.environment["UPDATE_GOLDENS"] == "1" {
            guard let directory = goldens else {
                check("glyph weight: goldens directory exists", false, goldensDetail)
                return
            }
            let metalURL = directory.appendingPathComponent("glyph-weight-metal-\(name)-2x.png")
            let nativeURL = directory.appendingPathComponent("glyph-weight-native-\(name)-2x.png")
            let wrote = writePNG(actual, to: metalURL)
                && writePNG(expected, to: nativeURL)
            check("glyph weight: \(name) goldens written", wrote, "\(metalURL.lastPathComponent)")
        }

        if let directory = goldens {
            let metalGolden = loadBitmap(
                directory.appendingPathComponent("glyph-weight-metal-\(name)-2x.png")
            )
            let nativeGolden = loadBitmap(
                directory.appendingPathComponent("glyph-weight-native-\(name)-2x.png")
            )
            check(
                "glyph weight: \(name) committed goldens decode",
                metalGolden != nil && nativeGolden != nil,
                "run the suite with UPDATE_GOLDENS=1"
            )
            if let metalGolden, let nativeGolden {
                let metalStats = histogram(coverage(of: metalGolden, palette: palette))
                let nativeStats = histogram(coverage(of: nativeGolden, palette: palette))
                check(
                    "glyph weight: \(name) committed PNGs match the current renders",
                    within(metalStats, actualStats) && within(nativeStats, expectedStats),
                    "metal \(metalStats) \(actualStats), native \(nativeStats) \(expectedStats)"
                )
            }
        }

        let edgeDelta = relativeDelta(Double(actualStats.edge), Double(expectedStats.edge))
        let inkDelta = relativeDelta(actualStats.ink, expectedStats.ink)
        check(
            "glyph weight: \(name) edge pixels are within 10% of native",
            edgeDelta <= 0.10,
            String(format: "metal %d native %d delta %.3f", actualStats.edge, expectedStats.edge, edgeDelta)
        )
        check(
            "glyph weight: \(name) total ink is within 5% of native",
            inkDelta <= 0.05,
            String(format: "metal %.1f native %.1f delta %.3f", actualStats.ink, expectedStats.ink, inkDelta)
        )
        print(
            String(
                format: "glyph weight \(name): edges metal=%d native=%d (%.3f), ink metal=%.1f native=%.1f (%.3f)",
                actualStats.edge,
                expectedStats.edge,
                edgeDelta,
                actualStats.ink,
                expectedStats.ink,
                inkDelta
            )
        )
    }

    private struct Histogram {
        var edge: Int
        var ink: Double
    }

    private static func histogram(_ coverage: [Double]) -> Histogram {
        var edge = 0
        var ink = 0.0
        for value in coverage {
            if value > 0.15 && value < 0.85 { edge += 1 }
            ink += value
        }
        return Histogram(edge: edge, ink: ink)
    }

    private static func coverage(of bitmap: MetalBitmap, palette: TerminalPalette) -> [Double] {
        // BGRA from the Metal target. The green channel carries coverage with
        // monochrome text and the same background the native render fills.
        let background = Double(palette.background.green)
        let foreground = Double(palette.foreground.green)
        let span = foreground - background
        var values = [Double](repeating: 0, count: bitmap.width * bitmap.height)
        guard abs(span) > 0.001 else { return values }
        for pixel in values.indices {
            let green = Double(bitmap.pixels[pixel * 4 + 1]) / 255
            values[pixel] = min(1, max(0, (green - background) / span))
        }
        return values
    }

    private static func relativeDelta(_ actual: Double, _ expected: Double) -> Double {
        guard expected != 0 else { return actual == 0 ? 0 : .infinity }
        return abs(actual - expected) / expected
    }

    private static func within(_ first: Histogram, _ second: Histogram) -> Bool {
        relativeDelta(Double(first.edge), Double(second.edge)) <= 0.10
            && relativeDelta(first.ink, second.ink) <= 0.05
    }

    // MARK: - Native CoreText

    private static func nativeRender(
        text: String,
        font: CTFont,
        palette: TerminalPalette,
        bounds: CGRect
    ) -> MetalBitmap? {
        let width = max(1, Int((bounds.width * scale).rounded()))
        let height = max(1, Int((bounds.height * scale).rounded()))
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue
            | CGBitmapInfo.byteOrder32Little.rawValue
        let created: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else { return false }
            context.setFillColor(palette.background.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.setShouldAntialias(true)
            context.setShouldSmoothFonts(false)
            context.setAllowsFontSubpixelPositioning(false)
            context.setAllowsFontSubpixelQuantization(false)
            context.scaleBy(x: scale, y: scale)
            let attributes: [NSAttributedString.Key: Any] = [
                kCTFontAttributeName as NSAttributedString.Key: font,
                kCTForegroundColorAttributeName as NSAttributedString.Key: palette.foreground.cgColor,
            ]
            let line = CTLineCreateWithAttributedString(
                NSAttributedString(string: text, attributes: attributes)
            )
            context.setFillColor(palette.foreground.cgColor)
            context.textPosition = CGPoint(x: 0, y: TerminalMetrics(font: TerminalFont(size: size), displayScale: scale).baselineY(0, in: bounds))
            CTLineDraw(line, context)
            return true
        }
        guard created else { return nil }
        return MetalBitmap(width: width, height: height, pixels: pixels)
    }

    // MARK: - Goldens

    private static var goldensDetail: String {
        "missing the Renderer/Goldens directory beside the tests"
    }

    private static func goldenDirectory() -> URL? {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let directory = tests.deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Renderer/Goldens", isDirectory: true)
        guard FileManager.default.fileExists(atPath: directory.path) else { return nil }
        return directory
    }

    private static func writePNG(_ bitmap: MetalBitmap, to url: URL) -> Bool {
        guard let provider = CGDataProvider(data: Data(bitmap.pixels) as CFData),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(
                  width: bitmap.width,
                  height: bitmap.height,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: bitmap.bytesPerRow,
                  space: colorSpace,
                  bitmapInfo: CGBitmapInfo(
                      rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue
                          | CGBitmapInfo.byteOrder32Little.rawValue
                  ),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: false,
                  intent: .defaultIntent
              ),
              let data = CFDataCreateMutable(nil, 0),
              let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)
        else {
            return false
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return false }
        do {
            try (data as Data).write(to: url)
            return true
        } catch {
            return false
        }
    }

    private static func loadBitmap(_ url: URL) -> MetalBitmap? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else {
            return nil
        }
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue
            | CGBitmapInfo.byteOrder32Little.rawValue
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: image.width * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard drawn else { return nil }
        return MetalBitmap(width: image.width, height: image.height, pixels: pixels)
    }
}
