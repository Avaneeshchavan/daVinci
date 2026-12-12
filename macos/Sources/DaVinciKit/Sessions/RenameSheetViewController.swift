import AppKit
import Foundation

/// One native rename sheet for sessions, tabs and the other name prompts.
///
/// The sheet is a modal `NSViewController` with a standard `NSGridView` form:
/// a label, a field filled with the current name, then Cancel and a default
/// Rename button. A refused name keeps the sheet open, shows the reason and
/// returns focus to the field with the text selected.
@MainActor
final class RenameSheetViewController: NSViewController, NSTextFieldDelegate {
    /// Returns nil when the name is accepted, or the message to show when it
    /// is refused. The sheet calls it once per confirmation.
    typealias Validator = @MainActor (String) -> String?

    private let fieldLabel: String
    private let initialName: String
    private let confirmTitle: String
    private let validate: Validator

    private let nameField = NSTextField(string: "")
    private let errorLabel = NSTextField(labelWithString: "")
    private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    private let confirmButton = NSButton(title: "", target: nil, action: nil)

    init(
        fieldLabel: String = "Name",
        initialName: String,
        confirmTitle: String = "Rename",
        validate: @escaping Validator
    ) {
        self.fieldLabel = fieldLabel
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

    /// Present the sheet on `parent`. The field is filled with the current
    /// name and selected, so typing replaces it.
    func present(in parent: NSWindow, title: String) {
        let size = preferredContentSizeForSheet
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.contentViewController = self
        parent.beginSheet(window)
        focusName()
    }

    // MARK: Checks

    var nameFieldForChecks: NSTextField { nameField }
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
        let content = NSView()

        let label = NSTextField(labelWithString: fieldLabel)
        label.font = DesignTokens.Font.body
        label.textColor = DesignTokens.Text.primary
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)

        nameField.font = DesignTokens.Font.body
        nameField.stringValue = initialName
        nameField.delegate = self
        nameField.setAccessibilityLabel(fieldLabel)
        nameField.widthAnchor.constraint(
            equalToConstant: DesignTokens.Size.dialogFieldWidth
        ).isActive = true

        let grid = NSGridView(views: [[label, nameField]])
        grid.rowSpacing = DesignTokens.Space.m
        grid.columnSpacing = DesignTokens.Space.m
        grid.column(at: 0).xPlacement = .trailing
        grid.row(at: 0).yPlacement = .center
        grid.translatesAutoresizingMaskIntoConstraints = false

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

        let stack = NSStackView(views: [grid, errorLabel, buttonRow])
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = DesignTokens.Space.m
        stack.edgeInsets = NSEdgeInsets(
            top: DesignTokens.Space.xxl,
            left: DesignTokens.Space.xxl,
            bottom: DesignTokens.Space.xxl,
            right: DesignTokens.Space.xxl
        )
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])

        view = content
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
        window.makeFirstResponder(nameField)
        nameField.selectText(nil)
    }

    private func dismissSheet() {
        guard let window = view.window else { return }
        if let parent = window.sheetParent {
            parent.endSheet(window)
        } else {
            window.orderOut(nil)
        }
    }
}
