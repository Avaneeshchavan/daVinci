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
                Section {
                    if showsFamily {
                        HStack(spacing: DesignTokens.Space.l) {
                            Text("Terminal font")
                            Spacer(minLength: DesignTokens.Space.l)
                            Text(familyName)
                                .font(familyPreviewFont)
                                .foregroundStyle(.secondary)
                            Button("Choose…") { chooseFont() }
                                .buttonBorderShape(.capsule)
                        }
                    }
                    if showsStyle || showsSize || showsLineHeight {
                        terminalColumns
                    }
                    TerminalPreview(
                        family: model.fontFamily,
                        style: model.fontStyle,
                        size: model.fontSize,
                        weight: model.fontWeight,
                        lineHeight: model.fontLineHeight
                    )
                } header: {
                    Text("Typography")
                }
            }

            if showsColors {
                Section {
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
                        }
                    }
                } header: {
                    Text("Colors")
                }
            }

            if showsCursor {
                Section {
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
                            .frame(width: DesignTokens.SettingsTerminal.styleWidth)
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
                            .frame(width: DesignTokens.SettingsTerminal.styleWidth)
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
                } header: {
                    Text("Cursor")
                }
            }

            if showsBehaviour {
                Section {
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
                        Toggle(isOn: Binding(
                            get: { model.historySave },
                            set: { model.historySave = $0; model.commitHistorySave() }
                        )) {
                            SettingsRowLabel(
                                "Save terminal history",
                                detail: "Restores screen and scrollback after relaunch."
                            )
                        }
                        .toggleStyle(.switch)
                    }
                } header: {
                    Text("Behaviour")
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

    /// The four typography columns, each a label above a native control with
    /// a system divider between them.
    private var terminalColumns: some View {
        HStack(alignment: .top, spacing: DesignTokens.SettingsTerminal.columnGap) {
            if showsStyle {
                column("Font style", width: DesignTokens.SettingsTerminal.styleWidth) {
                    FacePicker(
                        weightTitle: weightTitle,
                        faces: faces,
                        selection: styleBinding
                    )
                    .frame(width: DesignTokens.SettingsTerminal.styleWidth)
                    .accessibilityLabel("Font style")
                }
            }
            if showsStyle && (showsSize || showsLineHeight) {
                columnDivider
            }
            if showsSize {
                column("Font size", width: DesignTokens.SettingsTerminal.sizeWidth) {
                    HStack(spacing: DesignTokens.Space.xs) {
                        Image(systemName: "textformat.size")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        TextField("", value: sizeBinding, format: .number)
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .frame(width: DesignTokens.SettingsTerminal.valueFieldWidth)
                            .accessibilityLabel("Font size")
                        Stepper("Font size", value: sizeBinding, in: 8...72, step: 1)
                            .labelsHidden()
                        Text("pt")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if showsSize {
                columnDivider
            }
            column("Weight", width: DesignTokens.SettingsTerminal.weightWidth) {
                HStack(spacing: DesignTokens.Space.xs) {
                    Image(systemName: "line.3.horizontal")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text("\(currentWeight)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, DesignTokens.Space.s)
                .frame(height: DesignTokens.Height.row - DesignTokens.Space.s)
                .background(
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.control, style: .continuous)
                        .fill(Color(nsColor: .quaternarySystemFill))
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Weight \(currentWeight)")
            }
            if showsLineHeight {
                columnDivider
            }
            if showsLineHeight {
                column("Line height", width: DesignTokens.SettingsTerminal.lineHeightWidth) {
                    HStack(spacing: DesignTokens.Space.xs) {
                        Image(systemName: "arrow.up.and.down.text.horizontal")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        TextField("", value: lineHeightBinding, format: .number)
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .frame(width: DesignTokens.SettingsTerminal.valueFieldWidth)
                            .accessibilityLabel("Line height")
                        Stepper(
                            "Line height",
                            value: lineHeightBinding,
                            in: TerminalLineHeight.minimumPercent...TerminalLineHeight.maximumPercent,
                            step: 1
                        )
                        .labelsHidden()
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

/// A full-width native pop-up button. SwiftUI's menu picker keeps its
/// intrinsic width, so the face list uses the AppKit control directly.
private struct FacePicker: NSViewRepresentable {
    let weightTitle: String
    let faces: [TerminalFace]
    @Binding var selection: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.bezelStyle = .rounded
        button.controlSize = .regular
        button.target = context.coordinator
        button.action = #selector(Coordinator.changed(_:))
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.parent = self
        button.removeAllItems()
        button.addItem(withTitle: weightTitle)
        for face in faces {
            button.addItem(withTitle: face.label)
        }
        if let index = faces.firstIndex(where: { $0.label == selection }) {
            button.selectItem(at: index + 1)
        } else {
            button.selectItem(at: 0)
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: FacePicker

        init(_ parent: FacePicker) {
            self.parent = parent
        }

        @objc func changed(_ sender: NSPopUpButton) {
            let index = sender.indexOfSelectedItem
            let label = index > 0 && index - 1 < parent.faces.count
                ? parent.faces[index - 1].label
                : ""
            parent.selection = label
        }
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

    private var palette: TerminalPalette {
        TerminalTheme.palette(for: colorScheme == .dark ? .dark : .light)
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
            HStack(spacing: 0) {
                Text("~/src/davinci ")
                    .foregroundStyle(palette.ansi[2].swiftUIColor)
                Text("main ")
                    .foregroundStyle(palette.ansi[4].swiftUIColor)
                Text("$ swift build && swift test")
                    .foregroundStyle(palette.foreground.swiftUIColor)
            }
            Text("src/main.swift:4: warning: 'run' is deprecated")
                .foregroundStyle(palette.ansi[3].swiftUIColor)
            HStack(spacing: 0) {
                Text("Build complete").bold()
                Text(" in 1.24 s").italic()
            }
            .foregroundStyle(palette.ansi[2].swiftUIColor)
        }
        .font(font)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(DesignTokens.SettingsTerminal.previewPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.background.swiftUIColor)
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
            .strokeBorder(Color(nsColor: .separatorColor), lineWidth: DesignTokens.SettingsTerminal.previewBorder)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
        .background(palette.background.swiftUIColor)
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
            .strokeBorder(Color(nsColor: .separatorColor), lineWidth: DesignTokens.SettingsTerminal.previewBorder)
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
