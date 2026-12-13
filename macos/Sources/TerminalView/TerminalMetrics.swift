import AppKit
import CoreGraphics
import CoreText
import Foundation

public enum FontRole: String, Codable, Sendable {
    case regular
    case bold
    case italic
    case boldItalic = "bold-italic"
}

/// The four faces the reference renderer needs. An empty family selects the
/// system monospaced face (SF Mono); the app's default is Menlo, and fixtures
/// name a family to stay stable.
public struct TerminalFont: @unchecked Sendable {
    public let regular: CTFont
    public let bold: CTFont
    public let italic: CTFont
    public let boldItalic: CTFont
    public let weight: TerminalFontWeight
    /// The face the family supplies for regular text, when one was chosen.
    /// Empty means the weight setting picks the face.
    public let face: String
    /// `terminal.font.lineHeight`: a percentage of the face's own line added
    /// below and above the glyph. Zero keeps the measured line.
    public let lineHeightPercent: CGFloat

    public init(
        family: String = "",
        size: CGFloat = TerminalFont.defaultSize,
        weight: TerminalFontWeight = .regular,
        face: String = "",
        lineHeightPercent: CGFloat = TerminalLineHeight.defaultPercent,
        fallbackDescriptors: [CTFontDescriptor]? = nil
    ) {
        self.weight = weight
        self.face = face
        self.lineHeightPercent = TerminalLineHeight.clamped(lineHeightPercent)
        let fallbacks = fallbackDescriptors ?? TerminalFallbackFonts.descriptors()
        // A missing or proportional family would spread glyphs across cells
        // sized for its widest letter, so anything else uses the system face.
        let base = family.isEmpty || family == TerminalFont.systemFamilyName
            ? nil
            : TerminalFont.monospaced(family: family, size: size)
        let faces: (regular: CTFont, bold: CTFont, italic: CTFont, boldItalic: CTFont)
        if let base {
            let chosen = face.isEmpty
                ? nil
                : TerminalFont.memberFace(family: family, face: face, size: size)
            let regular = chosen
                ?? TerminalFont.weightedFace(family: family, size: size, suffix: weight.faceSuffix)
                ?? base
            let bold = TerminalFont.weightedFace(family: family, size: size, suffix: "Bold")
                ?? TerminalFont.styled(regular, .traitBold)
                ?? regular
            let italic = TerminalFont.styled(regular, .traitItalic) ?? regular
            faces = (
                regular,
                bold,
                italic,
                TerminalFont.styled(bold, .traitItalic) ?? bold
            )
        } else {
            faces = (
                TerminalFont.system(size: size, weight: weight, bold: false, italic: false),
                TerminalFont.system(size: size, weight: weight, bold: true, italic: false),
                TerminalFont.system(size: size, weight: weight, bold: false, italic: true),
                TerminalFont.system(size: size, weight: weight, bold: true, italic: true)
            )
        }
        // The cascade only adds faces behind the primary one, so the grid
        // stays measured from the primary face alone.
        self.regular = TerminalFont.cascaded(faces.regular, size: size, fallbacks: fallbacks)
        self.bold = TerminalFont.cascaded(faces.bold, size: size, fallbacks: fallbacks)
        self.italic = TerminalFont.cascaded(faces.italic, size: size, fallbacks: fallbacks)
        self.boldItalic = TerminalFont.cascaded(faces.boldItalic, size: size, fallbacks: fallbacks)
    }

    /// Adds the installed covering faces behind the primary face. The copy
    /// keeps every other attribute, so metrics and styling do not move.
    private static func cascaded(
        _ font: CTFont,
        size: CGFloat,
        fallbacks: [CTFontDescriptor]
    ) -> CTFont {
        guard !fallbacks.isEmpty else { return font }
        let descriptor = CTFontDescriptorCreateWithAttributes(
            [kCTFontCascadeListAttribute: fallbacks] as CFDictionary
        )
        return CTFontCreateCopyWithAttributes(font, size, nil, descriptor)
    }

    /// The CSS-style numeric weight of the regular face: 400 for a regular
    /// face, 700 for a bold one. It reads the font's own weight trait, so a
    /// named face reports its real weight rather than a label.
    public var cssWeight: Int {
        TerminalFont.cssWeight(of: regular)
    }

    public static func cssWeight(of font: CTFont) -> Int {
        let descriptor = CTFontCopyFontDescriptor(font)
        let traits = CTFontDescriptorCopyAttribute(descriptor, kCTFontTraitsAttribute)
            as? [String: Any]
        let normalized = (traits?[kCTFontWeightTrait as String] as? NSNumber)?.doubleValue ?? 0
        let scale: [(weight: Int, value: Double)] = [
            (100, -0.80), (200, -0.60), (300, -0.40), (400, 0.00),
            (500, 0.23), (600, 0.30), (700, 0.40), (800, 0.56), (900, 0.62),
        ]
        return scale.min {
            abs($0.value - normalized) < abs($1.value - normalized)
        }?.weight ?? 400
    }

    /// A named face of the family, by PostScript name or the face label the
    /// font panel shows. Only a monospaced face of the same family is accepted,
    /// so a stale setting can never stretch the grid.
    static func memberFace(family: String, face: String, size: CGFloat) -> CTFont? {
        if let members = NSFontManager.shared.availableMembers(ofFontFamily: family) {
            for member in members where member.count >= 2 {
                let postScript = member[0] as? String
                let label = member[1] as? String
                guard postScript == face || label == face, let postScript else { continue }
                if let font = NSFont(name: postScript, size: size) {
                    let typed = font as CTFont
                    if isMonospaced(typed, family: family) { return typed }
                }
            }
        }
        let direct = CTFontCreateWithName(face as CFString, size, nil)
        return isMonospaced(direct, family: family) ? direct : nil
    }

    /// Resolves a family by name, then by PostScript name, and accepts it only
    /// when the face is monospaced.
    static func monospaced(family: String, size: CGFloat) -> CTFont? {
        let descriptor = CTFontDescriptorCreateWithAttributes(
            [kCTFontFamilyNameAttribute: family] as CFDictionary
        )
        let candidates = [
            CTFontCreateWithFontDescriptor(descriptor, size, nil),
            CTFontCreateWithName(family as CFString, size, nil),
            CTFontCreateWithName("\(family)-Regular" as CFString, size, nil),
        ]
        return candidates.first { isMonospaced($0, family: family) }
    }

    /// A named face of the same monospaced family, such as "Menlo-Bold" or
    /// "Menlo-Light". Returns nil when the family has no such face.
    static func weightedFace(family: String, size: CGFloat, suffix: String) -> CTFont? {
        [
            CTFontCreateWithName("\(family)-\(suffix)" as CFString, size, nil),
            CTFontCreateWithName("\(family) \(suffix)" as CFString, size, nil),
        ].first { isMonospaced($0, family: family) }
    }

    private static func isMonospaced(_ font: CTFont, family: String) -> Bool {
        let actualFamily = CTFontCopyFamilyName(font) as String
        let actualName = CTFontCopyPostScriptName(font) as String
        let named = actualFamily.caseInsensitiveCompare(family) == .orderedSame
            || actualName.caseInsensitiveCompare(family) == .orderedSame
            || actualName.caseInsensitiveCompare("\(family)-Regular") == .orderedSame
        return named && CTFontGetSymbolicTraits(font).contains(.traitMonoSpace)
    }

    private static func styled(_ font: CTFont, _ traits: CTFontSymbolicTraits) -> CTFont? {
        CTFontCreateCopyWithSymbolicTraits(font, 0, nil, traits, traits)
    }

    public func face(_ role: FontRole) -> CTFont {
        switch role {
        case .regular: return regular
        case .bold: return bold
        case .italic: return italic
        case .boldItalic: return boldItalic
        }
    }

    public static func role(bold: Bool, italic: Bool) -> FontRole {
        switch (bold, italic) {
        case (false, false): return .regular
        case (true, false): return .bold
        case (false, true): return .italic
        case (true, true): return .boldItalic
        }
    }
}

/// Measured cell geometry. All points are in a y-up coordinate space, so row 0
/// is the top row when its origin is computed from `bounds.maxY`.
public struct TerminalMetrics: Equatable, Sendable {
    public var cellWidth: CGFloat
    public var cellHeight: CGFloat
    public var ascent: CGFloat
    public var descent: CGFloat
    public var leading: CGFloat
    /// Backing pixels per point. Baselines and cell edges snap to this grid.
    public var scale: CGFloat

    public init(font: TerminalFont, displayScale: CGFloat = 2) {
        let face = font.regular
        let scale = max(1, displayScale)
        self.scale = scale
        var glyphs = [CGGlyph](repeating: 0, count: 1)
        var characters = [UniChar](repeating: 0, count: 1)
        characters[0] = Array("0".utf16)[0]
        _ = CTFontGetGlyphsForCharacters(face, &characters, &glyphs, 1)
        var advance = CGSize.zero
        _ = CTFontGetAdvancesForGlyphs(face, .horizontal, &glyphs, &advance, 1)
        // A monospaced face reports the same advance for every glyph. Round it
        // to a whole device pixel so cell edges land on the backing grid; the
        // glyph can overhang by up to half a pixel, which is invisible. The
        // floor keeps an unexpected fallback from producing zero cells.
        self.cellWidth = max(1 / scale, (advance.width * scale).rounded() / scale)
        self.ascent = CTFontGetAscent(face)
        self.descent = CTFontGetDescent(face)
        // Line height is the face's own: ascent + descent + leading, with
        // nothing added. The height rounds to the nearest device pixel, so
        // 12 pt Menlo is a 14 pt cell; the glyph line is centred inside it.
        self.leading = CTFontGetLeading(face)
        let line = ascent + descent + leading
        let adjusted = line * (1 + font.lineHeightPercent / 100)
        self.cellHeight = max(1 / scale, (adjusted * scale).rounded() / scale)
    }

    public func rowMinY(_ row: Int, in bounds: CGRect) -> CGFloat {
        bounds.maxY - CGFloat(row + 1) * cellHeight
    }

    public func cellRect(column: Int, row: Int, width: Int = 1, in bounds: CGRect) -> CGRect {
        CGRect(
            x: bounds.minX + CGFloat(column) * cellWidth,
            y: rowMinY(row, in: bounds),
            width: CGFloat(width) * cellWidth,
            height: cellHeight
        )
    }

    /// CoreText draws from a baseline. Centre the face's ascent/descent inside
    /// the measured cell, then snap to the backing grid: a baseline between
    /// device pixels makes CoreText rasterize every glyph at a fractional
    /// offset, which blurs and fattens the stems.
    public func baselineY(_ row: Int, in bounds: CGRect) -> CGFloat {
        let top = rowMinY(row, in: bounds) + cellHeight
        let line = ascent + descent
        let gap = max(0, cellHeight - line) / 2
        let baseline = top - gap - ascent
        return (baseline * scale).rounded() / scale
    }
}
