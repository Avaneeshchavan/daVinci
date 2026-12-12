import AppKit
import Foundation

/// The ⌘K command palette: one field over a `FinderSource` snapshot.
///
/// The panel owns no workspace state. `present` asks the source for a fresh
/// snapshot, every keystroke recomputes the list from the immutable index, and
/// choosing a row calls back once. Escape or choosing a row closes it.
@MainActor
public final class FinderPanelController: NSWindowController {
    /// Menu actions without an explicit target reach this shared panel.
    public static let shared = FinderPanelController()

    public weak var source: (any FinderSource)? {
        didSet { reloadItems() }
    }

    /// The live bindings the command rows display. Assigning a new registry
    /// refreshes the snapshot so a rebind cannot leave the old chord on screen.
    public var shortcuts: ShortcutRegistry = .defaults {
        didSet { reloadItems() }
    }

    /// Turns the typed text into a connect row when it looks like an SSH
    /// destination. The host supplies this so the finder stays independent of
    /// the machine registry.
    public var connectionCandidate: ((String) -> FinderItem?)?

    public private(set) var model = FinderModel(items: FinderCommandCatalog.items)

    private let fieldRow = GlassModalField(
        field: BorderlessSearchField(frame: .zero),
        identifier: "palette.field"
    )
    private var searchField: BorderlessSearchField { fieldRow.field }
    private let tableView = NSTableView()
    private let scrollView = NSScrollView()
    private let listSlot = NSView()

    private var surface = NSView()
    private let paletteContent = GlassModal.makeStack(width: DesignTokens.Palette.width)
    private let emptyState = NSStackView()

    /// The panel's fixed content size: the search row and the visible result
    /// rows at their own heights. `configureContent` measures it once.
    private(set) var contentSize = NSSize(
        width: DesignTokens.Palette.width,
        height: 0
    )

    public init() {
        let panel = GlassModal.makePanel(
            title: "Command Palette",
            size: NSSize(width: DesignTokens.Palette.width, height: 0)
        )
        super.init(window: panel)
        panel.delegate = self
        configureContent()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Presentation

    /// Open the panel, rebuild from the source and focus the field.
    public func present(from parent: NSWindow? = nil) {
        reloadItems()
        guard let window else { return }
        if let anchor = parent ?? NSApp.keyWindow, anchor !== window {
            window.setFrameOrigin(Self.origin(for: window.frame.size, below: anchor))
        } else {
            window.center()
        }
        showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(searchField)
        fieldRow.updateFillGeometry()
    }

    /// Top centre of the anchor, a fixed gap below its titlebar and toolbar.
    static func origin(for size: NSSize, below anchor: NSWindow) -> NSPoint {
        GlassModal.origin(for: size, below: anchor, topOffset: DesignTokens.Palette.topOffset)
    }

    public func dismiss() {
        window?.orderOut(nil)
    }

    /// Menu action. `MainMenuBuilder` targets this method with ⌘K.
    @objc public func showFinder(_ sender: Any?) {
        present()
    }

    // MARK: Query and selection

    /// Ask the source for a snapshot, clear the field and select the first row.
    public func reloadItems() {
        model.setConnectionCandidate(nil)
        model.setItems(source?.finderItems() ?? FinderCommandCatalog.items(shortcuts: shortcuts))
        model.setQuery("")
        searchField.stringValue = ""
        reload()
    }

    public func updateQuery(_ query: String) {
        model.setQuery(query)
        model.setConnectionCandidate(connectionCandidate?(query))
        reload()
    }

    public func moveSelection(by delta: Int) {
        model.moveSelection(by: delta)
        syncSelection()
    }

    public func select(row: Int) {
        model.select(row)
        syncSelection()
    }

    /// Act on the selected row. Returns true when the host applied it.
    @discardableResult
    public func activateSelected() -> Bool {
        guard let result = model.selectedResult else { return false }
        return activate(result)
    }

    @discardableResult
    public func activate(_ result: FinderResult) -> Bool {
        guard let source, source.performFinderAction(result.item.action) else {
            return false
        }
        dismiss()
        return true
    }

    private func reload() {
        emptyState.isHidden = !model.results.isEmpty
        tableView.reloadData()
        syncSelection()
    }

    /// The selection is the shared modal's capsule, painted by the row views,
    /// so every visible row is reconfigured when it moves.
    private func syncSelection() {
        guard !model.results.isEmpty else {
            tableView.deselectAll(nil)
            return
        }
        tableView.selectRowIndexes(IndexSet(integer: model.selection), byExtendingSelection: false)
        let visible = tableView.rows(in: tableView.visibleRect)
        if visible.length > 0 {
            for row in visible.location..<(visible.location + visible.length) {
                (tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? FinderRowView)?
                    .setSelected(row == model.selection)
            }
        }
        tableView.scrollRowToVisible(model.selection)
        (tableView.view(atColumn: 0, row: model.selection, makeIfNecessary: true) as? FinderRowView)?
            .setSelected(true)
    }

    /// Pointer hover selects a row, as a macOS menu does.
    public func hover(row: Int) {
        guard model.results.indices.contains(row), model.selection != row else { return }
        select(row: row)
    }

    /// The selected row's corner radius, concentric with the panel's corner.
    var rowCornerRadius: CGFloat {
        GlassModal.rowCornerRadius(rowHeight: DesignTokens.Height.paletteRow)
    }

    // MARK: Content

    /// The content the glass wraps, for the hierarchy checks.
    var glassContent: NSView { paletteContent }
    /// The panel's glass surface, for the hierarchy checks.
    var glassSurface: NSView { surface }
    var searchFieldForChecks: NSSearchField { searchField }
    var scrollViewForChecks: NSScrollView { scrollView }
    var tableViewForChecks: NSTableView { tableView }

    private func configureContent() {
        guard let panel = window else { return }

        searchField.controlSize = .large
        searchField.placeholderString = "Search commands, panes, tabs and directories"
        searchField.delegate = self
        searchField.setAccessibilityLabel("Command palette search")
        searchField.setAccessibilityIdentifier("palette.field")

        GlassModal.configureList(
            tableView,
            in: scrollView,
            rowHeight: DesignTokens.Height.paletteRow,
            identifier: "palette"
        )
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(activateClickedRow(_:))
        tableView.setAccessibilityLabel("Command palette results")

        // More rows scroll through the system scroller; the panel never shows
        // more than the contract's fixed number at a time.
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.scrollerKnobStyle = .default
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        configureEmptyState()

        listSlot.translatesAutoresizingMaskIntoConstraints = false
        listSlot.addSubview(scrollView)
        listSlot.addSubview(emptyState)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: listSlot.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: listSlot.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: listSlot.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: listSlot.bottomAnchor),
            listSlot.heightAnchor.constraint(
                equalToConstant: CGFloat(DesignTokens.Palette.visibleRows)
                    * DesignTokens.Height.paletteRow
            ),
            emptyState.centerXAnchor.constraint(equalTo: listSlot.centerXAnchor),
            emptyState.centerYAnchor.constraint(equalTo: listSlot.centerYAnchor),
            emptyState.widthAnchor.constraint(
                lessThanOrEqualTo: listSlot.widthAnchor,
                constant: -DesignTokens.Space.huge
            ),
        ])

        paletteContent.setAccessibilityIdentifier("palette.panel")
        paletteContent.addArrangedSubview(fieldRow.container)
        paletteContent.addArrangedSubview(listSlot)
        surface = GlassModal.install(paletteContent, in: panel)

        paletteContent.layoutSubtreeIfNeeded()
        contentSize = NSSize(
            width: DesignTokens.Palette.width,
            height: paletteContent.fittingSize.height
        )
        panel.setContentSize(contentSize)
        fieldRow.updateFillGeometry()
        reload()
    }

    /// No-results state: symbol, title and one caption. There is no action to
    /// offer, so there is no button.
    private func configureEmptyState() {
        let config = NSImage.SymbolConfiguration(pointSize: DesignTokens.Icon.emptyState, weight: .regular)
        let symbol = NSImageView(
            image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
                .withSymbolConfiguration(config) ?? NSImage()
        )
        symbol.contentTintColor = DesignTokens.Text.secondary
        let title = NSTextField(labelWithString: "No Results")
        title.font = DesignTokens.Font.title1
        title.textColor = DesignTokens.Text.primary
        let caption = NSTextField(labelWithString: "Try a different search.")
        caption.font = DesignTokens.Font.caption1
        caption.textColor = DesignTokens.Text.secondary

        emptyState.orientation = .vertical
        emptyState.alignment = .centerX
        emptyState.spacing = DesignTokens.Space.m
        for view in [symbol, title, caption] { emptyState.addArrangedSubview(view) }
        emptyState.translatesAutoresizingMaskIntoConstraints = false
        emptyState.isHidden = true
    }

    @objc private func activateClickedRow(_ sender: Any?) {
        let row = tableView.clickedRow
        guard row >= 0 else { return }
        select(row: row)
        _ = activateSelected()
    }
}

extension FinderPanelController: NSSearchFieldDelegate {
    public func controlTextDidChange(_ notification: Notification) {
        updateQuery(searchField.stringValue)
    }

    public func control(
        _ control: NSControl,
        textView: NSTextView,
        doCommandBy commandSelector: Selector
    ) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.moveUp(_:)):
            moveSelection(by: -1)
            return true
        case #selector(NSResponder.moveDown(_:)):
            moveSelection(by: 1)
            return true
        case #selector(NSResponder.insertNewline(_:)):
            _ = activateSelected()
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            dismiss()
            return true
        default:
            return false
        }
    }
}

extension FinderPanelController: NSTableViewDataSource, NSTableViewDelegate {
    public func numberOfRows(in tableView: NSTableView) -> Int {
        model.results.count
    }

    public func tableView(
        _ tableView: NSTableView,
        viewFor tableColumn: NSTableColumn?,
        row: Int
    ) -> NSView? {
        guard model.results.indices.contains(row) else { return nil }
        let identifier = NSUserInterfaceItemIdentifier("FinderRow")
        let view = tableView.makeView(withIdentifier: identifier, owner: nil)
            as? FinderRowView ?? FinderRowView()
        view.identifier = identifier
        view.configure(
            with: model.results[row],
            isSelected: row == model.selection,
            highlightRadius: rowCornerRadius
        )
        view.onHover = { [weak self] in self?.hover(row: row) }
        return view
    }

    public func tableViewSelectionDidChange(_ notification: Notification) {
        let row = tableView.selectedRow
        if row >= 0 {
            model.select(row)
        }
    }
}

extension FinderPanelController: NSWindowDelegate {
    public func windowDidResignKey(_ notification: Notification) {
        dismiss()
    }
}

/// One modal row: the title with matched runs emphasised, and the shortcut
/// glyphs (or a submenu chevron) right-aligned. No kind column and no
/// subtitle. The selection is the shared modal capsule.
@MainActor
private final class FinderRowView: NSTableCellView {
    private let titleLabel = NSTextField(labelWithString: "")
    private let shortcutLabel = NSTextField(labelWithString: "")
    private var isSelectedRow = false
    private var highlightRadius: CGFloat = 0
    var onHover: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)

        titleLabel.font = DesignTokens.Font.body
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        shortcutLabel.font = DesignTokens.Font.body
        shortcutLabel.textColor = DesignTokens.Text.secondary
        shortcutLabel.alignment = .right
        shortcutLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        for label in [titleLabel, shortcutLabel] {
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }
        textField = titleLabel

        let space = DesignTokens.Space.self
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: space.l),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.trailingAnchor.constraint(
                lessThanOrEqualTo: shortcutLabel.leadingAnchor,
                constant: -space.m
            ),
            shortcutLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -space.l),
            shortcutLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        GlassModal.trackHover(in: self)
    }

    override func mouseEntered(with event: NSEvent) {
        onHover?()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        setSelected(isSelectedRow)
    }

    func setSelected(_ isSelected: Bool) {
        isSelectedRow = isSelected
        GlassModal.applySelection(to: self, isSelected: isSelected, radius: highlightRadius)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(with result: FinderResult, isSelected: Bool, highlightRadius: CGFloat) {
        self.highlightRadius = highlightRadius
        setSelected(isSelected)
        titleLabel.attributedStringValue = Self.highlighted(
            result.item.title,
            ranges: result.titleRanges
        )
        shortcutLabel.stringValue = result.item.shortcut?.display
            ?? (result.item.opensSubmenu ? "\u{203A}" : "")
        setAccessibilityLabel(result.item.title)
    }

    private static func highlighted(_ title: String, ranges: [Range<Int>]) -> NSAttributedString {
        let baseFont = DesignTokens.Font.body
        let boldFont = DesignTokens.Font.headline
        let text = NSMutableAttributedString(
            string: title,
            attributes: [.font: baseFont, .foregroundColor: DesignTokens.Text.primary]
        )
        guard !ranges.isEmpty else { return text }

        let characters = Array(title)
        for range in ranges {
            let lower = min(max(0, range.lowerBound), characters.count)
            let upper = min(max(lower, range.upperBound), characters.count)
            guard lower < upper else { continue }
            let utf16Lower = String(characters[0..<lower]).utf16.count
            let utf16Upper = String(characters[0..<upper]).utf16.count
            text.addAttribute(
                .font,
                value: boldFont,
                range: NSRange(location: utf16Lower, length: utf16Upper - utf16Lower)
            )
        }
        return text
    }
}
