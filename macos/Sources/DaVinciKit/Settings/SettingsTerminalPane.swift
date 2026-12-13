import AppKit
import SwiftUI
import TerminalView

/// Terminal: the face, style, size, weight and line height with a live
/// preview, the colours, the cursor and the behaviour settings. Every row
/// reads and writes a config key the terminal applies live.
struct TerminalPane: View {
    @ObservedObject var model: SettingsModel
    var query = ""

    @State private var fontPanel = FixedPitchFontPanel()
    @Environment(\.settingsSurface) private var surface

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
                            HStack(spacing: DesignTokens.Space.m) {
                                Text(familyName)
                                    .font(familyPreviewFont)
                                    .foregroundStyle(.secondary)
                                Button("Choose…") { chooseFont() }
                                    .buttonBorderShape(.capsule)
                            }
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
    }

    /// The four typography columns: a 13 pt secondary label above a native
    /// control, each column on one shared centre line and separated by a
    /// hairline divider. Font style is the bordered pop-up; each value sits
    /// in one bordered field with a small stepper inside and its unit outside.
    private var terminalColumns: some View {
        HStack(alignment: .top, spacing: DesignTokens.SettingsTerminal.columnGap) {
            if showsStyle {
                column("Font style", width: DesignTokens.SettingsTerminal.styleWidth) {
                    TerminalStylePopUp(
                        titles: [weightTitle] + faces.map(\.label),
                        values: [""] + faces.map(\.label),
                        selection: styleBinding
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(
                            cornerRadius: DesignTokens.Radius.control,
                            style: .continuous
                        )
                        .fill(surface.field)
                    )
                    .overlay {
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
            if showsStyle && (showsSize || showsLineHeight) {
                columnDivider
            }
            if showsSize {
                column("Font size", width: DesignTokens.SettingsTerminal.sizeWidth) {
                    HStack(spacing: DesignTokens.Space.s) {
                        TerminalValueField(glyph: "textformat.size") {
                            TextField("", value: sizeBinding, format: .number)
                                .labelsHidden()
                                .textFieldStyle(.plain)
                                .frame(width: DesignTokens.SettingsTerminal.fieldTextWidth)
                                .accessibilityLabel("Font size")
                                .onSubmit { model.commitFontSize() }
                            TerminalMiniStepper(
                                value: sizeBinding,
                                range: 8...72,
                                step: 1
                            )
                            .fixedSize()
                        }
                        .frame(
                            width: DesignTokens.SettingsTerminal.valueFieldWidth,
                            height: DesignTokens.SettingsTerminal.controlHeight
                        )
                        Text("pt")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if showsSize {
                columnDivider
            }
            column("Weight", width: DesignTokens.SettingsTerminal.weightWidth) {
                TerminalValueField(glyph: "line.3.horizontal", dimmed: true) {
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
                    HStack(spacing: DesignTokens.Space.s) {
                        TerminalValueField(glyph: "arrow.up.and.down.text.horizontal") {
                            TextField("", value: lineHeightBinding, format: .number)
                                .labelsHidden()
                                .textFieldStyle(.plain)
                                .frame(width: DesignTokens.SettingsTerminal.fieldTextWidth)
                                .accessibilityLabel("Line height")
                                .onSubmit { model.commitFontLineHeight() }
                            TerminalMiniStepper(
                                value: lineHeightBinding,
                                range: TerminalLineHeight.minimumPercent...TerminalLineHeight.maximumPercent,
                                step: 1
                            )
                            .fixedSize()
                        }
                        .frame(
                            width: DesignTokens.SettingsTerminal.valueFieldWidth,
                            height: DesignTokens.SettingsTerminal.controlHeight
                        )
                        Text("%")
                            .foregroundStyle(.secondary)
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

    private var familyName: String {
        model.fontFamily.isEmpty ? TerminalFontCatalog.system.name : model.fontFamily
    }

    private var familyPreviewFont: Font {
        guard !model.fontFamily.isEmpty else {
            return .system(.body, design: .monospaced)
        }
        return .custom(model.fontFamily, size: DesignTokens.Font.body.pointSize)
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

    private func chooseFont() {
        fontPanel.show(currentFamily: model.fontFamily) { family in
            model.fontFamily = family
            model.fontStyle = ""
            model.commitFontFamily()
            model.commitFontStyle()
        }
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

    private var lineHeightBinding: Binding<Double> {
        Binding(
            get: { model.fontLineHeight },
            set: { model.fontLineHeight = $0; model.commitFontLineHeight() }
        )
    }
}

/// A face the font panel reports for a family.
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
/// terminal calls "SF Mono"; every other entry is an installed family drawn in
/// its own face.
public struct TerminalFontChoice: Identifiable, Equatable, Sendable {
    public let name: String
    public let family: String

    public var id: String { family }

    public init(name: String, family: String) {
        self.name = name
        self.family = family
    }
}

/// The font picker's order: the system face first, then installed fixed-pitch
/// families. A family that is still set in the file but no longer installed
/// stays selectable so the setting is not silently replaced.
public enum TerminalFontCatalog {
    public static let system = TerminalFontChoice(name: "SF Mono", family: "")

    @MainActor
    public static func installedChoices(current: String = "") -> [TerminalFontChoice] {
        choices(installed: MonospacedFamilies.all, current: current)
    }

    public static func choices(
        installed: [String],
        current: String = ""
    ) -> [TerminalFontChoice] {
        var families = installed.filter {
            !$0.isEmpty && $0 != system.name && $0 != system.family
        }
        if !current.isEmpty, !families.contains(current) {
            families.insert(current, at: 0)
        }
        return [system] + families.map { TerminalFontChoice(name: $0, family: $0) }
    }
}

/// The system font panel, limited to fixed-pitch faces. Picking one applies the
/// family live; the terminal resolves the face on the next frame.
@MainActor
final class FixedPitchFontPanel: NSObject, NSFontChanging, NSWindowDelegate {
    private var onChange: ((String) -> Void)?

    func show(currentFamily: String, onChange: @escaping (String) -> Void) {
        self.onChange = onChange
        let manager = NSFontManager.shared
        manager.target = self
        NSFontPanel.shared.delegate = self
        let family = currentFamily.isEmpty ? TerminalFont.defaultFamily : currentFamily
        let size = DesignTokens.Font.monoSize
        let font = NSFont(name: family, size: size)
            ?? manager.font(withFamily: family, traits: [], weight: 5, size: size)
            ?? DesignTokens.Font.mono
        NSFontPanel.shared.setPanelFont(font, isMultiple: false)
        NSFontPanel.shared.orderFront(nil)
    }

    func changeFont(_ sender: NSFontManager?) {
        guard let font = sender?.selectedFont else { return }
        onChange?(font.familyName ?? font.fontName)
    }

    func fontManager(_ sender: NSFontManager, willIncludeFont fontName: String) -> Bool {
        NSFont(name: fontName, size: DesignTokens.Font.monoSize)?.isFixedPitch ?? false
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

    private var palette: TerminalPalette {
        TerminalTheme.palette(for: colorScheme == .dark ? .dark : .light)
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Terminal preview")
    }
}

/// The cursor paper: one prompt line with the chosen cursor shape, blinking at
/// the chosen speed. Reduce Motion keeps it steady.
private struct CursorPreview: View {
    let style: TerminalCursorStyle
    let speed: TerminalCursorBlinkSpeed
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.settingsSurface) private var surface
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder private var paper: some View {
        if colorScheme == .dark {
            surface.card.brightness(-DesignTokens.SettingsTerminal.previewDarkStep)
        } else {
            Color(nsColor: .textBackgroundColor)
        }
    }

    private var palette: TerminalPalette {
        TerminalTheme.palette(for: colorScheme == .dark ? .dark : .light)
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
        return HStack(spacing: DesignTokens.Space.xxs) {
            Text("~/src/davinci $")
                .font(.system(size: DesignTokens.Font.monoSize, design: .monospaced))
                .foregroundStyle(palette.foreground.swiftUIColor)
            cursor
                .opacity(visible ? 1 : 0)
        }
    }

    @ViewBuilder
    private var cursor: some View {
        let color = palette.cursor.swiftUIColor
        switch style {
        case .block:
            RoundedRectangle(cornerRadius: DesignTokens.Radius.control / 3)
                .fill(color)
                .frame(width: DesignTokens.Font.monoSize * 0.6, height: DesignTokens.Font.monoSize * 1.2)
        case .bar:
            Rectangle()
                .fill(color)
                .frame(
                    width: DesignTokens.SettingsTerminal.cursorBarWidth,
                    height: DesignTokens.Font.monoSize * 1.2
                )
        case .underline:
            Rectangle()
                .fill(color)
                .frame(
                    width: DesignTokens.Font.monoSize * 0.6,
                    height: DesignTokens.SettingsTerminal.cursorUnderlineHeight
                )
        }
    }
}

/// One bordered value field: a leading glyph, the value content and, when the
/// value steps, a mini stepper inside the field's trailing edge. The system
/// draws the stepper; only the field's fill and hairline are laid out here so
/// the glyph and stepper share one 24 pt box on every column.
private struct TerminalValueField<Content: View>: View {
    let glyph: String
    var dimmed = false
    @ViewBuilder var content: Content
    @Environment(\.settingsSurface) private var surface

    var body: some View {
        HStack(spacing: DesignTokens.Space.xxs) {
            Image(systemName: glyph)
                .font(.system(size: DesignTokens.SettingsTerminal.fieldGlyph))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            content
        }
        .padding(.horizontal, DesignTokens.Space.s)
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

/// The small stepper inside a value field: AppKit's mini `NSStepper`, so the
/// arrows are the system's own and the control fits the 24 pt field.
private struct TerminalMiniStepper: NSViewRepresentable {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double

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
        stepper.controlSize = .mini
        stepper.target = context.coordinator
        stepper.action = #selector(Coordinator.changed(_:))
        stepper.setContentHuggingPriority(.required, for: .horizontal)
        return stepper
    }

    func updateNSView(_ stepper: NSStepper, context: Context) {
        if stepper.doubleValue != value {
            stepper.doubleValue = value
        }
        context.coordinator.value = $value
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

/// Installed fixed-pitch families, read once. The terminal grid needs equal
/// advances, so proportional families are not offered.
@MainActor
enum MonospacedFamilies {
    static let all: [String] = NSFontManager.shared.availableFontFamilies.filter { family in
        guard !family.hasPrefix("."),
              let font = NSFont(name: family, size: DesignTokens.Font.monoSize)
                ?? NSFontManager.shared.font(
                    withFamily: family,
                    traits: [],
                    weight: 5,
                    size: DesignTokens.Font.monoSize
                )
        else { return false }
        return font.isFixedPitch
    }
}
