import AppKit
import Foundation

/// The sheet for tab rename and the other name prompts. Session rename uses
/// the anchored `RenameSessionPanel` instead.
///
/// The prompt is the shared glass modal, centred on its window: a title, a
/// field filled with the current name on the modal's capsule fill, then
/// Cancel and a default Rename button. A refused name keeps it open, shows the
/// reason and returns focus to the field with the text selected. Escape,
/// Cancel and clicking away close it without renaming.
@MainActor
final class RenameSheetViewController: NSViewController, NSTextFieldDelegate {
    /// Returns nil when the name is accepted, or the message to show when it
    /// is refused. The sheet calls it once per confirmation.
    typealias Validator = @MainActor (String) -> String?

    private let fieldLabel: String
    private let initialName: String
    private let confirmTitle: String
    private let validate: Validator

    /// The open prompt. The panel does not retain its controller.
    private static var active: RenameSheetViewController?

    private let promptTitle = NSTextField(labelWithString: "")
    private let fieldRow = GlassModalField(field: NSTextField(string: ""), identifier: "rename.field")
    private var nameField: NSTextField { fieldRow.field }
    private let errorLabel = NSTextField(labelWithString: "")
    private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    private let confirmButton = NSButton(title: "", target: nil, action: nil)

    init(
        title: String = "Rename",
        fieldLabel: String = "Name",
        initialName: String,
        confirmTitle: String = "Rename",
        validate: @escaping Validator
    ) {
        self.fieldLabel = fieldLabel
        promptTitle.stringValue = title
        self.initialName = initialName
        self.confirmTitle = confirmTitle
        self.validate = validate
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The content's measured size. The sheet window uses it before the first
    /// layout pass.
    var preferredContentSizeForSheet: NSSize {
        loadViewIfNeeded()
        view.layoutSubtreeIfNeeded()
        return view.fittingSize
    }

    /// Present the prompt centred on `parent`. The field is filled with the
    /// current name and selected, so typing replaces it.
    func present(in parent: NSWindow, title: String) {
        Self.active?.dismissSheet()
        promptTitle.stringValue = title
        let size = preferredContentSizeForSheet
        let panel = GlassModal.makePanel(title: title, size: size)
        panel.delegate = self
        GlassModal.install(view, in: panel)
        panel.setContentSize(size)
        panel.setFrameOrigin(GlassModal.centredOrigin(for: panel.frame.size, in: parent))
        parent.addChildWindow(panel, ordered: .above)
        Self.active = self
        panel.makeKeyAndOrderFront(nil)
        focusName()
    }

    // MARK: Checks

    var nameFieldForChecks: NSTextField { nameField }
    var titleForChecks: String { promptTitle.stringValue }
    var fieldFillForChecks: NSBox { fieldRow.fill }
    var errorTextForChecks: String { errorLabel.isHidden ? "" : errorLabel.stringValue }
    var confirmTitleForChecks: String { confirmButton.title }
    var cancelTitleForChecks: String { cancelButton.title }
    var confirmButtonForChecks: NSButton { confirmButton }
    var cancelButtonForChecks: NSButton { cancelButton }
    var selectedNameForChecks: String? {
        guard let editor = nameField.currentEditor() as? NSTextView else { return nil }
        let range = editor.selectedRange()
        guard range.location != NSNotFound else { return nil }
        return (nameField.stringValue as NSString).substring(with: range)
    }

    func focusNameForChecks() {
        focusName()
    }

    // MARK: View

    override func loadView() {
        promptTitle.font = DesignTokens.Font.headline
        promptTitle.textColor = DesignTokens.Text.primary
        promptTitle.alignment = .center
        promptTitle.lineBreakMode = .byTruncatingTail
        promptTitle.maximumNumberOfLines = 1
        promptTitle.setAccessibilityIdentifier("rename.title")

        nameField.font = DesignTokens.Font.body
        nameField.stringValue = initialName
        nameField.placeholderString = fieldLabel
        nameField.delegate = self
        nameField.usesSingleLineMode = true
        nameField.cell?.isScrollable = true
        nameField.cell?.wraps = false
        nameField.setAccessibilityLabel(fieldLabel)
        nameField.setAccessibilityIdentifier("rename.field")

        errorLabel.font = DesignTokens.Font.caption1
        errorLabel.textColor = DesignTokens.Text.secondary
        errorLabel.lineBreakMode = .byTruncatingTail
        errorLabel.maximumNumberOfLines = 1
        errorLabel.isHidden = true
        errorLabel.setAccessibilityLabel("Rename error")
        errorLabel.translatesAutoresizingMaskIntoConstraints = false

        confirmButton.title = confirmTitle
        confirmButton.bezelStyle = .push
        confirmButton.keyEquivalent = "\r"
        confirmButton.target = self
        confirmButton.action = #selector(confirmPressed(_:))
        confirmButton.translatesAutoresizingMaskIntoConstraints = false

        cancelButton.bezelStyle = .push
        cancelButton.keyEquivalent = "\u{1b}"
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        cancelButton.translatesAutoresizingMaskIntoConstraints = false

        let buttonRow = NSView()
        buttonRow.translatesAutoresizingMaskIntoConstraints = false
        buttonRow.addSubview(cancelButton)
        buttonRow.addSubview(confirmButton)
        NSLayoutConstraint.activate([
            confirmButton.trailingAnchor.constraint(equalTo: buttonRow.trailingAnchor),
            confirmButton.topAnchor.constraint(equalTo: buttonRow.topAnchor),
            confirmButton.bottomAnchor.constraint(equalTo: buttonRow.bottomAnchor),
            cancelButton.trailingAnchor.constraint(
                equalTo: confirmButton.leadingAnchor,
                constant: -DesignTokens.Space.m
            ),
            cancelButton.centerYAnchor.constraint(equalTo: confirmButton.centerYAnchor),
        ])

        // Narrower than the list modal, with a roomier inset so the title,
        // field and buttons read as one centred prompt.
        let stack = GlassModal.makeStack(
            width: DesignTokens.Modal.promptWidth,
            inset: DesignTokens.Space.xl
        )
        stack.spacing = DesignTokens.Space.l
        stack.setAccessibilityIdentifier("rename.panel")
        for row in [promptTitle, fieldRow.container, errorLabel, buttonRow] as [NSView] {
            stack.addArrangedSubview(row)
        }
        stack.setCustomSpacing(DesignTokens.Space.s, after: fieldRow.container)
        for row in [promptTitle, errorLabel, buttonRow] as [NSView] {
            row.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                row.leadingAnchor.constraint(
                    equalTo: stack.leadingAnchor,
                    constant: DesignTokens.Space.xl
                ),
                row.trailingAnchor.constraint(
                    equalTo: stack.trailingAnchor,
                    constant: -DesignTokens.Space.xl
                ),
            ])
        }

        view = stack
    }

    // MARK: Actions

    @objc func confirmPressed(_ sender: Any?) {
        errorLabel.isHidden = true
        let name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            showError("Type a name.")
            return
        }
        if let message = validate(name) {
            showError(message)
            return
        }
        dismissSheet()
    }

    @objc func cancelPressed(_ sender: Any?) {
        dismissSheet()
    }

    func control(
        _ control: NSControl,
        textView: NSTextView,
        doCommandBy commandSelector: Selector
    ) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            confirmPressed(nil)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            cancelPressed(nil)
            return true
        default:
            return false
        }
    }

    // MARK: Private

    private func showError(_ message: String) {
        errorLabel.stringValue = message
        errorLabel.isHidden = false
        // The idle sheet has no reason line, so grow it once to keep the
        // buttons inside the content when a name is refused.
        view.layoutSubtreeIfNeeded()
        let fitting = view.fittingSize
        if fitting.height > 0 {
            view.window?.setContentSize(fitting)
        }
        focusName()
    }

    private func focusName() {
        guard let window = view.window else { return }
        fieldRow.updateFillGeometry()
        window.makeFirstResponder(nameField)
        nameField.selectText(nil)
    }

    private func dismissSheet() {
        if Self.active === self { Self.active = nil }
        guard let window = view.window else { return }
        window.delegate = nil
        window.parent?.removeChildWindow(window)
        window.orderOut(nil)
    }
}

extension RenameSheetViewController: NSWindowDelegate {
    /// Clicking away cancels, as it does for the other glass modals.
    func windowDidResignKey(_ notification: Notification) {
        dismissSheet()
    }
}
