import AppKit

/// The one floating glass modal that quick connect, the command palette and
/// the rename prompt share: a borderless key panel whose whole content is a
/// `GlassSurface`, a capsule field on a quiet system fill, and rows whose
/// selection is a concentric `Fill.selected` capsule.
///
/// Each caller composes its own content from these parts, so the panels keep
/// one geometry and one material without a shared view subclass.
@MainActor
public enum GlassModal {
    /// The panel padding: the inset of the field and of every row from the
    /// panel's edge. Field and rows share it, so their edges line up.
    public static var contentInset: CGFloat { DesignTokens.Space.m }

    /// The field row's height, which its fill spans.
    public static var fieldHeight: CGFloat { DesignTokens.Height.modalField }

    /// The outer radius: the field's half-height plus the panel padding, so
    /// the panel's corner and the field's capsule stay concentric.
    public static var outerCornerRadius: CGFloat { fieldHeight / 2 + contentInset }

    /// The selected row's corner radius, concentric with the panel's corner.
    /// A row shorter than twice that radius is capped at its half-height, so
    /// the fill stays a capsule.
    public static func rowCornerRadius(rowHeight: CGFloat) -> CGFloat {
        min(outerCornerRadius - contentInset, rowHeight / 2)
    }

    /// A borderless, clear, shadowed floating panel that can take key status
    /// for its field and hides when the app deactivates.
    public static func makePanel(title: String, size: NSSize) -> NSPanel {
        let panel = GlassModalWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.title = title
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return panel
    }

    /// Wraps `content` in the panel's glass with the shared outer radius and
    /// installs it as the panel's whole content.
    @discardableResult
    public static func install(_ content: NSView, in panel: NSWindow) -> NSView {
        let surface = GlassSurface.makePanel(
            content: content,
            cornerRadius: outerCornerRadius,
            cornerCurve: .continuous
        )
        // A borderless window computes its shadow from the content's alpha.
        // The glass is rounded, but the window's frame is not, so a stale or
        // rectangular shadow can show as a square ring around the modal. Keep
        // the content clipped to the same radius and refresh the shadow.
        surface.wantsLayer = true
        surface.layer?.cornerRadius = outerCornerRadius
        surface.layer?.cornerCurve = .continuous
        surface.layer?.masksToBounds = true
        panel.contentView = surface
        panel.invalidateShadow()
        return surface
    }

    /// A vertical stack padded by `contentInset` (or `inset`) on every side
    /// and fixed to `width`.
    public static func makeStack(width: CGFloat, inset: CGFloat? = nil) -> NSStackView {
        let padding = inset ?? contentInset
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .width
        stack.distribution = .fill
        stack.spacing = DesignTokens.Space.m
        stack.edgeInsets = NSEdgeInsets(
            top: padding,
            left: padding,
            bottom: padding,
            right: padding
        )
        stack.widthAnchor.constraint(equalToConstant: width).isActive = true
        return stack
    }

    /// Top centre of `anchor`, `topOffset` below its titlebar and toolbar.
    public static func origin(
        for size: NSSize,
        below anchor: NSWindow,
        topOffset: CGFloat = DesignTokens.Modal.topOffset
    ) -> NSPoint {
        let frame = anchor.frame
        let contentTop = frame.minY + anchor.contentLayoutRect.maxY
        return NSPoint(
            x: (frame.midX - size.width / 2).rounded(),
            y: (contentTop - topOffset - size.height).rounded()
        )
    }

    /// The centre of `anchor`'s content area.
    public static func centredOrigin(for size: NSSize, in anchor: NSWindow) -> NSPoint {
        let frame = anchor.frame
        let content = anchor.contentLayoutRect
        return NSPoint(
            x: (frame.midX - size.width / 2).rounded(),
            y: (frame.minY + content.midY - size.height / 2).rounded()
        )
    }

    /// A one-column, headerless list that draws no selection of its own; the
    /// row views paint the shared selection fill.
    public static func configureList(
        _ tableView: NSTableView,
        in scrollView: NSScrollView,
        rowHeight: CGFloat,
        identifier: String
    ) {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.style = .plain
        tableView.rowHeight = rowHeight
        tableView.intercellSpacing = .zero
        tableView.backgroundColor = .clear
        tableView.selectionHighlightStyle = .none
        tableView.refusesFirstResponder = true
        tableView.focusRingType = .none

        scrollView.documentView = tableView
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
    }

    /// Paints or clears the shared selection capsule on a row view. The
    /// dynamic fill resolves in the row's own appearance.
    public static func applySelection(to view: NSView, isSelected: Bool, radius: CGFloat) {
        view.wantsLayer = true
        view.layer?.cornerRadius = radius
        view.layer?.cornerCurve = .continuous
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            view.layer?.backgroundColor = isSelected
                ? DesignTokens.Fill.selected.cgColor
                : NSColor.clear.cgColor
        }
    }

    /// A tracking area that reports pointer entry, so hover selects a row as
    /// a macOS menu does.
    public static func trackHover(in view: NSView) {
        view.addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                owner: view,
                userInfo: nil
            )
        )
    }
}

/// The modal's field row: a borderless control centred on a capsule of the
/// quiet system fill that spans the whole row. The fill is a system box, so
/// its dynamic colour resolves in the appearance it is drawn in, and no
/// control bezel or text background draws behind the text.
@MainActor
public final class GlassModalField<Field: NSTextField> {
    public let container = NSView()
    public let fill = NSBox()
    public let field: Field

    public init(field: Field, identifier: String) {
        self.field = field
        field.focusRingType = .none
        field.isBordered = false
        field.drawsBackground = false
        field.translatesAutoresizingMaskIntoConstraints = false

        fill.boxType = .custom
        fill.titlePosition = .noTitle
        fill.borderWidth = 0
        fill.fillColor = DesignTokens.Fill.field
        fill.cornerRadius = GlassModal.fieldHeight / 2
        fill.translatesAutoresizingMaskIntoConstraints = false
        fill.setAccessibilityElement(false)
        fill.setAccessibilityIdentifier("\(identifier).fill")

        // Auto Layout aligns a view's alignment rect, and a search field's is
        // inside its visible frame. Offset the constraints by those insets so
        // the field's visible frame spans the row. A plain text field has no
        // magnifier, so it takes the field's own text inset instead.
        container.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(fill)
        container.addSubview(field)
        let insets = field.alignmentRectInsets
        let textInset = field is NSSearchField ? 0 : DesignTokens.Space.l
        NSLayoutConstraint.activate([
            fill.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            fill.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            fill.topAnchor.constraint(equalTo: container.topAnchor),
            fill.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            field.leadingAnchor.constraint(
                equalTo: container.leadingAnchor,
                constant: insets.left + textInset
            ),
            field.trailingAnchor.constraint(
                equalTo: container.trailingAnchor,
                constant: -(insets.right + textInset)
            ),
            field.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            container.heightAnchor.constraint(equalToConstant: GlassModal.fieldHeight),
        ])
    }

    /// Keeps the fill's ends a half-height capsule of the row it fills.
    public func updateFillGeometry() {
        let height = container.bounds.height > 0
            ? container.bounds.height
            : GlassModal.fieldHeight
        let radius = height / 2
        if abs(fill.cornerRadius - radius) > 0.01 {
            fill.cornerRadius = radius
        }
    }
}

/// Borderless panels refuse key status by default; the modal needs it for its
/// field.
final class GlassModalWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // The shadow is derived from the rounded glass; recompute it once the
    // frame and content are final so a rectangular ring never survives.
    override func orderFront(_ sender: Any?) {
        super.orderFront(sender)
        invalidateShadow()
    }

    override func makeKeyAndOrderFront(_ sender: Any?) {
        super.makeKeyAndOrderFront(sender)
        invalidateShadow()
    }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(frameRect, display: flag)
        invalidateShadow()
    }
}
