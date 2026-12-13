import AppKit

/// A search field drawn on a custom fill, with no bezel of its own.
///
/// A borderless `NSSearchFieldCell` lays its field editor over the whole
/// field. The editor installs the I-beam over its frame, so the clear button
/// showed the text pointer and the text lost its inset after the magnifier.
/// The cell keeps the editor inside the search text rect, stopped short of the
/// clear button, which leaves the clear button to the arrow.
@MainActor
public final class BorderlessSearchField: NSSearchField {
    public override class var cellClass: AnyClass? {
        get { BorderlessSearchFieldCell.self }
        set {}
    }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        drawsBackground = false
        // A fixed-width field scrolls with the caret, as the find bar does:
        // the newest characters stay visible and the start slides out instead
        // of the value clipping at the field's edge.
        if let cell = cell as? NSSearchFieldCell {
            cell.isScrollable = true
            cell.wraps = false
            cell.usesSingleLineMode = true
            cell.lineBreakMode = .byClipping
        }
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        nil
    }

    /// The field's area where the editor installs its I-beam, in the field's
    /// coordinates: the editor's clip view while editing, else the cell's text
    /// rect. Exposed so a check can prove the buttons stay outside it.
    public var textPointerRect: NSRect {
        if let editor = currentEditor(), let clip = editor.superview {
            return convert(clip.bounds, from: clip)
        }
        guard let cell = cell as? BorderlessSearchFieldCell else { return bounds }
        return cell.editingRect(forBounds: bounds)
    }

    /// The clear button's rect in the field's coordinates.
    public var cancelButtonRect: NSRect {
        (cell as? NSSearchFieldCell)?.cancelButtonRect(forBounds: bounds) ?? .zero
    }
}

final class BorderlessSearchFieldCell: NSSearchFieldCell {
    /// AppKit rounds the editor's clip view out to whole points, up to this
    /// much wider than the frame it is given.
    private static let clipRoundingSlack: CGFloat = 2

    /// The search text rect, ending before the clear button starts. AppKit's
    /// text rect runs a few points under the clear button's rect.
    func editingRect(forBounds bounds: NSRect) -> NSRect {
        var rect = searchTextRect(forBounds: bounds)
        let clear = cancelButtonRect(forBounds: bounds)
        let limit = clear.minX - Self.clipRoundingSlack
        if !clear.isEmpty, rect.maxX > limit {
            rect.size.width = max(0, limit - rect.minX)
        }
        return rect
    }

    override func resetCursorRect(_ cellFrame: NSRect, in controlView: NSView) {
        guard isEditable || isSelectable else { return }
        controlView.addCursorRect(editingRect(forBounds: cellFrame), cursor: .iBeam)
    }

    override func edit(
        withFrame rect: NSRect,
        in controlView: NSView,
        editor textObj: NSText,
        delegate: Any?,
        event: NSEvent?
    ) {
        super.edit(
            withFrame: editingRect(forBounds: rect),
            in: controlView,
            editor: textObj,
            delegate: delegate,
            event: event
        )
    }

    override func select(
        withFrame rect: NSRect,
        in controlView: NSView,
        editor textObj: NSText,
        delegate: Any?,
        start selStart: Int,
        length selLength: Int
    ) {
        super.select(
            withFrame: editingRect(forBounds: rect),
            in: controlView,
            editor: textObj,
            delegate: delegate,
            start: selStart,
            length: selLength
        )
    }
}
