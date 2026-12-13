import AppKit
import SwiftUI

/// The Settings sidebar: the native search field, the live Server status row
/// and the tiled pane rows in four groups. The column keeps the behind-window
/// sidebar material and overlays the tone derived from the terminal palette,
/// so it reads as the dark native sidebar over a dark desktop.
struct SettingsSidebar: View {
    @Binding var selection: SettingsPane?
    let groups: [[SettingsPane]]
    let showsStatus: Bool
    @ObservedObject var daemon: DaemonStatusModel

    /// The search text. The sidebar renders the field only when a caller
    /// supplies the binding, which keeps the offscreen row fixtures simple.
    var search: Binding<String>?
    var onSubmit: () -> Void = {}

    @State private var searchFocusRequests = 0
    @FocusState private var focused: Bool
    @Environment(\.settingsSurface) private var surface

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if search != nil {
                    searchRow
                        .padding(.horizontal, DesignTokens.Settings.searchInset)
                        .padding(.top, DesignTokens.Settings.searchTop)
                }
                if showsStatus {
                    statusRow
                        .padding(.horizontal, DesignTokens.Settings.selectionInset)
                        .padding(.top, DesignTokens.Settings.searchToStatus)
                }
                ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                    VStack(spacing: 0) {
                        ForEach(group) { pane in
                            row(for: pane)
                        }
                    }
                    .padding(.horizontal, DesignTokens.Settings.selectionInset)
                    .padding(
                        .top,
                        index == 0
                            ? DesignTokens.Settings.statusToGroup
                            : DesignTokens.Settings.groupGap
                    )
                }
            }
            .padding(.bottom, DesignTokens.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollContentBackground(.hidden)
        .ignoresSafeArea(.container, edges: .top)
        .background {
            ZStack {
                SidebarMaterial()
                surface.sidebarOverlay
            }
            .ignoresSafeArea()
        }
        .focusable()
        .focused($focused)
        .onMoveCommand(perform: moveSelection)
        // The focus effect belongs to the column's own focusable view, so it
        // has to be disabled after focusable() or the system draws its ring
        // down both edges of the sidebar.
        .focusEffectDisabled()
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(width: DesignTokens.Line.settingsSeparator)
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
        .accessibilityLabel("Settings sections")
        .background {
            Button("Search Settings") {
                searchFocusRequests += 1
            }
            .keyboardShortcut("f", modifiers: .command)
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
    }

    private var searchRow: some View {
        Group {
            if let search {
                SettingsSearchField(
                    text: search,
                    focusRequests: searchFocusRequests,
                    onSubmit: onSubmit
                )
            }
        }
        .frame(
            width: DesignTokens.Settings.searchWidth,
            height: DesignTokens.Settings.searchHeight
        )
    }

    /// The live daemon row. It uses daVinci's own app icon and the daemon's
    /// live state; selecting it opens the Server pane, so Server is not
    /// repeated in the groups below.
    private var statusRow: some View {
        Button {
            selection = .server
            focused = true
        } label: {
            HStack(spacing: DesignTokens.Settings.statusTextGap) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(
                        width: DesignTokens.Size.settingsStatusTile,
                        height: DesignTokens.Size.settingsStatusTile
                    )
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
                    Text(SettingsPane.server.title)
                        .font(.body)
                        .foregroundStyle(.primary)
                    Text(daemon.sidebarState.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, statusInset)
            .frame(height: DesignTokens.Settings.statusRowHeight)
            .background(rowBackground(selected: selection == .server))
            .contentShape(RoundedRectangle(cornerRadius: DesignTokens.Settings.selectionRadius))
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityAddTraits(selection == .server ? .isSelected : [])
    }

    private func row(for pane: SettingsPane) -> some View {
        Button {
            selection = pane
            focused = true
        } label: {
            SettingsSidebarRow(
                pane: pane,
                isSelected: selection == pane
            )
        }
        .buttonStyle(.plain)
        .focusable(false)
        // The boundary check reads a row's title from AXTitle or AXValue;
        // SwiftUI puts a Button's content label in AXDescription, so repeat
        // the title as the value as well.
        .accessibilityValue(pane.title)
        .accessibilityAddTraits(selection == pane ? .isSelected : [])
    }

    private func rowBackground(selected: Bool) -> some View {
        RoundedRectangle(
            cornerRadius: DesignTokens.Settings.selectionRadius,
            style: .continuous
        )
        .fill(selected ? surface.selection : Color.clear)
        .frame(height: DesignTokens.Settings.selectionHeight)
    }

    /// The selection order for the arrow keys: the status row, then each
    /// group in the order shown.
    private var visiblePanes: [SettingsPane] {
        (showsStatus ? [SettingsPane.statusPane] : []) + groups.flatMap { $0 }
    }

    /// The status row's app icon sits at 15 pt from the sidebar edge; the row
    /// fill starts at the 10 pt selection inset.
    private var statusInset: CGFloat {
        DesignTokens.Settings.statusLeading - DesignTokens.Settings.selectionInset
    }

    private func moveSelection(_ direction: MoveCommandDirection) {
        if let next = SettingsSidebarNavigation.next(
            after: selection,
            in: visiblePanes,
            direction: direction
        ) {
            selection = next
        }
    }
}

/// The native search field. Its rounded bezel is the capsule the window
/// measures: one magnifier, a centred placeholder and the caret inside the
/// field. The field owns its fill and focus look, so no shape sits behind it.
struct SettingsSearchField: NSViewRepresentable {
    @Binding var text: String
    var focusRequests: Int
    var onSubmit: () -> Void
    var placeholder = "Search Settings"

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = placeholder
        field.font = DesignTokens.Font.body
        field.isBordered = true
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        // The large control size is what gives the native bezel the measured
        // 27 and 29 pt height and the 15–16 pt magnifier; the frame keeps the
        // exact heights on each surface. SwiftUI may apply its own control
        // size to the view, so the cell is set directly as well.
        field.controlSize = .large
        field.cell?.controlSize = .large
        field.focusRingType = .none
        field.sendsSearchStringImmediately = true
        field.sendsWholeSearchString = false
        field.delegate = context.coordinator
        field.setAccessibilityLabel(placeholder)
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        if field.stringValue != text {
            field.stringValue = text
        }
        if field.placeholderString != placeholder {
            field.placeholderString = placeholder
            field.setAccessibilityLabel(placeholder)
        }
        context.coordinator.onSubmit = onSubmit
        guard context.coordinator.focusRequests != focusRequests else { return }
        context.coordinator.focusRequests = focusRequests
        DispatchQueue.main.async {
            field.window?.makeFirstResponder(field)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, onSubmit: onSubmit, focusRequests: focusRequests)
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        let text: Binding<String>
        var onSubmit: () -> Void
        var focusRequests: Int

        init(text: Binding<String>, onSubmit: @escaping () -> Void, focusRequests: Int) {
            self.text = text
            self.onSubmit = onSubmit
            self.focusRequests = focusRequests
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            text.wrappedValue = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
            onSubmit()
            return true
        }
    }
}

/// One sidebar row: a 20 pt gradient tile and the title. The row draws the one
/// rounded selection fill; the title is semibold when selected.
struct SettingsSidebarRow: View {
    let pane: SettingsPane
    var isSelected = false
    @Environment(\.settingsSurface) private var surface

    /// The 20 pt tile starts 16 pt from the sidebar edge, measured from the
    /// selection fill's 10 pt inset.
    private var inset: CGFloat {
        DesignTokens.Settings.rowTextLeading
            - DesignTokens.Settings.rowTileGap
            - DesignTokens.Size.settingsTile
            - DesignTokens.Settings.selectionInset
    }

    var body: some View {
        HStack(spacing: DesignTokens.Settings.rowTileGap) {
            SettingsSymbolTile(
                pane: pane,
                side: DesignTokens.Size.settingsTile,
                symbolSize: DesignTokens.Settings.tileSymbol
            )
            Text(pane.title)
                .font(.body)
                .fontWeight(isSelected ? .semibold : .regular)
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, inset)
        .frame(height: DesignTokens.Height.settingsRow)
        .background {
            RoundedRectangle(
                cornerRadius: DesignTokens.Settings.selectionRadius,
                style: .continuous
            )
            .fill(isSelected ? surface.selection : Color.clear)
            .frame(height: DesignTokens.Settings.selectionHeight)
        }
        .contentShape(RoundedRectangle(cornerRadius: DesignTokens.Settings.selectionRadius))
    }
}

/// The rounded-square symbol tile. Every tile is a 20 pt continuous squircle
/// with a real vertical gradient over its system tint: a white top highlight
/// fading into a black bottom shade, then a hairline edge. The Interface and
/// Terminal tiles compose their art from system shapes and symbols instead
/// of taking a single glyph.
struct SettingsSymbolTile: View {
    let pane: SettingsPane
    let side: CGFloat
    let symbolSize: CGFloat

    private var shape: RoundedRectangle {
        RoundedRectangle(
            cornerRadius: DesignTokens.Settings.tileRadius,
            style: .continuous
        )
    }

    var body: some View {
        shape
            .fill(Color(nsColor: pane.tileFill))
            .overlay { gradient }
            .overlay { hairline }
            .overlay { art }
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }

    /// The top highlight fades out before the bottom shade starts, so the
    /// tile has one clean light-to-dark ramp rather than two washes.
    private var gradient: some View {
        LinearGradient(
            stops: [
                .init(
                    color: .white.opacity(highlight),
                    location: 0
                ),
                .init(color: .white.opacity(0), location: DesignTokens.Settings.tileHighlightFade),
                .init(color: .black.opacity(shade), location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .clipShape(shape)
    }

    private var highlight: CGFloat {
        pane.tileStyle == .dark
            ? DesignTokens.Settings.tileDarkHighlight
            : DesignTokens.Settings.tileGradientHighlight
    }

    private var shade: CGFloat {
        DesignTokens.Settings.tileGradientShade
    }

    private var hairline: some View {
        shape.strokeBorder(
            Color.white.opacity(DesignTokens.Settings.tileStrokeAlpha),
            lineWidth: DesignTokens.Settings.tileStroke
        )
    }

    @ViewBuilder private var art: some View {
        switch pane.tileArt {
        case .symbol:
            Image(systemName: pane.symbol)
                .font(
                    .system(
                        size: symbolSize * pane.tileSymbolScale,
                        weight: .regular
                    )
                )
                .foregroundStyle(Color(nsColor: pane.tileSymbolColor))
        case .interfaceWindow:
            interfaceWindow
        case .terminalPrompt:
            terminalPrompt
        }
    }

    /// The Interface tile: three traffic-light dots over two rounded panels,
    /// composed from shapes in the system's own colours.
    private var interfaceWindow: some View {
        VStack(spacing: DesignTokens.Settings.tilePanelGap) {
            HStack(spacing: DesignTokens.Settings.tileDotGap) {
                dot(DesignTokens.Color.settingsTileRed)
                dot(DesignTokens.Color.settingsTileOrange)
                dot(DesignTokens.Color.settingsTileGreen)
            }
            HStack(spacing: DesignTokens.Settings.tilePanelGap) {
                panel
                panel
            }
        }
    }

    private func dot(_ color: NSColor) -> some View {
        Circle()
            .fill(Color(nsColor: color))
            .frame(
                width: DesignTokens.Settings.tileDot,
                height: DesignTokens.Settings.tileDot
            )
    }

    private var panel: some View {
        RoundedRectangle(
            cornerRadius: DesignTokens.Settings.tilePanelRadius,
            style: .continuous
        )
        .fill(Color.white.opacity(DesignTokens.Settings.tilePanelAlpha))
        .frame(
            width: (side - DesignTokens.Settings.tilePanelGap * 3)
                / 2,
            height: DesignTokens.Settings.tilePanelHeight
        )
    }

    /// The Terminal tile: a green outline chevron and the underscore bar,
    /// composed so the prompt reads at any symbol scale.
    private var terminalPrompt: some View {
        ZStack {
            Image(systemName: "chevron.right")
                .font(
                    .system(
                        size: side * 0.52,
                        weight: .medium
                    )
                )
                .offset(x: -side * 0.1, y: -side * 0.04)
            Capsule()
                .fill(Color(nsColor: pane.tileSymbolColor))
                .frame(width: side * 0.34, height: side * 0.075)
                .offset(x: side * 0.17, y: side * 0.21)
        }
        .foregroundStyle(Color(nsColor: pane.tileSymbolColor))
    }
}

/// The arrow-key order for the sidebar: the status row first, then every group
/// in the order shown. Up at the first row and Down at the last keep the
/// selection where it is; Left and Right are not navigation here.
enum SettingsSidebarNavigation {
    static func next(
        after selection: SettingsPane?,
        in panes: [SettingsPane],
        direction: MoveCommandDirection
    ) -> SettingsPane? {
        guard direction == .up || direction == .down, !panes.isEmpty else {
            return nil
        }
        let current = selection.flatMap { panes.firstIndex(of: $0) } ?? -1
        let next = direction == .down ? current + 1 : current - 1
        guard panes.indices.contains(next) else { return nil }
        return panes[next]
    }
}
