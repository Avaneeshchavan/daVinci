import AppKit

/// File › Rename Session… opens this glass modal instead of a sheet.
///
/// It is the quick-connect panel's narrower sibling at the same top-centre
/// origin: a field filled with the current session name and selected, a pencil
/// in the slot the host panel gives its magnifier, and one recommendation row
/// `Rename to <name>` that renames on click or Return. An empty field shows a
/// hint in the row's place; an unchanged name leaves the slot empty. The
/// session model still owns the name rules, so a refused name keeps the panel
/// open with the reason in the slot.
@MainActor
public final class RenameSessionPanel: NSWindowController {
    /// Returns nil when the name is accepted, or the reason to show when the
    /// model refuses it.
    public typealias Validator = @MainActor (String) -> String?

    /// The one line shown when the field has no text. It names the keys the
    /// panel accepts, as the host panel's hint does.
    static let emptyHint = "Type a name, then press return"
    /// The native SF Symbol in the field's leading slot where the host panel
    /// shows its magnifier.
    static let fieldGlyphSymbolName = "pencil"

    private static var active: RenameSessionPanel?

    private let stack = GlassModal.makeStack(width: DesignTokens.Modal.renameWidth)
    private let fieldRow = GlassModalField(
        field: BorderlessSearchField(frame: .zero),
        identifier: "rename-session.field"
    )
    private var nameField: BorderlessSearchField { fieldRow.field }
    private let hintLabel = NSTextField(labelWithString: "")
    private let slotView = NSView()
    private let tableView = NSTableView()
    private let scrollView = NSScrollView()
    private let currentName: String
    private let validate: Validator

    /// The recommendation row's title, or nil when the slot shows the hint or
    /// nothing.
    private var rowTitle: String?
    /// The last refusal, cleared as soon as the field changes.
    private var refusal: String?
    /// True once the untouched default name has been cleared by a Backspace.
    private var defaultCleared = false

    public init(currentName: String, validate: @escaping Validator) {
        self.currentName = currentName
        self.validate = validate
        let panel = GlassModal.makePanel(
            title: "Rename Session",
            size: NSSize(width: DesignTokens.Modal.renameWidth, height: DesignTokens.Height.modalRow)
        )
        super.init(window: panel)
        panel.delegate = self
        configureContent()
        refresh()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Presentation

    /// Shows the panel at the quick-connect panel's top-centre origin, below
    /// the key window's titlebar, with the current name selected.
    public func present(from parent: NSWindow) {
        guard let window else { return }
        if let active = Self.active, active !== self { active.dismiss() }
        updatePanelSize()
        window.setFrameOrigin(Self.origin(for: window.frame.size, below: parent))
        showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(nameField)
        fieldRow.updateFillGeometry()
        defaultCleared = false
        placeCaretAtEnd()
        Self.active = self
    }

    static func origin(for size: NSSize, below parent: NSWindow) -> NSPoint {
        GlassModal.origin(
            for: size,
            below: parent,
            topOffset: DesignTokens.Modal.topOffset
        )
    }

    public func dismiss() {
        closePanel()
    }

    private func closePanel() {
        window?.orderOut(nil)
        if Self.active === self { Self.active = nil }
    }

    // MARK: Rows

    /// Exposed for tests: types `text` as the user would.
    public func enter(_ text: String) {
        nameField.stringValue = text
        refusal = nil
        refresh()
    }

    /// The row's title when it is visible.
    public var rowTitleForChecks: String? { rowTitle }

    /// The hint when the slot shows one.
    public var hintForChecks: String? { hintLabel.isHidden ? nil : hintLabel.stringValue }

    public var fieldForChecks: BorderlessSearchField { nameField }
    public var fieldFillForChecks: NSBox { fieldRow.fill }
    public var fieldGlyphForChecks: NSImage? {
        (nameField.cell as? NSSearchFieldCell)?.searchButtonCell?.image
    }
    public var hintAlignmentForChecks: NSTextAlignment { hintLabel.alignment }
    public var rowLabelForChecks: String? {
        tableView.view(atColumn: 0, row: 0, makeIfNecessary: true)?.accessibilityLabel()
    }

    public var selectedNameForChecks: String? {
        guard let editor = nameField.currentEditor() as? NSTextView else { return nil }
        let range = editor.selectedRange()
        guard range.location != NSNotFound else { return nil }
        return (nameField.stringValue as NSString).substring(with: range)
    }

    public func focusNameForChecks() {
        focusName()
    }

    /// Exposed for tests and the design render: the content the glass wraps.
    public var contentView: NSView? { stack }
    public var contentSize: NSSize { window?.contentView?.fittingSize ?? .zero }
    public var outerCornerRadius: CGFloat { GlassModal.outerCornerRadius }
    public var contentInset: CGFloat { GlassModal.contentInset }

    /// Renames to the recommendation row. Returns the accepted name so tests
    /// can assert the choice without closing a visible panel.
    @discardableResult
    public func activateSelected() -> String? {
        guard let name = pendingName else { return nil }
        if let message = validate(name) {
            refusal = message
            refresh()
            focusName()
            return nil
        }
        closePanel()
        return name
    }

    /// The trimmed text the row would rename to, when it differs from the
    /// current name.
    private var pendingName: String? {
        guard rowTitle != nil else { return nil }
        let name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != currentName else { return nil }
        return name
    }

    // MARK: Content

    private func configureContent() {
        guard let panel = window else { return }

        nameField.controlSize = .large
        nameField.stringValue = currentName
        nameField.placeholderString = "Rename the session"
        nameField.textColor = DesignTokens.Text.primary
        nameField.delegate = self
        nameField.target = self
        nameField.action = #selector(fieldChanged(_:))
        nameField.setAccessibilityLabel("Session name")
        nameField.setAccessibilityIdentifier("rename-session.field")
        replaceMagnifierWithPencil()

        hintLabel.font = DesignTokens.Font.callout
        hintLabel.textColor = DesignTokens.Text.secondary
        hintLabel.alignment = .center
        hintLabel.lineBreakMode = .byTruncatingTail
        hintLabel.maximumNumberOfLines = 1
        hintLabel.setAccessibilityIdentifier("rename-session.hint")

        GlassModal.configureList(
            tableView,
            in: scrollView,
            rowHeight: DesignTokens.Height.modalRow,
            identifier: "rename-session"
        )
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(activateClickedRow(_:))
        tableView.setAccessibilityLabel("Rename recommendation")
        scrollView.hasVerticalScroller = false
        scrollView.setAccessibilityIdentifier("rename-session.rows")

        // The host panel's slot is always one row tall, whether it holds the
        // hint or a result. The rename panel keeps the same slot so opening,
        // typing and clearing never move the field.
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        slotView.translatesAutoresizingMaskIntoConstraints = false
        slotView.addSubview(hintLabel)
        slotView.addSubview(scrollView)
        NSLayoutConstraint.activate([
            hintLabel.centerXAnchor.constraint(equalTo: slotView.centerXAnchor),
            hintLabel.centerYAnchor.constraint(equalTo: slotView.centerYAnchor),
            hintLabel.leadingAnchor.constraint(
                greaterThanOrEqualTo: slotView.leadingAnchor,
                constant: DesignTokens.Space.m
            ),
            hintLabel.trailingAnchor.constraint(
                lessThanOrEqualTo: slotView.trailingAnchor,
                constant: -DesignTokens.Space.m
            ),
            scrollView.leadingAnchor.constraint(equalTo: slotView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: slotView.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: slotView.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: slotView.bottomAnchor),
            slotView.heightAnchor.constraint(equalToConstant: DesignTokens.Height.modalRow),
        ])

        stack.setAccessibilityIdentifier("rename-session.panel")
        stack.addArrangedSubview(fieldRow.container)
        stack.addArrangedSubview(slotView)
        GlassModal.install(stack, in: panel)
    }

    /// The leading slot keeps the native search field's geometry and clear
    /// button, but shows the pencil a rename prompt needs instead of the
    /// magnifier a search prompt uses.
    private func replaceMagnifierWithPencil() {
        guard let cell = nameField.cell as? NSSearchFieldCell else { return }
        let configuration = NSImage.SymbolConfiguration(
            pointSize: DesignTokens.Font.body.pointSize,
            weight: .regular
        )
        let pencil = NSImage(
            systemSymbolName: Self.fieldGlyphSymbolName,
            accessibilityDescription: nil
        )?.withSymbolConfiguration(configuration)
        let glyph = NSButtonCell()
        glyph.image = pencil
        glyph.imagePosition = .imageOnly
        glyph.imageScaling = .scaleProportionallyDown
        glyph.isBordered = false
        glyph.bezelStyle = .regularSquare
        glyph.setButtonType(.momentaryChange)
        cell.searchButtonCell = glyph
    }

    private func updatePanelSize() {
        guard let window else { return }
        stack.layoutSubtreeIfNeeded()
        let fitting = stack.fittingSize
        guard fitting.height > 0 else { return }
        let size = NSSize(width: DesignTokens.Modal.renameWidth, height: fitting.height)
        let current = window.contentLayoutRect.size
        guard abs(current.width - size.width) > 0.5
            || abs(current.height - size.height) > 0.5
        else { return }
        window.setContentSize(size)
    }

    private func focusName() {
        guard let window else { return }
        window.makeFirstResponder(nameField)
        defaultCleared = false
        placeCaretAtEnd()
    }

    /// The caret sits after the current name, so a stray keystroke edits it
    /// instead of replacing the whole name.
    private func placeCaretAtEnd() {
        guard let editor = nameField.currentEditor() else { return }
        editor.selectedRange = NSRange(
            location: (nameField.stringValue as NSString).length,
            length: 0
        )
    }

    private func refresh() {
        let trimmed = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let previousTitle = rowTitle

        if trimmed.isEmpty {
            rowTitle = nil
            hintLabel.stringValue = Self.emptyHint
            hintLabel.isHidden = false
        } else if let refusal {
            rowTitle = nil
            hintLabel.stringValue = refusal
            hintLabel.isHidden = false
        } else if trimmed == currentName {
            // Reopening the panel before a change shows the hint, not a row
            // that renames the session to its own name.
            rowTitle = nil
            hintLabel.stringValue = Self.emptyHint
            hintLabel.isHidden = false
        } else {
            // Quote the name the way the host panel quotes its destination.
            rowTitle = "Rename session to \"\(trimmed)\""
            hintLabel.isHidden = true
        }

        if previousTitle != rowTitle {
            stack.layoutSubtreeIfNeeded()
            fieldRow.updateFillGeometry()
            scrollView.tile()
            tableView.tile()
            tableView.reloadData()
            tableView.selectRowIndexes(
                rowTitle == nil ? IndexSet() : IndexSet(integer: 0),
                byExtendingSelection: false
            )
        } else if rowTitle != nil {
            tableView.reloadData(
                forRowIndexes: IndexSet(integer: 0),
                columnIndexes: IndexSet(integer: 0)
            )
        }
        scrollView.isHidden = rowTitle == nil
        updatePanelSize()
    }

    @objc private func activateClickedRow(_ sender: Any?) {
        guard tableView.clickedRow == 0 else { return }
        activateSelected()
    }

    /// The clear button changes the field without a field-editor edit.
    @objc private func fieldChanged(_ sender: Any?) {
        refusal = nil
        refresh()
    }
}

// MARK: - Field delegate

extension RenameSessionPanel: NSSearchFieldDelegate {
    public func controlTextDidChange(_ notification: Notification) {
        refusal = nil
        refresh()
    }

    public func control(
        _ control: NSControl,
        textView: NSTextView,
        doCommandBy commandSelector: Selector
    ) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            activateSelected()
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            cancelPressed(nil)
            return true
        case #selector(NSResponder.deleteBackward(_:)):
            // The untouched default name clears in one stroke, like a
            // placeholder. Once anything else is typed, Backspace is normal.
            if !defaultCleared, nameField.stringValue == currentName {
                defaultCleared = true
                nameField.stringValue = ""
                refresh()
                return true
            }
            return false
        default:
            return false
        }
    }
}

// MARK: - Table

extension RenameSessionPanel: NSTableViewDataSource, NSTableViewDelegate {
    public func numberOfRows(in tableView: NSTableView) -> Int {
        rowTitle == nil ? 0 : 1
    }

    public func tableView(
        _ tableView: NSTableView,
        viewFor tableColumn: NSTableColumn?,
        row: Int
    ) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("RenameSessionRow")
        let view = tableView.makeView(withIdentifier: identifier, owner: nil)
            as? RenameSessionRowView ?? RenameSessionRowView()
        view.identifier = identifier
        view.configure(
            title: rowTitle ?? "",
            isSelected: true,
            highlightRadius: GlassModal.rowCornerRadius(rowHeight: DesignTokens.Height.modalRow)
        )
        return view
    }
}

// MARK: - Window and row

extension RenameSessionPanel: NSWindowDelegate {
    public func windowDidResignKey(_ notification: Notification) {
        dismiss()
    }
}

extension RenameSessionPanel {
    /// Exposed for tests: cancels as Escape does.
    @objc func cancelPressed(_ sender: Any?) {
        closePanel()
    }
}

/// The one recommendation row: `Rename to <name>` with the Return affordance
/// on the trailing edge. It reuses the host panel's selected capsule and
/// pointer tracking, so both panels read as the same surface.
private final class RenameSessionRowView: NSTableCellView {
    private let titleLabel = NSTextField(labelWithString: "")
    private let returnView = NSImageView()
    private var highlightRadius: CGFloat = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true

        titleLabel.font = DesignTokens.Font.body
        titleLabel.textColor = DesignTokens.Text.primary
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)

        let configuration = NSImage.SymbolConfiguration(
            pointSize: DesignTokens.Font.body.pointSize,
            weight: .regular
        )
        returnView.image = NSImage(
            systemSymbolName: "return",
            accessibilityDescription: nil
        )?.withSymbolConfiguration(configuration)
        returnView.contentTintColor = DesignTokens.Text.secondary
        returnView.imageScaling = .scaleProportionallyDown
        returnView.setAccessibilityHidden(true)
        returnView.translatesAutoresizingMaskIntoConstraints = false
        returnView.setContentHuggingPriority(.required, for: .horizontal)
        returnView.setContentCompressionResistancePriority(.required, for: .horizontal)
        addSubview(returnView)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(
                equalTo: leadingAnchor,
                constant: DesignTokens.Space.l
            ),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.trailingAnchor.constraint(
                lessThanOrEqualTo: returnView.leadingAnchor,
                constant: -DesignTokens.Space.s
            ),
            returnView.trailingAnchor.constraint(
                equalTo: trailingAnchor,
                constant: -DesignTokens.Space.l
            ),
            returnView.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        GlassModal.trackHover(in: self)
        setAccessibilityElement(true)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(title: String, isSelected: Bool, highlightRadius: CGFloat) {
        titleLabel.stringValue = title
        self.highlightRadius = highlightRadius
        returnView.isHidden = !isSelected
        setAccessibilityIdentifier("rename-session.row")
        setAccessibilityLabel(title)
        GlassModal.applySelection(to: self, isSelected: isSelected, radius: highlightRadius)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        GlassModal.applySelection(to: self, isSelected: true, radius: highlightRadius)
    }
}
