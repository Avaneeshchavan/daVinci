import AppKit
import Foundation

/// Supplies retained rows to the find bar. `findContentVersion` must change
/// only when the row snapshot changes, so a caller can poll it every frame
/// without rebuilding or restarting the search.
@MainActor
public protocol FindContentSource: AnyObject {
    var findContentVersion: UInt64 { get }
    func findContentLines() -> [FindLine]
}

/// A search field that reports cancel and submit before the default AppKit
/// handling, so Escape closes the bar and Return moves between matches.
///
/// It has no bezel, fill, focus ring, magnifier or clear button: the bar's
/// capsule is the field's one visible shape, and the bar's close button is
/// the only ×. Without the two cell buttons the field editor spans the whole
/// field, so the text keeps its inset and the I-beam covers only the text.
final class FindSearchField: NSSearchField {
    var onCancel: (() -> Void)?
    /// The Bool is true when the user asked for the previous match.
    var onSubmit: ((Bool) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        isBezeled = false
        drawsBackground = false
        focusRingType = .none
        if let cell = cell as? NSSearchFieldCell {
            cell.searchButtonCell = nil
            cell.cancelButtonCell = nil
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    override func keyDown(with event: NSEvent) {
        // Return commits marked text first; the field editor must keep the
        // key while an input method still owns it.
        let committedByInputMethod = (currentEditor() as? NSTextView)?.hasMarkedText() == true
        // Caps Lock, Fn and the numeric-pad bit do not change the command;
        // Command, Control and Option keep the key for AppKit.
        let commandModifiers = event.modifierFlags.intersection([.command, .control, .option])
        let isPlainOrShift = commandModifiers.isEmpty
        if !committedByInputMethod,
           isPlainOrShift,
           event.keyCode == 36 || event.keyCode == 76 {
            onSubmit?(event.modifierFlags.contains(.shift))
            return
        }
        super.keyDown(with: event)
    }
}

/// Owns the find bar overlay and drives `FindSession` on the main run loop a
/// few milliseconds at a time. Typing updates are immediate; scanning happens
/// only in `tick` and `searchStep`.
@MainActor
public final class FindBarController: NSObject, NSSearchFieldDelegate {
    public private(set) var session: FindSession
    public private(set) var isVisible = false

    /// Called after every search step and selection change. The view maps
    /// `session.matches` to its own rows and draws highlights.
    public var onHighlightsChanged: ((FindSession) -> Void)?

    private weak var source: (any FindContentSource)?
    private let host: NSView
    private let bar: NSView
    private let barContent: NSView
    private let stack = NSStackView()
    private let searchField = FindSearchField(frame: .zero)
    private let countLabel = NSTextField(labelWithString: "")
    private let previousButton = FindBarController.symbolButton("chevron.up", label: "Previous match")
    private let nextButton = FindBarController.symbolButton("chevron.down", label: "Next match")
    private let closeButton = FindBarController.symbolButton("xmark", label: "Close find")
    private var loadedVersion: UInt64?
    nonisolated(unsafe) private var timer: Timer?

    public init(
        host: NSView,
        source: (any FindContentSource)?,
        session: FindSession = FindSession()
    ) {
        self.host = host
        self.source = source
        self.session = session
        let content = NSView()
        self.barContent = content
        // A floating panel's glass, so the bar keeps the system's liquid
        // sheen instead of frosting only the window's own content.
        self.bar = GlassSurface.makePanel(
            content: content,
            cornerRadius: DesignTokens.Radius.capsule(height: DesignTokens.Find.barHeight),
            interactive: true
        )
        super.init()
        buildBar()
    }

    deinit {
        timer?.invalidate()
    }

    /// The bar itself. Tests inspect the hierarchy through this view.
    public var barView: NSView { bar }

    /// The content the glass wraps, for the hierarchy checks.
    var glassContent: NSView { barContent }

    var searchFieldForChecks: NSSearchField { searchField }
    var countLabelForChecks: NSTextField { countLabel }
    var previousButtonForChecks: NSButton { previousButton }
    var nextButtonForChecks: NSButton { nextButton }
    var closeButtonForChecks: NSButton { closeButton }
    /// The controls in their visible leading-to-trailing order.
    var controlOrderForChecks: [NSView] { stack.arrangedSubviews }

    public var countText: String { countLabel.stringValue }

    /// True while the query has at least one match in the retained content.
    public var hasMatches: Bool { !session.matches.isEmpty }

    public func show() {
        if isVisible {
            searchField.selectText(nil)
            return
        }
        isVisible = true
        host.addSubview(bar)
        installConstraints()
        host.layoutSubtreeIfNeeded()
        OverlayTransition.appear(bar, offset: host.isFlipped ? -8 : 8)
        refreshContent()
        searchField.selectText(nil)
        host.window?.makeFirstResponder(searchField)
        if session.isSearching {
            startTimer()
        }
        updateUI()
        onHighlightsChanged?(session)
    }

    public func hide() {
        guard isVisible else { return }
        isVisible = false
        stopTimer()
        OverlayTransition.disappear(bar, offset: host.isFlipped ? -8 : 8)
        bar.removeFromSuperview()
        session.clear()
        countLabel.stringValue = ""
        updateUI()
        onHighlightsChanged?(session)
    }

    public func toggle() {
        isVisible ? hide() : show()
    }

    /// Responder-chain entry for the Edit > Find menu item.
    @objc public func showFind(_ sender: Any?) {
        toggle()
    }

    public func setQuery(_ value: String) {
        searchField.stringValue = value
        queryChanged()
    }

    /// Run one search slice and refresh the bar. Public so a test or a
    /// view-driven run loop can bound the work without a wall-clock timer.
    @discardableResult
    public func searchStep(budgetSeconds: Double = 0.004) -> Bool {
        refreshContent()
        let searching = session.searchStep(budgetSeconds: budgetSeconds)
        updateUI()
        onHighlightsChanged?(session)
        if !searching {
            stopTimer()
        }
        return searching
    }

    /// Tell the bar that the pane produced a newer content snapshot. The
    /// session resumes from its scanned prefix; a fresh query restarts the
    /// scan and the timer starts again only while rows remain.
    public func contentDidChange() {
        refreshContent()
        updateUI()
        onHighlightsChanged?(session)
    }

    @discardableResult
    public func nextMatch() -> FindMatch? {
        let match = session.next()
        updateUI()
        onHighlightsChanged?(session)
        return match
    }

    @discardableResult
    public func previousMatch() -> FindMatch? {
        let match = session.previous()
        updateUI()
        onHighlightsChanged?(session)
        return match
    }

    private func buildBar() {
        bar.translatesAutoresizingMaskIntoConstraints = false
        searchField.controlSize = .regular
        searchField.font = DesignTokens.Font.body

        searchField.placeholderString = "Find"
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        searchField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        searchField.setAccessibilityLabel("Find in terminal")
        searchField.onCancel = { [weak self] in self?.hide() }
        searchField.onSubmit = { [weak self] backward in
            if backward {
                self?.previousMatch()
            } else {
                self?.nextMatch()
            }
        }

        // A fixed-width field scrolls with the caret: old text slides out on
        // the left and the newest characters stay visible.
        if let cell = searchField.cell as? NSSearchFieldCell {
            cell.isScrollable = true
            cell.wraps = false
            cell.usesSingleLineMode = true
            cell.lineBreakMode = .byClipping
        }
        countLabel.translatesAutoresizingMaskIntoConstraints = false
        countLabel.font = DesignTokens.Font.findCount
        countLabel.textColor = DesignTokens.Text.secondary
        countLabel.setContentHuggingPriority(.required, for: .horizontal)
        // The count keeps one width in every phase, so the centred bar does
        // not shift as the number of digits changes.
        countLabel.alignment = .left
        countLabel.widthAnchor.constraint(equalToConstant: DesignTokens.Find.countWidth).isActive = true
        countLabel.setAccessibilityLabel("Find result count")

        configure(button: previousButton, action: #selector(previousPressed(_:)))
        configure(button: nextButton, action: #selector(nextPressed(_:)))
        configure(button: closeButton, action: #selector(closePressed(_:)))

        for view in [searchField, countLabel, previousButton, nextButton, closeButton] {
            stack.addArrangedSubview(view)
        }
        stack.orientation = .horizontal
        stack.alignment = .centerY
        // The three buttons share one pitch; the count sits a step further
        // from the chevrons so it reads as part of the field.
        stack.spacing = DesignTokens.Space.xxs
        stack.setCustomSpacing(DesignTokens.Space.m, after: searchField)
        stack.setCustomSpacing(DesignTokens.Space.xxs, after: countLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        barContent.addSubview(stack)
        NSLayoutConstraint.activate([
            barContent.heightAnchor.constraint(equalToConstant: DesignTokens.Find.barHeight),
            // The capsule's leading curve needs the wider inset; the trailing
            // button's own hover bezel supplies the rest on that side.
            stack.leadingAnchor.constraint(
                equalTo: barContent.leadingAnchor,
                constant: DesignTokens.Space.l
            ),
            stack.trailingAnchor.constraint(
                equalTo: barContent.trailingAnchor,
                constant: -DesignTokens.Space.s
            ),
            stack.centerYAnchor.constraint(equalTo: barContent.centerYAnchor),
            searchField.widthAnchor.constraint(
                greaterThanOrEqualToConstant: DesignTokens.Find.fieldMinWidth
            ),
        ])
    }

    private static func symbolButton(_ symbol: String, label: String) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label) ?? NSImage()
        let button = NSButton(image: image, target: nil, action: nil)
        button.title = ""
        // The accessory-bar bezel is the system's hover and press feedback:
        // it stays invisible until the pointer is inside the button.
        button.isBordered = true
        button.bezelStyle = .accessoryBarAction
        button.showsBorderOnlyWhileMouseInside = true
        button.controlSize = .small
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            button.borderShape = .circle
        }
        #endif
        button.widthAnchor.constraint(equalToConstant: DesignTokens.Find.controlSize).isActive = true
        button.heightAnchor.constraint(equalToConstant: DesignTokens.Find.controlSize).isActive = true
        button.symbolConfiguration = .init(
            pointSize: DesignTokens.Icon.findBarControl,
            weight: .semibold
        )
        button.contentTintColor = DesignTokens.Text.secondary
        button.toolTip = label
        button.setAccessibilityLabel(label)
        return button
    }

    private func configure(button: NSButton, action: Selector) {
        button.target = self
        button.action = action
        button.translatesAutoresizingMaskIntoConstraints = false
    }

    private func installConstraints() {
        NSLayoutConstraint.activate([
            // A compact floating bar in the top trailing corner keeps the
            // first rows of output readable.
            bar.leadingAnchor.constraint(
                greaterThanOrEqualTo: host.leadingAnchor,
                constant: DesignTokens.Space.m
            ),
            bar.trailingAnchor.constraint(
                equalTo: host.trailingAnchor,
                constant: -DesignTokens.Space.m
            ),
            bar.topAnchor.constraint(equalTo: host.topAnchor, constant: DesignTokens.Space.m),
            bar.widthAnchor.constraint(equalToConstant: DesignTokens.Find.barWidth),
        ])
    }

    private func refreshContent() {
        guard let source else { return }
        let version = source.findContentVersion
        guard version != loadedVersion else { return }
        loadedVersion = version
        session.setContent(source.findContentLines(), version: version)
        if session.isSearching {
            startTimer()
        } else {
            stopTimer()
        }
    }

    private func queryChanged() {
        session.update(query: searchField.stringValue)
        refreshContent()
        updateUI()
        onHighlightsChanged?(session)
        if session.isSearching {
            startTimer()
        } else {
            stopTimer()
        }
    }

    private func startTimer() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                _ = self?.searchStep(budgetSeconds: 0.004)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func updateUI() {
        let total = session.matchCount
        let position = session.currentIndex.map { $0 + 1 } ?? 0
        if session.query.isEmpty || total == 0 {
            countLabel.stringValue = "0/0"
        } else if case .searching = session.phase {
            countLabel.stringValue = "\(position)/\(total)…"
        } else {
            countLabel.stringValue = "\(max(1, position))/\(total)"
        }
        let hasMatches = !session.matches.isEmpty
        previousButton.isEnabled = hasMatches
        nextButton.isEnabled = hasMatches
    }

    @objc private func previousPressed(_ sender: Any?) {
        previousMatch()
        focusField()
    }

    @objc private func nextPressed(_ sender: Any?) {
        nextMatch()
        focusField()
    }

    @objc private func closePressed(_ sender: Any?) {
        hide()
    }

    /// A pointer click on a find control never takes typing away from the
    /// field, so Return keeps meaning Next.
    private func focusField() {
        host.window?.makeFirstResponder(searchField)
    }

    public func controlTextDidChange(_ notification: Notification) {
        queryChanged()
    }

    public func control(
        _ control: NSControl,
        textView: NSTextView,
        doCommandBy commandSelector: Selector
    ) -> Bool {
        // The field editor handles Escape's cancel command here when the
        // search field itself never receives the key event.
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            hide()
            return true
        }
        return false
    }
}
