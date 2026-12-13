import AppKit
import SwiftUI

/// One shared flag for every recorder on screen. While a recorder is active,
/// the app-wide dispatcher and the global hot keys pass events through, so
/// the chord reaches the recorder instead of firing a command.
@MainActor
enum ShortcutRecordingSession {
    private static var count = 0

    static var isActive: Bool { count > 0 }

    static func begin() {
        count += 1
    }

    static func end() {
        count = max(0, count - 1)
    }
}

/// A borderless button that shows a binding as menu glyphs (`⇧⌘D`) and
/// records the next key chord when clicked. An unbound action reads "Record
/// Shortcut" in tertiary text, so the pane stays quiet. While recording, the
/// field shows the held modifiers as they are pressed; Escape cancels and
/// Delete clears. Recording uses a local event monitor so no key reaches the
/// terminal while it runs.
struct ShortcutRecorder: NSViewRepresentable {
    let title: String
    let binding: ShortcutBinding?
    let onChange: (ShortcutBinding?) -> Void
    var onRecordingChange: ((Bool) -> Void)? = nil
    /// The live modifier text while recording, e.g. "⇧⌘"; empty otherwise.
    var onDisplayChange: ((String) -> Void)? = nil
    /// A chord that cannot be bound, so the row can show its inline message.
    var onInvalid: (() -> Void)? = nil
    /// Escape pressed while recording, so the row can clear its message.
    var onCancel: (() -> Void)? = nil
    /// Bumped by the row's clear button to stop recording before it clears.
    var stopRequests = 0

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title: "", target: context.coordinator, action: #selector(Coordinator.toggle(_:)))
        button.isBordered = false
        button.setButtonType(.pushOnPushOff)
        button.font = DesignTokens.SettingsShortcuts.recorderFont
        button.alignment = .center
        // The recorder draws its own graphite recording ring, so the system's
        // blue focus ring would double it.
        button.focusRingType = .none
        button.setContentHuggingPriority(.required, for: .horizontal)
        context.coordinator.button = button
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        let coordinator = context.coordinator
        coordinator.binding = binding
        coordinator.onChange = onChange
        coordinator.onRecordingChange = onRecordingChange
        coordinator.onDisplayChange = onDisplayChange
        coordinator.onInvalid = onInvalid
        coordinator.onCancel = onCancel
        coordinator.actionTitle = title
        coordinator.updateStopRequests(stopRequests)
        coordinator.refresh()
    }

    static func dismantleNSView(_ button: NSButton, coordinator: Coordinator) {
        coordinator.stop()
    }

    @MainActor
    final class Coordinator: NSObject {
        weak var button: NSButton?
        var binding: ShortcutBinding?
        var onChange: (ShortcutBinding?) -> Void = { _ in }
        var onRecordingChange: ((Bool) -> Void)?
        var onDisplayChange: ((String) -> Void)?
        var onInvalid: (() -> Void)?
        var onCancel: (() -> Void)?
        var actionTitle = ""
        private var monitor: Any?
        private var resignObserver: NSObjectProtocol?
        private var stopRequests = 0

        var isRecording: Bool { monitor != nil }

        @objc func toggle(_ sender: NSButton) {
            if isRecording { stop() } else { start() }
        }

        /// The row's clear button stops the recorder first, so the monitor is
        /// gone before the binding is cleared.
        func updateStopRequests(_ requests: Int) {
            guard requests != stopRequests else { return }
            stopRequests = requests
            stop()
        }

        func refresh() {
            guard let button else { return }
            let text = ShortcutRecorderDisplay.title(for: binding, isRecording: isRecording)
            let color = binding == nil || isRecording
                ? NSColor.tertiaryLabelColor
                : NSColor.labelColor
            button.attributedTitle = NSAttributedString(
                string: text,
                attributes: [
                    .font: DesignTokens.SettingsShortcuts.recorderFont,
                    .foregroundColor: color,
                ]
            )
            button.state = isRecording ? .on : .off
            button.setAccessibilityLabel("\(actionTitle) shortcut")
            button.setAccessibilityValue(
                isRecording ? "Recording" : (binding?.description ?? "none")
            )
            button.toolTip = isRecording
                ? "Press a key chord. Escape cancels, Delete clears."
                : "Click to record a shortcut"
        }

        private func start() {
            guard monitor == nil else { return }
            ShortcutRecordingSession.begin()
            monitor = NSEvent.addLocalMonitorForEvents(
                matching: [.keyDown, .flagsChanged]
            ) { [weak self] event in
                guard let self else { return event }
                return self.handle(event) ? nil : event
            }
            if let window = button?.window {
                resignObserver = NotificationCenter.default.addObserver(
                    forName: NSWindow.didResignKeyNotification,
                    object: window,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated { self?.stop() }
                }
            }
            refresh()
            onDisplayChange?("")
            onRecordingChange?(true)
        }

        func stop() {
            let wasRecording = isRecording
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
            resignObserver = nil
            refresh()
            if wasRecording {
                ShortcutRecordingSession.end()
                onDisplayChange?("")
                onRecordingChange?(false)
            }
        }

        /// True when the event was consumed.
        func handle(_ event: NSEvent) -> Bool {
            if event.type == .flagsChanged {
                onDisplayChange?(
                    ShortcutRecorderDisplay.heldModifiers(for: event.modifierFlags)
                )
                return true
            }
            let chord = ShortcutBinding(event: event)
            switch ShortcutRecording.outcome(for: chord) {
            case .cancel:
                stop()
                onCancel?()
            case .clear:
                stop()
                onChange(nil)
            case .record(let recorded):
                stop()
                onChange(recorded)
            case .reject:
                onInvalid?()
            }
            return true
        }
    }
}

/// The recorder's visible text, kept apart from the button so it is testable
/// without events.
public enum ShortcutRecorderDisplay {
    /// The inline message under an action whose chord cannot be bound. It is
    /// our own sentence and names the modifiers the app accepts.
    public static let invalidChordMessage =
        "Hold \u{21E7}, \u{2318}, or \u{2325} with a key that types a character."

    public static func title(for binding: ShortcutBinding?, isRecording: Bool) -> String {
        if isRecording { return "" }
        guard let binding else { return "Record Shortcut" }
        let modifiers = ShortcutModifiers.displayOrder
            .filter { binding.modifiers.contains($0.0) }
            .map(\.1)
        return (modifiers + [binding.key.display]).joined(separator: " ")
    }

    /// The modifier glyphs held right now, in menu order, for the recording
    /// field. Pure so it can be tested without an event.
    public static func heldModifiers(for flags: NSEvent.ModifierFlags) -> String {
        let mask = flags.intersection(.deviceIndependentFlagsMask)
        var modifiers: ShortcutModifiers = []
        if mask.contains(.control) { modifiers.insert(.control) }
        if mask.contains(.option) { modifiers.insert(.option) }
        if mask.contains(.shift) { modifiers.insert(.shift) }
        if mask.contains(.command) { modifiers.insert(.command) }
        return ShortcutModifiers.displayOrder
            .filter { modifiers.contains($0.0) }
            .map(\.1)
            .joined()
    }
}

/// What a key chord means while a recorder is listening. Kept apart from the
/// button so the rules are testable without events.
public enum ShortcutRecording: Equatable {
    case cancel
    case clear
    case record(ShortcutBinding)
    case reject

    public static func outcome(for chord: ShortcutBinding?) -> ShortcutRecording {
        guard let chord else { return .reject }
        if chord.modifiers.isEmpty {
            switch chord.key {
            case .escape: return .cancel
            case .delete, .forwardDelete: return .clear
            default: return chord.key.isFunctionKey ? .record(chord) : .reject
            }
        }
        return chord.isValid ? .record(chord) : .reject
    }
}
