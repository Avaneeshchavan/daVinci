import AppKit
import Combine
import Foundation
import SwiftUI

/// Developer: the real developer flag, the config file every setting writes
/// and the local socket clients use. This build has no experimental flags, so
/// the card says so instead of offering a switch that does nothing.
struct DeveloperPane: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        SettingsForm(model: model) {
            SettingsSection("Developer Mode") {
                SettingsToggle(
                    model: model,
                    flag: .developerMode,
                    title: "Enable developer mode",
                    detail: "Expose settings for development and debugging."
                )
            } footer: {
                SettingsFooterNote(
                    "Developer mode adds a Developer menu with reload, open and "
                        + "log actions, and shows the configuration actions and "
                        + "local socket below."
                )
            }

            SettingsSection("Experimental Features") {
                SettingsRowLabel("This build has no experimental features.")
            }

            SettingsSection("Configuration File") {
                SettingsPathRow(
                    title: "Path",
                    path: displayPath(model.fileURL.path),
                    copyLabel: "Copy the configuration file path"
                )
                if model.developerMode {
                    SettingsControlRow(
                        title: "Actions",
                        detail: "Hand edits apply live. Reload reads the file again now."
                    ) {
                        HStack(spacing: DesignTokens.Space.m) {
                            Button("Open") {
                                NSWorkspace.shared.open(model.fileURL)
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                            .controlSize(.regular)
                            Button("Reveal in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([model.fileURL])
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                            .controlSize(.regular)
                            Button("Reload") {
                                model.reloadFromDisk()
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                            .controlSize(.regular)
                        }
                    }
                    DeveloperConfigStateRow(
                        error: model.externalError ?? model.saveError
                    )
                }
            }

            if model.developerMode {
                SettingsSection("Local Socket") {
                    SettingsPathRow(
                        title: "URL",
                        path: Self.unixSocketURL(for: socketPath),
                        copyLabel: "Copy the local socket URL"
                    )
                } footer: {
                    SettingsFooterNote("Clients on this Mac connect here.")
                }
            }
        }
    }

    /// The daemon's socket as a URL clients can paste. The path is
    /// percent-encoded, so a profile directory with a space stays one URL.
    static func unixSocketURL(for path: String) -> String {
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        return "unix://" + encoded
    }

    private var socketPath: String {
        TerminalDaemonLocator.selectedSocketPath()
    }

    private func displayPath(_ path: String) -> String {
        (path as NSString).abbreviatingWithTildeInPath
    }
}


private struct DeveloperConfigStateRow: View {
    let error: String?

    var body: some View {
        HStack(spacing: DesignTokens.Space.s) {
            if let error {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Color(nsColor: DesignTokens.Color.settingsStatusConnecting))
                    .accessibilityHidden(true)
                Text(error)
                    .font(Font(DesignTokens.Font.caption1))
                    .foregroundStyle(Color(nsColor: DesignTokens.Text.secondary))
                    .textSelection(.enabled)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color(nsColor: DesignTokens.Text.secondary))
                    .accessibilityHidden(true)
                Text("Loaded")
                    .font(Font(DesignTokens.Font.caption1))
                    .foregroundStyle(Color(nsColor: DesignTokens.Text.secondary))
            }
            Spacer(minLength: 0)
        }
        .settingsRowChrome()
    }
}
