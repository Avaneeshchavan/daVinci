import CoreGraphics
import CoreText
import Foundation

/// Decoration geometry taken from the face itself. CoreText reports the
/// underline position and thickness; the OS/2 table reports the strikeout.
/// The renderer draws both from these numbers, so a face's own design decides
/// where its lines sit instead of a fraction of the cell.
enum FontDecorationMetrics {
    /// A line measured from the baseline, in points. `top` is the distance
    /// from the baseline to the top of the line, positive up.
    struct Line {
        var top: CGFloat
        var thickness: CGFloat
    }

    static func underline(of font: CTFont) -> Line {
        Line(
            top: CTFontGetUnderlinePosition(font),
            thickness: CTFontGetUnderlineThickness(font)
        )
    }

    static func strikethrough(of font: CTFont) -> Line {
        let size = CTFontGetSize(font)
        if let units = unitsPerEm(font), units > 0,
           let os2 = table(font, tag: 0x4F53_2F32), os2.count >= 30 {
            let thickness = CGFloat(bigEndian16(os2, 26)) / CGFloat(units) * size
            let top = CGFloat(bigEndian16(os2, 28)) / CGFloat(units) * size
            if thickness > 0 {
                return Line(top: top, thickness: thickness)
            }
        }
        // A face without an OS/2 strikeout metric: put the line through the
        // x-height with the underline's weight, which is the same relation
        // most faces use.
        return Line(
            top: CTFontGetXHeight(font) / 2,
            thickness: CTFontGetUnderlineThickness(font)
        )
    }

    private static func unitsPerEm(_ font: CTFont) -> UInt16? {
        guard let head = table(font, tag: 0x6865_6164), head.count >= 20 else { return nil }
        return bigEndian16(head, 18)
    }

    private static func table(_ font: CTFont, tag: UInt32) -> Data? {
        CTFontCopyTable(font, CTFontTableTag(tag), []) as Data?
    }

    private static func bigEndian16(_ data: Data, _ offset: Int) -> UInt16 {
        data.withUnsafeBytes {
            $0.loadUnaligned(fromByteOffset: offset, as: UInt16.self).bigEndian
        }
    }
}
