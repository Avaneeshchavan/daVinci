import AppKit
import SwiftUI
import TerminalView

/// The custom themes on disk. The pane observes it; every save, edit,
/// duplicate and delete reloads the folder off the main thread.
@MainActor
final class ThemeGalleryModel: ObservableObject {
    @Published private(set) var customThemes: [TerminalThemeDefinition] = []

    let store: ThemeStore

    init(store: ThemeStore = ThemeStore(directory: ThemeStore.defaultDirectory())) {
        self.store = store
        reload()
    }

    func reload() {
        let store = store
        Task { [weak self] in
            let themes = await Task.detached { store.load() }.value
            self?.customThemes = themes
        }
    }

    func save(
        _ theme: TerminalThemeDefinition,
        replacing oldName: String? = nil,
        completion: (@MainActor (TerminalThemeDefinition) -> Void)? = nil
    ) {
        let store = store
        Task { [weak self] in
            do {
                let saved = try await Task.detached {
                    try store.save(theme, replacing: oldName)
                }.value
                self?.customThemes = await Task.detached { store.load() }.value
                completion?(saved)
            } catch {
                Self.report("The theme could not be saved.")
            }
        }
    }

    func duplicate(_ theme: TerminalThemeDefinition) {
        let copy = TerminalThemeDefinition(
            name: "\(theme.name) Copy",
            variant: theme.variant,
            palette: theme.palette,
            source: .custom
        )
        save(copy)
    }

    func delete(_ theme: TerminalThemeDefinition) {
        let store = store
        Task { [weak self] in
            do {
                try await Task.detached { try store.delete(named: theme.name) }.value
                self?.customThemes = await Task.detached { store.load() }.value
            } catch {
                Self.report("The theme could not be deleted.")
            }
        }
    }

    func reveal(_ theme: TerminalThemeDefinition) {
        guard let url = store.existingFile(named: theme.name) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    static func report(_ message: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}

/// The visual body of one theme card. The gallery makes it a button; the
/// editor sheet shows the same body as the live preview.
struct ThemeCardContent: View {
    let palette: TerminalPalette

    private var blue: Color {
        palette.ansi[4].swiftUIColor
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.SettingsThemes.labelToRow) {
            HStack(spacing: DesignTokens.Space.s) {
                Text("Aa")
                    .font(.system(size: DesignTokens.SettingsThemes.previewFaceSize))
                    .foregroundStyle(palette.foreground.swiftUIColor)
                Spacer(minLength: 0)
                Text("~/")
                    .font(
                        .system(
                            size: DesignTokens.SettingsThemes.chipSize,
                            weight: .semibold
                        )
                    )
                    .foregroundStyle(blue)
                    .padding(.horizontal, DesignTokens.SettingsThemes.chipPaddingX)
                    .padding(.vertical, DesignTokens.SettingsThemes.chipPaddingY)
                    .background(
                        RoundedRectangle(
                            cornerRadius: DesignTokens.SettingsThemes.chipRadius,
                            style: .continuous
                        )
                        .fill(blue.opacity(0.2))
                    )
                RoundedRectangle(
                    cornerRadius: DesignTokens.SettingsThemes.cursorWidth / 2,
                    style: .continuous
                )
                .fill(palette.cursor.swiftUIColor)
                .frame(
                    width: DesignTokens.SettingsThemes.cursorWidth,
                    height: DesignTokens.SettingsThemes.cursorHeight
                )
            }
            HStack(spacing: -DesignTokens.SettingsThemes.dot * DesignTokens.SettingsThemes.dotOverlap) {
                ForEach(0..<8, id: \.self) { index in
                    Circle()
                        .fill(palette.ansi[index].swiftUIColor)
                        .frame(
                            width: DesignTokens.SettingsThemes.dot,
                            height: DesignTokens.SettingsThemes.dot
                        )
                }
            }
        }
        .padding(DesignTokens.SettingsThemes.previewInset)
        .frame(
            width: DesignTokens.SettingsThemes.cardWidth,
            height: DesignTokens.SettingsThemes.cardHeight,
            alignment: .leading
        )
        .background(palette.background.swiftUIColor)
        .clipShape(
            RoundedRectangle(
                cornerRadius: DesignTokens.SettingsThemes.cardRadius,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: DesignTokens.SettingsThemes.cardRadius,
                style: .continuous
            )
            .strokeBorder(
                Color(nsColor: .separatorColor),
                lineWidth: DesignTokens.SettingsThemes.cardHairline
            )
        }
    }
}

/// One selectable theme: the card, the selection ring and the caption. The
/// ring is drawn outside the card at the measured gap; Reduce Motion removes
/// the hover lift.
struct ThemeCardView: View {
    let theme: TerminalThemeDefinition
    let isSelected: Bool
    let onSelect: () -> Void
    var onEdit: (() -> Void)?
    var onDuplicate: (() -> Void)?
    var onReveal: (() -> Void)?
    var onDelete: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    private var ringInset: CGFloat {
        DesignTokens.SettingsThemes.ringGap + DesignTokens.SettingsThemes.ringWidth
    }

    private var cellWidth: CGFloat {
        DesignTokens.SettingsThemes.cardWidth
    }

    var body: some View {
        VStack(spacing: DesignTokens.SettingsThemes.cardToCaption) {
            Button(action: onSelect) {
                ThemeCardContent(palette: theme.palette)
                    .overlay {
                        if isSelected {
                            RoundedRectangle(
                                cornerRadius: DesignTokens.SettingsThemes.cardRadius + ringInset,
                                style: .continuous
                            )
                            .strokeBorder(
                                Color(nsColor: .secondaryLabelColor),
                                lineWidth: DesignTokens.SettingsThemes.ringWidth
                            )
                            .frame(
                                width: DesignTokens.SettingsThemes.cardWidth + ringInset * 2,
                                height: DesignTokens.SettingsThemes.cardHeight + ringInset * 2
                            )
                        }
                    }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .scaleEffect(hovering ? DesignTokens.SettingsThemes.hoverScale : 1)
            .animation(
                reduceMotion ? nil : .easeOut(duration: DesignTokens.Motion.hover.duration),
                value: hovering
            )
            .onHover { hovering = $0 }
            .accessibilityLabel(
                isSelected ? "Theme \(theme.name), selected" : "Theme \(theme.name)"
            )
            .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            .contextMenu { contextMenu }

            Text(theme.name)
                .font(
                    .system(
                        size: DesignTokens.SettingsThemes.captionSize,
                        weight: isSelected ? .bold : .regular
                    )
                )
                .foregroundStyle(
                    isSelected
                        ? Color(nsColor: .labelColor)
                        : Color(nsColor: .secondaryLabelColor)
                )
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: cellWidth)
        }
        .frame(width: cellWidth)
    }

    @ViewBuilder private var contextMenu: some View {
        if !theme.isBuiltIn {
            if let onEdit {
                Button("Edit…", action: onEdit)
            }
            if let onDuplicate {
                Button("Duplicate", action: onDuplicate)
            }
            if let onReveal {
                Button("Reveal in Finder", action: onReveal)
            }
            if onDelete != nil {
                Divider()
            }
            if let onDelete {
                Button("Delete…", role: .destructive, action: onDelete)
            }
        }
    }
}

/// One horizontally scrolling group inside a theme card. The row shows no
/// scroller, is clipped by the card, keeps the selected theme in view when
/// the pane opens and moves the selection with the arrow keys.
struct ThemeGalleryRow: View {
    let label: String
    let themes: [TerminalThemeDefinition]
    let selectedName: String
    let onSelect: (TerminalThemeDefinition) -> Void
    var onEdit: ((TerminalThemeDefinition) -> Void)?
    var onDuplicate: ((TerminalThemeDefinition) -> Void)?
    var onReveal: ((TerminalThemeDefinition) -> Void)?
    var onDelete: ((TerminalThemeDefinition) -> Void)?

    @FocusState private var focusedName: String?

    private var ringInset: CGFloat {
        DesignTokens.SettingsThemes.ringGap + DesignTokens.SettingsThemes.ringWidth
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.SettingsThemes.labelToRow) {
            Text(label)
                .font(.body)
                .foregroundStyle(.secondary)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DesignTokens.SettingsThemes.cardSpacing) {
                        ForEach(themes) { theme in
                            ThemeCardView(
                                theme: theme,
                                isSelected: selectedName == theme.name,
                                onSelect: { onSelect(theme) },
                                onEdit: onEdit.map { edit in { edit(theme) } },
                                onDuplicate: onDuplicate.map { duplicate in { duplicate(theme) } },
                                onReveal: onReveal.map { reveal in { reveal(theme) } },
                                onDelete: onDelete.map { delete in { delete(theme) } }
                            )
                            .id(theme.name)
                            .focused($focusedName, equals: theme.name)
                            .onMoveCommand { direction in
                                move(direction)
                            }
                        }
                    }
                    .padding(.horizontal, ringInset)
                    .padding(.vertical, ringInset)
                }
                .onAppear {
                    proxy.scrollTo(selectedName, anchor: .center)
                }
                .onChange(of: selectedName) { _, next in
                    withAnimation(.easeOut(duration: DesignTokens.Motion.hover.duration)) {
                        proxy.scrollTo(next, anchor: .center)
                    }
                }
                .onMoveCommand { direction in
                    move(direction)
                }
            }
        }
        .padding(.bottom, DesignTokens.SettingsThemes.labelToRow)
    }

    private func move(_ direction: MoveCommandDirection) {
        guard !themes.isEmpty else { return }
        let current = themes.firstIndex { $0.name == focusedName }
            ?? themes.firstIndex { $0.name == selectedName }
        let next: Int
        switch direction {
        case .left:
            next = max(0, (current ?? 0) - 1)
        case .right:
            next = min(themes.count - 1, (current ?? 0) + 1)
        default:
            return
        }
        focusedName = themes[next].name
    }
}
