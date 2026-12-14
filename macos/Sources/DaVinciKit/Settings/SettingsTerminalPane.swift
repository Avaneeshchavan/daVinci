import AppKit
import Combine
import CoreText
import SwiftUI
import TerminalView

/// Terminal: the face, style, size, weight and line height with a live
/// preview, the colours, the cursor and the behaviour settings. Every row
/// reads and writes a config key the terminal applies live.
struct TerminalPane: View {
    @ObservedObject var model: SettingsModel
    var query = ""

    @Environment(\.settingsSurface) private var surface
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var installedFamilies: [String] = []

    private var filter: SettingsSearchFilter {
        SettingsSearchFilter(query: query, pane: .terminal)
    }

    private var showsFamily: Bool { filter.shows(.fontFamily) }
    private var showsStyle: Bool { filter.shows(.fontStyle) }
    private var showsSize: Bool { filter.shows(.fontSize) }
    private var showsLineHeight: Bool { filter.shows(.fontLineHeight) }
    private var showsTypography: Bool {
        showsFamily || showsStyle || showsSize || showsLineHeight
    }
    private var showsColor: Bool { filter.shows(.cursorColor) }
    private var showsContrast: Bool { filter.shows(.minimumContrast) }
    private var showsP3: Bool { filter.shows(.displayP3) }
    private var showsColors: Bool { showsColor || showsContrast || showsP3 }
    private var showsCursorStyle: Bool { filter.shows(.cursorStyle) }
    private var showsBlink: Bool { filter.shows(.cursorBlink) }
    private var showsForce: Bool { filter.shows(.cursorForceStyle) }
    private var showsCursor: Bool { showsCursorStyle || showsBlink || showsForce }
    private var showsPointer: Bool { filter.shows(.hidePointerWhileTyping) }
    private var showsCopy: Bool { filter.shows(.copyOnSelect) }
    private var showsHistory: Bool { filter.shows(.saveHistory) }
    private var showsBehaviour: Bool { showsPointer || showsCopy || showsHistory }

    var body: some View {
        SettingsForm(model: model) {
            if showsTypography {
                SettingsSection("Typography") {
                    if showsFamily {
                        SettingsControlRow(title: "Terminal font") {
                            Picker("Terminal font", selection: familyBinding) {
                                ForEach(fontChoices) { choice in
                                    if choice.isExtra {
                                        Divider()
                                    }
                                    Text(choice.name).tag(choice.family)
                                }
                            }
                            .labelsHidden()
                            .fixedSize()
                        }
                    }
                    if showsStyle || showsSize || showsLineHeight {
                        terminalColumns
                            .settingsRowChrome()
                    }
                    TerminalPreview(
                        family: model.fontFamily,
                        style: model.fontStyle,
                        size: model.fontSize,
                        weight: model.fontWeight,
                        lineHeight: model.fontLineHeight
                    )
                    .settingsRowChrome()
                }
            }

            if showsColors {
                SettingsSection("Colors") {
                    if showsContrast {
                        SettingsToggle(
                            model: model,
                            flag: .minimumContrast,
                            title: "Improve text contrast",
                            detail: "Lift unreadable text toward legibility against its own cell."
                        )
                    }
                    if showsP3 {
                        SettingsToggle(
                            model: model,
                            flag: .displayP3,
                            title: "Use Display P3 colour space",
                            detail: "Read theme and program colours as wide-gamut Display P3."
                        )
                    }
                    if showsColor {
                        SettingsControlRow(title: "Cursor colour") {
                            Picker("Cursor colour", selection: cursorColorBinding) {
                                Text("Text").tag(CursorColorMode.text)
                                Text("Accent").tag(CursorColorMode.accent)
                            }
                            .labelsHidden()
                            .fixedSize()
                        }
                    }
                }
            }

            if showsCursor {
                SettingsSection("Cursor") {
                    CursorPreview(
                        family: model.fontFamily,
                        fontStyle: model.fontStyle,
                        size: model.fontSize,
                        weight: model.fontWeight,
                        lineHeight: model.fontLineHeight,
                        cursorColor: model.cursorColor,
                        style: model.cursorStyle,
                        speed: model.cursorBlinkSpeed
                    )
                    if showsCursorStyle {
                        SettingsControlRow(title: "Cursor style") {
                            Picker("Cursor style", selection: cursorStyleBinding) {
                                ForEach(TerminalCursorStyle.allCases, id: \.self) { style in
                                    Text(style.title).tag(style)
                                }
                            }
                            .labelsHidden()
                            .fixedSize()
                        }
                    }
                    if showsBlink {
                        SettingsControlRow(title: "Blink speed") {
                            Picker("Blink speed", selection: blinkSpeedBinding) {
                                ForEach(TerminalCursorBlinkSpeed.allCases, id: \.self) { speed in
                                    Text(speed.title).tag(speed)
                                }
                            }
                            .labelsHidden()
                            .fixedSize()
                        }
                    }
                    if showsForce {
                        SettingsToggle(
                            model: model,
                            flag: .forceCursorStyle,
                            title: "Force style",
                            detail: "Ignore a program's request to change the cursor shape."
                        )
                    }
                }
            }

            if showsBehaviour {
                SettingsSection("Behaviour") {
                    if showsPointer {
                        SettingsToggle(
                            model: model,
                            flag: .hideMouseWhileTyping,
                            title: "Hide pointer while typing",
                            detail: "Move the mouse to show it again."
                        )
                    }
                    if showsCopy {
                        SettingsToggle(
                            model: model,
                            flag: .copyOnSelect,
                            title: "Copy on selection",
                            detail: "Put selected text on the clipboard when you release the mouse."
                        )
                    }
                    if showsHistory {
                        SettingsToggleRow(
                            isOn: Binding(
                                get: { model.historySave },
                                set: { model.historySave = $0; model.commitHistorySave() }
                            ),
                            title: "Save terminal history",
                            detail: "Restores screen and scrollback after relaunch."
                        )
                    }
                } footer: {
                    if showsHistory {
                        SettingsFooterNote(
                            "History can hold anything printed on screen. Private windows never save."
                        )
                    }
                }
            }

            if filter.filtersControls,
               !showsTypography, !showsColors, !showsCursor, !showsBehaviour {
                SettingsNoMatches(query: query)
            }
        }
        .task {
            installedFamilies = await MonospacedFamilies.load()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task {
                installedFamilies = await MonospacedFamilies.refreshIfNeeded()
            }
        }
    }

    /// The four typography columns: a 13 pt secondary label above a native
    /// control, each column on one shared centre line and separated by a
    /// hairline divider. Font style is the borderless pop-up on a filled box;
    /// each value sits in one filled field with a small stepper inside and its
    /// unit outside.
    private var terminalColumns: some View {
        HStack(alignment: .top, spacing: DesignTokens.SettingsTerminal.columnGap) {
            if showsStyle {
                column("Font style", width: DesignTokens.SettingsTerminal.styleWidth) {
                    TerminalStylePopUp(
                        titles: [weightTitle] + faces.map(\.label),
                        values: [""] + faces.map(\.label),
                        selection: styleBinding
                    )
                    .padding(.leading, DesignTokens.SettingsTerminal.stylePopUpInset)
                    .padding(.trailing, DesignTokens.SettingsTerminal.stylePopUpTrailingInset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(
                            cornerRadius: DesignTokens.Radius.control,
                            style: .continuous
                        )
                        .fill(surface.field)
                    )
                    .overlay {
                        if contrast == .increased {
                            RoundedRectangle(
                                cornerRadius: DesignTokens.Radius.control,
                                style: .continuous
                            )
                            .strokeBorder(
                                Color(nsColor: .separatorColor),
                                lineWidth: DesignTokens.SettingsTerminal.fieldBorderWidth
                            )
                        }
                    }
                }
            }
            if showsStyle && (showsSize || showsLineHeight) {
                columnDivider
            }
            if showsSize {
                column("Font size", width: DesignTokens.SettingsTerminal.sizeWidth) {
                    TerminalStylePopUp(
                        titles: sizeChoices.map { "\($0) pt" },
                        values: sizeChoices.map(String.init),
                        selection: sizePopupBinding
                    )
                    .padding(.leading, DesignTokens.SettingsTerminal.stylePopUpInset)
                    .padding(.trailing, DesignTokens.SettingsTerminal.stylePopUpTrailingInset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(
                            cornerRadius: DesignTokens.Radius.control,
                            style: .continuous
                        )
                        .fill(surface.field)
                    )
                    .overlay {
                        if contrast == .increased {
                            RoundedRectangle(
                                cornerRadius: DesignTokens.Radius.control,
                                style: .continuous
                            )
                            .strokeBorder(
                                Color(nsColor: .separatorColor),
                                lineWidth: DesignTokens.SettingsTerminal.fieldBorderWidth
                            )
                        }
                    }
                }
            }
            if showsSize {
                columnDivider
            }
            column("Weight", width: DesignTokens.SettingsTerminal.weightWidth) {
                TerminalValueField(
                    glyph: "line.3.horizontal",
                    dimmed: true,
                    glyphGap: DesignTokens.SettingsTerminal.fieldGlyphGapCompact
                ) {
                    Text("\(currentWeight)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(
                    width: DesignTokens.SettingsTerminal.valueFieldWidth,
                    height: DesignTokens.SettingsTerminal.controlHeight
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Weight \(currentWeight)")
            }
            if showsLineHeight {
                columnDivider
            }
            if showsLineHeight {
                column("Line height", width: DesignTokens.SettingsTerminal.lineHeightWidth) {
                    TerminalStylePopUp(
                        titles: lineHeightChoices.map { "\($0)%" },
                        values: lineHeightChoices.map(String.init),
                        selection: lineHeightPopupBinding
                    )
                    .padding(.leading, DesignTokens.SettingsTerminal.stylePopUpInset)
                    .padding(.trailing, DesignTokens.SettingsTerminal.stylePopUpTrailingInset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(
                            cornerRadius: DesignTokens.Radius.control,
                            style: .continuous
                        )
                        .fill(surface.field)
                    )
                    .overlay {
                        if contrast == .increased {
                            RoundedRectangle(
                                cornerRadius: DesignTokens.Radius.control,
                                style: .continuous
                            )
                            .strokeBorder(
                                Color(nsColor: .separatorColor),
                                lineWidth: DesignTokens.SettingsTerminal.fieldBorderWidth
                            )
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var columnDivider: some View {
        Divider()
            .frame(maxHeight: .infinity)
    }

    private func column<Content: View>(
        _ title: String,
        width: CGFloat,
        @ViewBuilder control: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.SettingsTerminal.columnLabelGap) {
            Text(title)
                .font(.body)
                .foregroundStyle(.secondary)
            control()
                .frame(height: DesignTokens.SettingsTerminal.controlHeight)
        }
        .frame(width: width, alignment: .leading)
    }

    private var fontChoices: [TerminalFontChoice] {
        TerminalFontCatalog.choices(
            installed: installedFamilies,
            current: model.fontFamily
        )
    }

    private var weightTitle: String {
        model.fontWeight.title
    }

    private var currentWeight: Int {
        TerminalFaceCatalog.weight(
            family: model.fontFamily,
            style: model.fontStyle,
            size: model.fontSize,
            weight: model.fontWeight
        )
    }

    /// The faces of the current family, so the style pop-up can pick one. A
    /// family with no reported members leaves the weight setting in charge.
    private var faces: [TerminalFace] {
        TerminalFaceCatalog.faces(family: model.fontFamily)
    }

    /// Choosing a family clears a named face that belonged to the old family
    /// and commits both keys, so the terminal applies them live.
    private var familyBinding: Binding<String> {
        Binding(
            get: { model.fontFamily },
            set: { family in
                guard family != model.fontFamily else { return }
                model.fontFamily = family
                model.fontStyle = ""
                model.commitFontFamily()
                model.commitFontStyle()
            }
        )
    }

    private var styleBinding: Binding<String> {
        Binding(
            get: { model.fontStyle },
            set: { model.fontStyle = $0; model.commitFontStyle() }
        )
    }

    private var cursorColorBinding: Binding<CursorColorMode> {
        Binding(get: { model.cursorColor }, set: { model.cursorColor = $0; model.commitCursorColor() })
    }

    private var cursorStyleBinding: Binding<TerminalCursorStyle> {
        Binding(
            get: { model.cursorStyle },
            set: { model.cursorStyle = $0; model.commitCursorStyle() }
        )
    }

    private var blinkSpeedBinding: Binding<TerminalCursorBlinkSpeed> {
        Binding(
            get: { model.cursorBlinkSpeed },
            set: { model.cursorBlinkSpeed = $0; model.commitCursorBlinkSpeed() }
        )
    }

    private var sizeBinding: Binding<Double> {
        Binding(get: { model.fontSize }, set: { model.fontSize = $0; model.commitFontSize() })
    }

    private var sizeChoices: [Int] { Array(9...32) }

    private var sizePopupBinding: Binding<String> {
        Binding(
            get: { String(Int(model.fontSize.rounded())) },
            set: { if let value = Double($0) { model.fontSize = value; model.commitFontSize() } }
        )
    }

    private var lineHeightChoices: [Int] {
        let low = Int(TerminalLineHeight.minimumPercent.rounded())
        let high = Int(TerminalLineHeight.maximumPercent.rounded())
        return Array(stride(from: low, through: high, by: 5))
    }

    private var lineHeightPopupBinding: Binding<String> {
        Binding(
            get: { String(Int(model.fontLineHeight.rounded())) },
            set: { if let value = Double($0) { model.fontLineHeight = value; model.commitFontLineHeight() } }
        )
    }

    private var lineHeightBinding: Binding<Double> {
        Binding(
            get: { model.fontLineHeight },
            set: { model.fontLineHeight = $0; model.commitFontLineHeight() }
        )
    }
}

/// A named face of one family.
struct TerminalFace: Identifiable, Hashable {
    let label: String
    let postScript: String

    var id: String { postScript }
}

/// The fixed-pitch faces of one family, from the system font manager.
@MainActor
enum TerminalFaceCatalog {
    static func faces(family: String) -> [TerminalFace] {
        guard !family.isEmpty,
              let members = NSFontManager.shared.availableMembers(ofFontFamily: family)
        else { return [] }
        return members.compactMap { member in
            guard member.count >= 2,
                  let postScript = member[0] as? String,
                  let label = member[1] as? String,
                  let font = NSFont(name: postScript, size: DesignTokens.Font.monoSize),
                  font.isFixedPitch
            else { return nil }
            return TerminalFace(label: label, postScript: postScript)
        }
    }

    /// The numeric weight of the face the terminal currently draws with. It
    /// reads the face's own trait, so the field reflects it rather than a label.
    static func weight(family: String, style: String, size: Double, weight: TerminalFontWeight) -> Int {
        TerminalFont(
            family: family,
            size: CGFloat(size),
            weight: weight,
            face: style
        ).cssWeight
    }
}

/// One font choice. The empty family is the system monospaced face, which the
/// terminal calls "SF Mono"; every other entry is a named fixed-pitch family.
public struct TerminalFontChoice: Identifiable, Equatable, Sendable {
    public let name: String
    public let family: String
    /// A configured family outside the curated list, offered last so the
    /// setting is never silently replaced.
    public let isExtra: Bool

    public var id: String { family }

    public init(name: String, family: String, isExtra: Bool = false) {
        self.name = name
        self.family = family
        self.isExtra = isExtra
    }
}

/// The font menu's order: fixed-pitch families sorted by name. Six ship with
/// macOS, the system face and the bundled face are always offered, and two
/// more appear only when the user installed them. A family still set in the
/// file but outside the list stays selectable at the bottom.
public enum TerminalFontCatalog {
    public static let system = TerminalFontChoice(name: "SF Mono", family: "")

    /// The eight entries always in the menu: the system face, the bundled
    /// face and the fixed-pitch families macOS ships.
    public static let curated: [TerminalFontChoice] = [
        TerminalFontChoice(name: "Andale Mono", family: "Andale Mono"),
        TerminalFontChoice(name: "Courier", family: "Courier"),
        TerminalFontChoice(name: "Courier New", family: "Courier New"),
        TerminalFontChoice(name: "JetBrains Mono", family: "JetBrains Mono"),
        TerminalFontChoice(name: "Menlo", family: "Menlo"),
        TerminalFontChoice(name: "Monaco", family: "Monaco"),
        TerminalFontChoice(name: "PT Mono", family: "PT Mono"),
        system,
    ]

    /// Families the menu offers only when they are installed.
    public static let optional: [TerminalFontChoice] = [
        TerminalFontChoice(name: "Fira Code", family: "Fira Code"),
        TerminalFontChoice(name: "Source Code Pro", family: "Source Code Pro"),
    ]

    @MainActor
    public static func installedChoices(current: String = "") -> [TerminalFontChoice] {
        choices(installed: MonospacedFamilies.all(), current: current)
    }

    public static func choices(
        installed: [String],
        current: String = ""
    ) -> [TerminalFontChoice] {
        let installedFamilies = Set(installed)
        var choices = curated + optional.filter { installedFamilies.contains($0.family) }
        choices.sort { $0.name < $1.name }
        if !current.isEmpty, !choices.contains(where: { $0.family == current }) {
            choices.append(TerminalFontChoice(name: current, family: current, isExtra: true))
        }
        return choices
    }
}

/// The preview paper uses the effective palette, the configured face, size
/// and line height, and our own three-line sample.
private struct TerminalPreview: View {
    let family: String
    let style: String
    let size: Double
    let weight: TerminalFontWeight
    let lineHeight: Double
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.settingsSurface) private var surface
    @State private var themeRevision = 0

    private var palette: TerminalPalette {
        TerminalThemeSelection.palette(for: colorScheme == .dark ? .dark : .light)
    }

    /// The inset paper follows the Settings surface; only the sample text
    /// takes the terminal palette.
    @ViewBuilder private var paper: some View {
        if colorScheme == .dark {
            surface.card.brightness(-DesignTokens.SettingsTerminal.previewDarkStep)
        } else {
            Color(nsColor: .textBackgroundColor)
        }
    }

    private var font: Font {
        if let face = resolvedName {
            return .custom(face, fixedSize: size)
        }
        return .system(size: size, design: .monospaced)
    }

    private var resolvedName: String? {
        guard !family.isEmpty else { return nil }
        if let match = TerminalFaceCatalog.faces(family: family)
            .first(where: { $0.label == style || $0.postScript == style }) {
            return match.postScript
        }
        return family
    }

    private var lineSpacing: CGFloat {
        max(0, size * DesignTokens.SettingsTerminal.previewLineHeightShare * lineHeight / 100)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.xxs + lineSpacing) {
            Text("~/src/davinci main $ swift build && swift test")
            Text("src/main.swift:4: warning: 'run' is deprecated")
            HStack(spacing: 0) {
                Text("Build complete").bold()
                Text(" in 1.24 s").italic()
            }
        }
        .foregroundStyle(palette.foreground.swiftUIColor)
        .font(font)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(DesignTokens.SettingsTerminal.previewPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(paper)
        .clipShape(
            RoundedRectangle(
                cornerRadius: DesignTokens.SettingsTerminal.previewRadius,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: DesignTokens.SettingsTerminal.previewRadius,
                style: .continuous
            )
            .strokeBorder(
                Color(nsColor: .separatorColor)
                    .opacity(DesignTokens.SettingsTerminal.previewBorderAlpha),
                lineWidth: DesignTokens.SettingsTerminal.previewBorder
            )
        }
        .padding(.vertical, DesignTokens.SettingsTerminal.previewInset)
        .onReceive(NotificationCenter.default.publisher(for: TerminalThemeSelection.didChange)) { _ in
            themeRevision += 1
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Terminal preview")
    }
}

/// The cursor paper: one prompt line on the terminal's own cell grid with the
/// configured face and the chosen cursor shape, blinking at the chosen speed.
/// The palette is the theme selected for this appearance and the fill follows
/// the Cursor colour row, so the preview draws the cursor the pane draws.
/// Reduce Motion keeps it steady.
struct CursorPreview: View {
    let family: String
    let fontStyle: String
    let size: Double
    let weight: TerminalFontWeight
    let lineHeight: Double
    let cursorColor: CursorColorMode
    let style: TerminalCursorStyle
    let speed: TerminalCursorBlinkSpeed
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.settingsSurface) private var surface
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var themeRevision = 0

    /// The prompt sample is sixteen cells including the trailing space, so the
    /// cursor lands in cell sixteen on the same row, as it does after a shell
    /// prompt.
    static let prompt = "~/src/davinci $ "
    static let promptCells = 16

    /// The palette the pane resolves through: the configured theme for this
    /// appearance, not the built-in default.
    static func palette(for colorScheme: ColorScheme) -> TerminalPalette {
        TerminalThemeSelection.palette(for: colorScheme == .dark ? .dark : .light)
    }

    /// The renderer's colour rule: the theme foreground for Text, the theme
    /// cursor for Accent.
    static func resolvedCursorColor(
        _ mode: CursorColorMode,
        in palette: TerminalPalette
    ) -> RGBAColor {
        mode == .accent ? palette.cursor : palette.foreground
    }

    /// The face and cell grid a pane builds from the same settings.
    var font: TerminalFont {
        TerminalFont(
            family: family,
            size: CGFloat(min(72, max(8, size))),
            weight: weight,
            face: fontStyle,
            lineHeightPercent: CGFloat(lineHeight)
        )
    }

    var metrics: TerminalMetrics {
        TerminalMetrics(font: font, displayScale: displayScale)
    }

    @ViewBuilder private var paper: some View {
        if colorScheme == .dark {
            surface.card.brightness(-DesignTokens.SettingsTerminal.previewDarkStep)
        } else {
            Color(nsColor: .textBackgroundColor)
        }
    }

    private var period: TimeInterval {
        reduceMotion ? 0 : DesignTokens.SettingsTerminal.blinkPeriod(speed)
    }

    var body: some View {
        Group {
            if period > 0 {
                TimelineView(.periodic(from: .now, by: period)) { context in
                    line(phase: context.date.timeIntervalSinceReferenceDate)
                }
            } else {
                line(phase: 0)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: TerminalThemeSelection.didChange)) { _ in
            themeRevision += 1
        }
        .padding(DesignTokens.SettingsTerminal.cursorPreviewPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(paper)
        .clipShape(
            RoundedRectangle(
                cornerRadius: DesignTokens.SettingsTerminal.previewRadius,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: DesignTokens.SettingsTerminal.previewRadius,
                style: .continuous
            )
            .strokeBorder(
                Color(nsColor: .separatorColor)
                    .opacity(DesignTokens.SettingsTerminal.previewBorderAlpha),
                lineWidth: DesignTokens.SettingsTerminal.previewBorder
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cursor preview, \(style.title), \(speed.title) blink")
    }

    private func line(phase: TimeInterval) -> some View {
        let visible = period <= 0 || Int(phase / period) % 2 == 0
        let metrics = self.metrics
        let font = self.font
        return Canvas { context, canvasSize in
            draw(
                in: &context,
                size: canvasSize,
                font: font,
                metrics: metrics,
                cursorVisible: visible
            )
        }
        .frame(height: metrics.cellHeight)
    }

    /// Draw one cell-grid line. The context flips to the terminal's y-up space
    /// so the shared geometry, the baseline and CoreText agree with the pane.
    private func draw(
        in context: inout GraphicsContext,
        size: CGSize,
        font: TerminalFont,
        metrics: TerminalMetrics,
        cursorVisible: Bool
    ) {
        guard size.width > 0, size.height > 0 else { return }
        let palette = Self.palette(for: colorScheme)
        let color = Self.resolvedCursorColor(cursorColor, in: palette)
        let bounds = CGRect(origin: .zero, size: size)
        let cell = metrics.cellRect(column: Self.promptCells, row: 0, in: bounds)
        let rect = TerminalCursorGeometry.rect(for: style.shape, cell: cell, metrics: metrics)
        let stroked = TerminalCursorGeometry.isStroked(style.shape)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font.regular,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String):
                palette.foreground.cgColor,
        ]
        let attributed = NSAttributedString(string: Self.prompt, attributes: attributes)
        let line = CTLineCreateWithAttributedString(attributed as CFAttributedString)
        let baseline = metrics.baselineY(0, in: bounds)
        let fill = color.cgColor
        context.withCGContext { cg in
            cg.translateBy(x: 0, y: size.height)
            cg.scaleBy(x: 1, y: -1)
            if cursorVisible {
                if stroked {
                    cg.setStrokeColor(fill)
                    cg.stroke(rect)
                } else {
                    cg.setFillColor(fill)
                    cg.fill(rect)
                }
            }
            cg.textPosition = CGPoint(x: bounds.minX, y: baseline)
            CTLineDraw(line, cg)
        }
    }
}

/// One filled value field: a leading glyph, the value content and, when the
/// value steps, a small stepper flush inside the field's trailing edge. The
/// system draws the stepper; only the field's fill is laid out here. There is
/// no at-rest border, so the glyph and stepper share one 23 pt box on every
/// column; Increase Contrast draws the separator edge back.
private struct TerminalValueField<Content: View>: View {
    let glyph: String
    var dimmed = false
    var glyphGap: CGFloat = DesignTokens.SettingsTerminal.fieldGlyphGap
    @ViewBuilder var content: Content
    @Environment(\.settingsSurface) private var surface
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: glyphGap) {
            Image(systemName: glyph)
                .font(.system(size: DesignTokens.SettingsTerminal.fieldGlyph))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, DesignTokens.SettingsTerminal.fieldLeadingInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(
                cornerRadius: DesignTokens.Radius.control,
                style: .continuous
            )
            .fill(surface.field.opacity(
                dimmed ? DesignTokens.SettingsTerminal.disabledFieldOpacity : 1
            ))
        )
        .overlay {
            if contrast == .increased {
                RoundedRectangle(
                    cornerRadius: DesignTokens.Radius.control,
                    style: .continuous
                )
                .strokeBorder(
                    Color(nsColor: .separatorColor),
                    lineWidth: DesignTokens.SettingsTerminal.fieldBorderWidth
                )
            }
        }
    }
}

/// The small stepper inside a value field: AppKit's small `NSStepper`, so the
/// arrows are the system's own and the bezel stays inside the 23 pt field.
/// SwiftUI propagates its environment control size to a hosted AppKit control,
/// so the representable sets `.small` on the SwiftUI side too and re-asserts
/// it; the caller gives it AppKit's own fitting frame, never the field's
/// height.
private struct TerminalMiniStepper: NSViewRepresentable {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double

    /// AppKit's own fitting frame for a small `NSStepper`. The view reports no
    /// intrinsic size and SwiftUI ignores the representable's ideal size in
    /// this row, so the caller frames it with this measured size; AppKit stays
    /// in charge of both the bezel and its size.
    @MainActor static let fittedSize: CGSize = {
        let probe = NSStepper()
        probe.controlSize = .small
        probe.sizeToFit()
        return probe.frame.size
    }()

    func makeCoordinator() -> Coordinator {
        Coordinator(value: $value)
    }

    func makeNSView(context: Context) -> NSStepper {
        let stepper = NSStepper()
        stepper.minValue = range.lowerBound
        stepper.maxValue = range.upperBound
        stepper.increment = step
        stepper.valueWraps = false
        stepper.autorepeat = true
        stepper.controlSize = .small
        stepper.sizeToFit()
        stepper.target = context.coordinator
        stepper.action = #selector(Coordinator.changed(_:))
        stepper.setContentHuggingPriority(.required, for: .horizontal)
        return stepper
    }

    func updateNSView(_ stepper: NSStepper, context: Context) {
        if stepper.controlSize != .small {
            stepper.controlSize = .small
        }
        if stepper.doubleValue != value {
            stepper.doubleValue = value
        }
        context.coordinator.value = $value
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: NSStepper,
        context: Context
    ) -> CGSize? {
        Self.fittedSize
    }

    @MainActor
    final class Coordinator: NSObject {
        var value: Binding<Double>

        init(value: Binding<Double>) {
            self.value = value
        }

        @objc func changed(_ sender: NSStepper) {
            value.wrappedValue = sender.doubleValue
        }
    }
}

/// The Font style control: the native bordered pop-up button, so AppKit draws
/// the bezel, the pressed state and the chevron. The first item is the weight
/// fallback and writes an empty style.
private struct TerminalStylePopUp: NSViewRepresentable {
    let titles: [String]
    let values: [String]
    @Binding var selection: String

    func makeCoordinator() -> Coordinator {
        Coordinator(selection: $selection)
    }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.isBordered = false
        button.controlSize = .regular
        button.target = context.coordinator
        button.action = #selector(Coordinator.changed(_:))
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.values = values
        if button.itemTitles != titles {
            button.removeAllItems()
            button.addItems(withTitles: titles)
        }
        let index = values.firstIndex(of: selection) ?? 0
        if button.indexOfSelectedItem != index {
            button.selectItem(at: index)
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var selection: Binding<String>
        var values: [String] = []

        init(selection: Binding<String>) {
            self.selection = selection
        }

        @objc func changed(_ sender: NSPopUpButton) {
            let index = sender.indexOfSelectedItem
            guard values.indices.contains(index) else { return }
            selection.wrappedValue = values[index]
        }
    }
}

/// Installed fixed-pitch families. The terminal grid needs equal advances, so
/// proportional families are not offered. The scan uses CoreText because it is
/// thread-safe and faster than the font manager; the list is cached and only
/// rescanned when the installed family set changed.
@MainActor
enum MonospacedFamilies {
    static private(set) var scanCount = 0

    private static var cache: [String]?
    private static var scannedNames: Set<String>?

    /// The synchronous answer for tests and the legacy choice list: scan on
    /// first use, then return the cache.
    static func all() -> [String] {
        if let cache { return cache }
        let names = currentFamilyNames()
        let families = scan(names)
        store(families, names)
        return families
    }

    /// The first visit scans off the main thread. Later visits return the
    /// cache until a font install changes the family set.
    static func load() async -> [String] {
        if let cache { return cache }
        let scanned = await Task.detached(priority: .userInitiated) {
            let names = currentFamilyNames()
            return (scan(names), names)
        }.value
        if let cache { return cache }
        store(scanned.0, scanned.1)
        return scanned.0
    }

    /// Reads the installed family names off the main thread. A rescan, the
    /// fallback invalidation and a new list happen only when that set changed;
    /// otherwise the cached list returns unchanged.
    static func refreshIfNeeded() async -> [String] {
        let names = await Task.detached(priority: .userInitiated) {
            currentFamilyNames()
        }.value
        return refreshIfNeeded(familyNames: names)
    }

    /// The cache decision on its own, so a check can exercise it without
    /// waiting on the thread hop. A changed set scans; an unchanged one
    /// returns the cache without touching the font manager again.
    static func refreshIfNeeded(familyNames names: Set<String>) -> [String] {
        if let cache, scannedNames == names { return cache }
        let families = scan(names)
        store(families, names)
        TerminalFallbackFonts.invalidate()
        return families
    }

    private static func store(_ families: [String], _ names: Set<String>) {
        cache = families
        scannedNames = names
        scanCount += 1
    }

    nonisolated static func currentFamilyNames() -> Set<String> {
        let names = CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? []
        return Set(names)
    }

    nonisolated static func scan(_ names: Set<String>) -> [String] {
        names.filter { isFixedPitch(family: $0) }.sorted()
    }

    nonisolated static func isFixedPitch(family: String) -> Bool {
        guard !family.isEmpty, !family.hasPrefix(".") else { return false }
        let descriptor = CTFontDescriptorCreateWithAttributes(
            [kCTFontFamilyNameAttribute: family] as CFDictionary
        )
        let font = CTFontCreateWithFontDescriptor(descriptor, DesignTokens.Font.monoSize, nil)
        guard (CTFontCopyPostScriptName(font) as String) != "LastResort" else { return false }
        return CTFontGetSymbolicTraits(font).contains(.traitMonoSpace)
    }
}
