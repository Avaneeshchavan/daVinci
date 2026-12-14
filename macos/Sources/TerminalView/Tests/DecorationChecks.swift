import CoreGraphics
import CoreText
import Foundation

/// Decorations come from the face's own metrics, and box-drawing characters
/// come from the face's own glyph. Both are checked against CoreText's data,
/// so no fraction or codepoint range is asserted as a constant.
@MainActor
enum DecorationChecks {
    static func run(_ check: (String, Bool) -> Void) {
        let renderer = CoreTextTerminalRenderer(font: TerminalFont(family: "Menlo", size: 13))
        let face = renderer.font.regular
        let metrics = renderer.metrics

        underlineChecks(check, renderer: renderer, face: face, metrics: metrics)
        strikethroughChecks(check, renderer: renderer, face: face, metrics: metrics)
        boxGlyphChecks(check, renderer: renderer, metrics: metrics)
    }

    private static func underlineChecks(
        _ check: (String, Bool) -> Void,
        renderer: CoreTextTerminalRenderer,
        face: CTFont,
        metrics: TerminalMetrics
    ) {
        let frame = oneCellFrame(attributes: .underline)
        let bounds = CGRect(
            x: 0,
            y: 0,
            width: metrics.cellWidth,
            height: metrics.cellHeight
        )
        let plan = renderer.plan(frame, in: bounds, showCursor: false)
        let line = FontDecorationMetrics.underline(of: face)
        let thickness = max(1 / metrics.scale, line.thickness)
        let baseline = metrics.baselineY(0, in: bounds)
        let expected = CGRect(
            x: 0,
            y: baseline + line.top - thickness,
            width: metrics.cellWidth,
            height: thickness
        )
        let decoration = plan.decorations.first { $0.kind == .underline }
        check(
            "decoration: the underline sits at the face's own position and thickness",
            decoration?.rect == expected
        )
        check(
            "decoration: the underline is the face's thickness, not a cell fraction",
            abs((decoration?.rect.height ?? 0) - thickness) < 0.001
                && abs(thickness - CTFontGetUnderlineThickness(face)) < 0.001
        )
    }

    private static func strikethroughChecks(
        _ check: (String, Bool) -> Void,
        renderer: CoreTextTerminalRenderer,
        face: CTFont,
        metrics: TerminalMetrics
    ) {
        let frame = oneCellFrame(attributes: .strikethrough)
        let bounds = CGRect(
            x: 0,
            y: 0,
            width: metrics.cellWidth,
            height: metrics.cellHeight
        )
        let plan = renderer.plan(frame, in: bounds, showCursor: false)
        let line = FontDecorationMetrics.strikethrough(of: face)
        let thickness = max(1 / metrics.scale, line.thickness)
        let baseline = metrics.baselineY(0, in: bounds)
        let expected = CGRect(
            x: 0,
            y: baseline + line.top - thickness,
            width: metrics.cellWidth,
            height: thickness
        )
        let decoration = plan.decorations.first { $0.kind == .strikethrough }
        check(
            "decoration: the strikeout sits at the face's own position and thickness",
            decoration?.rect == expected
        )
        check(
            "decoration: the strikeout is inside the face's line",
            line.top > 0 && line.top < CTFontGetAscent(face) && line.thickness > 0
        )
    }

    /// A box glyph is drawn from its face, so its ink matches the outline
    /// CoreText reports. The hand-drawn shape this replaced reached the cell's
    /// mid-lines, which this rectangle does not cover.
    private static func boxGlyphChecks(
        _ check: (String, Bool) -> Void,
        renderer: CoreTextTerminalRenderer,
        metrics: TerminalMetrics
    ) {
        let cluster = "\u{250C}"
        let columns = 3
        let bounds = CGRect(
            x: 0,
            y: 0,
            width: CGFloat(columns) * metrics.cellWidth,
            height: 3 * metrics.cellHeight
        )
        guard let ink = LineBoxChecks.ink(of: cluster, renderer: renderer),
              !ink.isEmpty
        else {
            print("skip: decoration — no ink for \(cluster)")
            return
        }
        var characters = Array(cluster.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: characters.count)
        guard CTFontGetGlyphsForCharacters(renderer.font.regular, &characters, &glyphs, characters.count),
              glyphs[0] != 0
        else {
            print("skip: decoration — Menlo has no glyph for \(cluster)")
            return
        }
        var box = CGRect.zero
        _ = withUnsafePointer(to: glyphs[0]) {
            CTFontGetBoundingRectsForGlyphs(renderer.font.regular, .horizontal, $0, &box, 1)
        }
        let cell = metrics.cellRect(column: 1, row: 1, in: bounds)
        let baseline = metrics.baselineY(1, in: bounds)
        let scale = metrics.scale
        let expected = CGRect(
            x: (cell.minX + box.minX) * scale,
            y: (baseline + box.minY) * scale,
            width: box.width * scale,
            height: box.height * scale
        )
        check(
            "decoration: a box glyph draws its face's outline, not a hand-drawn shape",
            expected.insetBy(dx: -2, dy: -2).contains(ink)
        )
    }

    private static func oneCellFrame(attributes: CellAttributes) -> TerminalFrame {
        TerminalFrame(
            columns: 1,
            rows: 1,
            screenRows: [TerminalRow(cells: [TerminalCell(text: "x", attributes: attributes)])]
        )
    }
}
