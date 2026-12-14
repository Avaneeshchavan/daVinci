import AppKit
import CoreText
import Foundation

/// One face of a family, described only by what its font publishes.
public struct TerminalFontFace: Hashable, Sendable {
    public let postScriptName: String
    /// The face's own style name, such as "Bold Italic".
    public let styleName: String
    /// The face's weight on the 1–1000 scale fonts publish.
    public let weight: Double
    public let italic: Bool
    /// The range of the face's OpenType `wght` axis, for a variable face.
    public let weightAxis: ClosedRange<Double>?

    public init(
        postScriptName: String,
        styleName: String,
        weight: Double,
        italic: Bool,
        weightAxis: ClosedRange<Double>?
    ) {
        self.postScriptName = postScriptName
        self.styleName = styleName
        self.weight = weight
        self.italic = italic
        self.weightAxis = weightAxis
    }
}

/// The faces of a family and the weights they offer, read from the fonts.
/// No family, face or suffix is named: a face's weight is its `wght` axis
/// value when it is variable, else its OS/2 `usWeightClass`.
public enum TerminalFontFaces {
    /// The fixed-pitch faces of `family`. The empty family is the system
    /// monospaced family.
    public static func faces(family: String) -> [TerminalFontFace] {
        let name = family.isEmpty ? systemFamily : family
        let query = CTFontDescriptorCreateWithAttributes(
            [kCTFontFamilyNameAttribute: name] as CFDictionary
        )
        let descriptors = CTFontDescriptorCreateMatchingFontDescriptors(query, nil)
            as? [CTFontDescriptor] ?? []
        var seen = Set<String>()
        return descriptors.compactMap { descriptor -> TerminalFontFace? in
            let font = CTFontCreateWithFontDescriptor(descriptor, referenceSize, nil)
            guard CTFontGetSymbolicTraits(font).contains(.traitMonoSpace),
                  (CTFontCopyFamilyName(font) as String) == name
            else { return nil }
            let face = describe(font)
            return seen.insert(face.postScriptName).inserted ? face : nil
        }
        .sorted { lhs, rhs in
            if lhs.italic != rhs.italic { return !lhs.italic }
            if lhs.weight != rhs.weight { return lhs.weight < rhs.weight }
            return lhs.postScriptName < rhs.postScriptName
        }
    }

    public static func describe(_ font: CTFont) -> TerminalFontFace {
        TerminalFontFace(
            postScriptName: CTFontCopyPostScriptName(font) as String,
            styleName: CTFontCopyName(font, kCTFontStyleNameKey) as String? ?? "",
            weight: weight(of: font),
            italic: CTFontGetSymbolicTraits(font).contains(.traitItalic),
            weightAxis: weightAxis(of: font)
        )
    }

    /// The weight `font` draws at: its `wght` variation when it has one,
    /// else the weight class its OS/2 table publishes, else CoreText's
    /// normalized weight trait read on AppKit's named scale.
    public static func weight(of font: CTFont) -> Double {
        if let variation = CTFontCopyVariation(font) as? [NSNumber: NSNumber],
           let value = variation[NSNumber(value: weightAxisTag)] {
            return value.doubleValue
        }
        if weightAxis(of: font) != nil,
           let axes = CTFontCopyVariationAxes(font) as? [[String: Any]],
           let axis = axes.first(where: isWeightAxis),
           let value = axis[kCTFontVariationAxisDefaultValueKey as String] as? NSNumber {
            return value.doubleValue
        }
        if let table = CTFontCopyTable(font, CTFontTableTag(kCTFontTableOS2), []) as Data?,
           table.count >= 6 {
            let weightClass = Int(table[table.startIndex + 4]) << 8 | Int(table[table.startIndex + 5])
            if (1...1000).contains(weightClass) { return Double(weightClass) }
        }
        let traits = CTFontCopyTraits(font) as NSDictionary
        let normalized = (traits[kCTFontWeightTrait] as? NSNumber)?.doubleValue ?? 0
        return weight(normalized: normalized)
    }

    /// The range of `font`'s weight axis, when it is variable.
    public static func weightAxis(of font: CTFont) -> ClosedRange<Double>? {
        guard let axes = CTFontCopyVariationAxes(font) as? [[String: Any]],
              let axis = axes.first(where: isWeightAxis),
              let low = (axis[kCTFontVariationAxisMinimumValueKey as String] as? NSNumber)?.doubleValue,
              let high = (axis[kCTFontVariationAxisMaximumValueKey as String] as? NSNumber)?.doubleValue,
              low < high
        else { return nil }
        return low...high
    }

    /// The weights a family offers in one slant: every face's own weight,
    /// and for a variable face also each hundred along its axis, the stops
    /// CSS names. Sorted and rounded to whole units for display.
    public static func weights(in faces: [TerminalFontFace], italic: Bool) -> [Int] {
        let slant = faces.filter { $0.italic == italic }
        var values = Set(slant.map { Int($0.weight.rounded()) })
        for axis in slant.compactMap(\.weightAxis) {
            values.insert(Int(axis.lowerBound.rounded()))
            values.insert(Int(axis.upperBound.rounded()))
            var stop = (axis.lowerBound / 100).rounded(.up) * 100
            while stop <= axis.upperBound {
                values.insert(Int(stop))
                stop += 100
            }
        }
        return values.sorted()
    }

    /// The face CSS font matching picks for `desired` among `faces` of one
    /// slant (CSS Fonts 4, font-weight matching).
    public static func match(_ desired: Double, in faces: [TerminalFontFace]) -> TerminalFontFace? {
        guard !faces.isEmpty else { return nil }
        if let exact = faces.first(where: { $0.weight == desired }) { return exact }
        let lighter = faces.filter { $0.weight < desired }.sorted { $0.weight > $1.weight }
        let heavier = faces.filter { $0.weight > desired }.sorted { $0.weight < $1.weight }
        if desired >= 400 && desired <= 500 {
            let upToFiveHundred = heavier.filter { $0.weight <= 500 }
            let beyond = heavier.filter { $0.weight > 500 }
            return (upToFiveHundred + lighter + beyond).first
        }
        return (desired < 400 ? lighter + heavier : heavier + lighter).first
    }

    /// The weight CSS calls normal.
    public static let normalWeight: Double = 400

    /// The weight CSS gives bold text over `weight` (CSS Fonts 4, "bolder").
    public static func bolder(_ weight: Double) -> Double {
        switch weight {
        case ..<350: return 400
        case ..<550: return 700
        case ..<900: return 900
        default: return weight
        }
    }

    /// The family name the system monospaced face reports.
    public static var systemFamily: String {
        let font = TerminalFont.systemMonospaced(size: referenceSize)
        return CTFontCopyFamilyName(font) as String
    }

    /// The OpenType tag of the weight axis, `wght`.
    static let weightAxisTag: UInt32 = "wght".utf8.reduce(0) { $0 << 8 | UInt32($1) }

    private static func isWeightAxis(_ axis: [String: Any]) -> Bool {
        (axis[kCTFontVariationAxisIdentifierKey as String] as? NSNumber)?.uint32Value == weightAxisTag
    }

    /// AppKit's named weights and the 1–1000 values they name. Only a face
    /// with neither a weight axis nor an OS/2 table reaches this.
    private static func weight(normalized: Double) -> Double {
        let named: [(css: Double, weight: NSFont.Weight)] = [
            (100, .ultraLight), (200, .thin), (300, .light), (400, .regular), (500, .medium),
            (600, .semibold), (700, .bold), (800, .heavy), (900, .black),
        ]
        return named.min {
            abs(Double($0.weight.rawValue) - normalized) < abs(Double($1.weight.rawValue) - normalized)
        }?.css ?? 400
    }

    private static let referenceSize: CGFloat = 12
}
