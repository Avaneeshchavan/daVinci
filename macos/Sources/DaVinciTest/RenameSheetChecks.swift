import AppKit
@testable import DaVinciKit
import Foundation

@MainActor
enum RenameSheetChecks {
    static func run(_ check: (String, Bool) -> Void) {
        layoutChecks(check)
        emptyChecks(check)
        validationChecks(check)
        sheetChecks(check)
    }

    /// A key window for the field editor without a sheet or a visible frame.
    private static func hostWindow(for controller: NSViewController) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 180),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = controller
        window.makeKeyAndOrderFront(nil)
        controller.view.layoutSubtreeIfNeeded()
        return window
    }

    private static func layoutChecks(_ check: (String, Bool) -> Void) {
        var confirmed: [String] = []
        let sheet = RenameSheetViewController(initialName: "orion") { name in
            confirmed.append(name)
            return nil
        }
        let window = hostWindow(for: sheet)
        defer { window.orderOut(nil) }

        check(
            "rename: the field starts with the current name",
            sheet.nameFieldForChecks.stringValue == "orion"
        )
        check(
            "rename: the buttons read Cancel and Rename",
            sheet.cancelTitleForChecks == "Cancel"
                && sheet.confirmTitleForChecks == "Rename"
        )
        check(
            "rename: Rename is the default Return button",
            sheet.confirmButtonForChecks.keyEquivalent == "\r"
        )
        check(
            "rename: Cancel takes Escape",
            sheet.cancelButtonForChecks.keyEquivalent == "\u{1b}"
        )
        let cancel = sheet.cancelButtonForChecks
        let confirm = sheet.confirmButtonForChecks
        let cancelFrame = cancel.convert(cancel.bounds, to: sheet.view)
        let confirmFrame = confirm.convert(confirm.bounds, to: sheet.view)
        check(
            "rename: Cancel sits left of Rename, right-aligned",
            cancelFrame.midX < confirmFrame.midX
                && confirmFrame.maxX <= sheet.view.bounds.maxX
                && sheet.view.bounds.maxX - confirmFrame.maxX <= 20.5
        )
        check(
            "rename: the sheet is not empty before a name is typed",
            confirmed.isEmpty
        )
    }

    private static func emptyChecks(_ check: (String, Bool) -> Void) {
        var confirmed: [String] = []
        let sheet = RenameSheetViewController(initialName: "orion") { name in
            confirmed.append(name)
            return nil
        }
        let window = hostWindow(for: sheet)
        defer { window.orderOut(nil) }

        sheet.focusNameForChecks()
        check(
            "rename: the current name starts selected",
            sheet.selectedNameForChecks == "orion"
        )

        sheet.nameFieldForChecks.stringValue = "   "
        sheet.confirmPressed(nil)
        check(
            "rename: an empty name is refused",
            confirmed.isEmpty && sheet.errorTextForChecks == "Type a name."
        )
        check(
            "rename: a refused empty name keeps the field focused",
            window.firstResponder === sheet.nameFieldForChecks.currentEditor()
                && sheet.selectedNameForChecks == "   "
        )
        sheet.view.layoutSubtreeIfNeeded()
        let confirm = sheet.confirmButtonForChecks
        check(
            "rename: a refused name keeps the buttons inside the sheet",
            sheet.view.bounds.contains(confirm.convert(confirm.bounds, to: sheet.view))
        )

        sheet.nameFieldForChecks.stringValue = "lyra"
        sheet.confirmPressed(nil)
        check(
            "rename: a valid name is confirmed once",
            confirmed == ["lyra"]
        )
    }

    private static func validationChecks(_ check: (String, Bool) -> Void) {
        var confirmed: [String] = []
        let sheet = RenameSheetViewController(initialName: "orion") { name in
            confirmed.append(name)
            return name == "taken" ? "That name is already in use." : nil
        }
        let window = hostWindow(for: sheet)
        defer { window.orderOut(nil) }

        sheet.nameFieldForChecks.stringValue = "taken"
        sheet.confirmPressed(nil)
        check(
            "rename: a refused name shows the reason and stays open",
            confirmed == ["taken"]
                && sheet.errorTextForChecks == "That name is already in use."
        )

        sheet.nameFieldForChecks.stringValue = "vega"
        sheet.confirmPressed(nil)
        check(
            "rename: the second valid name is accepted",
            confirmed == ["taken", "vega"]
        )
    }

    private static func sheetChecks(_ check: (String, Bool) -> Void) {
        let parent = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 320),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let sheet = RenameSheetViewController(initialName: "andromeda") { _ in nil }
        sheet.present(in: parent, title: "Rename Session")
        sheet.view.layoutSubtreeIfNeeded()
        let prompt = sheet.view.window

        check(
            "rename: presenting attaches one glass prompt to the window",
            parent.childWindows?.count == 1 && parent.childWindows?.first === prompt
        )
        check(
            "rename: the prompt is a borderless clear panel",
            prompt.map {
                !$0.styleMask.contains(.titled) && !$0.isOpaque && $0.backgroundColor == .clear
            } == true
        )
        check(
            "rename: the prompt shows its title",
            sheet.titleForChecks == "Rename Session" && prompt?.title == "Rename Session"
        )
        check(
            "rename: the prompt is narrower than the list modal",
            abs(sheet.view.frame.width - DesignTokens.Modal.promptWidth) <= 0.5
                && DesignTokens.Modal.promptWidth < DesignTokens.Modal.width
        )
        if let prompt {
            let centre = NSPoint(x: prompt.frame.midX, y: prompt.frame.midY)
            let content = parent.contentLayoutRect
            check(
                "rename: the prompt is centred on its window",
                abs(centre.x - parent.frame.midX) <= 1
                    && abs(centre.y - (parent.frame.minY + content.midY)) <= 1
            )
        }
        let field = sheet.nameFieldForChecks
        check(
            "rename: the field draws no bezel or background of its own",
            !field.isBordered && !field.drawsBackground
                && sheet.fieldFillForChecks.fillColor == DesignTokens.Fill.field
        )
        check(
            "rename: presentation selects the current name",
            sheet.selectedNameForChecks == "andromeda"
        )
        sheet.cancelPressed(nil)
        check(
            "rename: Cancel closes the prompt",
            parent.childWindows?.isEmpty != false && prompt?.isVisible != true
        )
    }
}
