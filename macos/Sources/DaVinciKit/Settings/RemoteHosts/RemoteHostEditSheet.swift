import AppKit
import SwiftUI

/// One native sheet for changing a saved host or preparing a duplicate. The
/// destination is the same value the SSH transport accepts; the identity is a
/// key file path, never a key.
struct RemoteHostEditSheet: View {
    enum Mode: Equatable {
        case edit
        case duplicate
    }

    let original: SavedMachine
    let mode: Mode
    let conflicts: (SavedMachine) -> Bool
    let onSave: (SavedMachine) -> Void
    let onCancel: () -> Void

    @State private var destination: String
    @State private var identity: String
    @State private var reason: String?

    init(
        original: SavedMachine,
        mode: Mode,
        conflicts: @escaping (SavedMachine) -> Bool,
        onSave: @escaping (SavedMachine) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.original = original
        self.mode = mode
        self.conflicts = conflicts
        self.onSave = onSave
        self.onCancel = onCancel
        _destination = State(initialValue: original.host.rawValue)
        _identity = State(initialValue: original.identityFile ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.l) {
            Text(mode == .edit ? "Edit Remote Host" : "Duplicate Remote Host")
                .font(.headline)

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: DesignTokens.Space.m) {
                GridRow {
                    Text("Destination")
                        .gridColumnAlignment(.trailing)
                    TextField("user@host:port", text: $destination)
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: DesignTokens.SettingsRemoteHosts.editSheetWidth / 2)
                }
                GridRow {
                    Text("Identity file")
                        .gridColumnAlignment(.trailing)
                    TextField("From SSH config", text: $identity)
                        .textFieldStyle(.roundedBorder)
                }
            }

            Text("The destination is one SSH argument: user@host, user@host:port, or a host that ~/.ssh/config completes.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let reason {
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(DesignTokens.Space.xl)
        .frame(width: DesignTokens.SettingsRemoteHosts.editSheetWidth)
    }

    private func save() {
        let address = destination.trimmingCharacters(in: .whitespaces)
        guard let host = MachineHost(rawValue: address),
              RemoteSSHHost(host.sshDestination) != nil
        else {
            reason = "Enter a destination such as user@host or user@host:port."
            return
        }
        let key = identity.trimmingCharacters(in: .whitespaces)
        if !key.isEmpty {
            guard key.hasPrefix("/") || key.hasPrefix("~/"),
                  !key.contains("\n"), !key.contains("\"")
            else {
                reason = "The identity file must be an absolute or ~/ path."
                return
            }
        }
        let machine = SavedMachine(host: host, identityFile: key.isEmpty ? nil : key)
        guard !conflicts(machine) else {
            reason = "Another saved host uses this address."
            return
        }
        onSave(machine)
    }
}
