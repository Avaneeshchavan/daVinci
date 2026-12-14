import CoreGraphics
import Foundation

/// The renderer places each glyph in the cells the engine gave it. A narrow
/// letter the engine widened to two cells proves no width is re-derived from
/// the character itself.
@MainActor
enum CellWidthChecks {
    static func run(_ check: (String, Bool) -> Void) {
        let renderer = CoreTextTerminalRenderer(font: TerminalFont(family: "Menlo", size: 13))
        let frame = TerminalFrame(
            columns: 4,
            rows: 1,
            screenRows: [
                TerminalRow(cells: [
                    TerminalCell(text: "A", width: 2),
                    .continuation,
                    TerminalCell(text: "B"),
                    TerminalCell(text: " "),
                ]),
            ]
        )
        let plan = renderer.plan(frame, in: bounds(renderer, columns: 4), showCursor: false)
        check(
            "cell width: a run keeps each engine cell and its width",
            plan.runs.first?.cells == [
                TerminalRunCell(text: "A", width: 2),
                TerminalRunCell(text: "B", width: 1),
            ]
        )
        guard let ink = inkColumns(renderer, frame: frame) else {
            check("cell width: the render has a context", false)
            return
        }
        let cell = Int((renderer.metrics.cellWidth * 2).rounded())
        // A is narrow, so the second cell it owns is empty, and B starts at
        // the third cell, where the engine put it.
        check("cell width: the widened cell's second half stays empty", !ink[cell + 1..<2 * cell - 1].contains(true))
        check("cell width: the next glyph draws in its engine cell", ink[2 * cell..<3 * cell].contains(true))
    }

    private static func bounds(_ renderer: CoreTextTerminalRenderer, columns: Int) -> CGRect {
        CGRect(
            x: 0,
            y: 0,
            width: CGFloat(columns) * renderer.metrics.cellWidth,
            height: renderer.metrics.cellHeight
        )
    }

    /// Whether each device-pixel column holds any ink.
    private static func inkColumns(_ renderer: CoreTextTerminalRenderer, frame: TerminalFrame) -> [Bool]? {
        let bounds = bounds(renderer, columns: frame.columns)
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
        let background = Array(pixels[(width - 1) * 4..<width * 4])
        var columns = [Bool](repeating: false, count: width)
        for row in 0..<height {
            for x in 0..<width {
                let offset = (row * width + x) * 4
                if (0..<3).contains(where: { abs(Int(pixels[offset + $0]) - Int(background[$0])) > 24 }) {
                    columns[x] = true
                }
            }
        }
        return columns
    }
}
