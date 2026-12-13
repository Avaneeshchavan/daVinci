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
            Section {
                SettingsToggle(
                    model: model,
                    flag: .developerMode,
                    title: "Enable developer mode",
                    detail: "Expose settings for development and debugging."
                )
            } header: {
                Text("Developer Mode")
            }

            SettingsSection("Experimental Features") {
                Text("This build has no experimental features.")
                    .font(Font(DesignTokens.Font.caption1))
                    .foregroundStyle(Color(nsColor: DesignTokens.Text.secondary))
            }

            SettingsSection("Configuration File") {
                DeveloperPathRow(
                    title: "Path",
                    path: displayPath(model.fileURL.path),
                    copyText: model.fileURL.path,
                    copyLabel: "Copy the configuration file path"
                )
                SettingsControlRow(
                    title: "Actions",
                    detail: "Hand edits apply live. Reload reads the file again now."
                ) {
                    HStack(spacing: DesignTokens.Space.m) {
                        Button("Open") {
                            NSWorkspace.shared.open(model.fileURL)
                        }
                        Button("Reveal in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([model.fileURL])
                        }
                        Button("Reload") {
                            model.reloadFromDisk()
                        }
                    }
                }
                DeveloperConfigStateRow(
                    error: model.externalError ?? model.saveError
                )
            }

            SettingsSection("Local Socket") {
                DeveloperPathRow(
                    title: "URL",
                    path: Self.unixSocketURL(for: socketPath),
                    copyText: Self.unixSocketURL(for: socketPath),
                    copyLabel: "Copy the local socket URL"
                )
                Text("Clients on this Mac connect here.")
                    .font(Font(DesignTokens.Font.caption1))
                    .foregroundStyle(Color(nsColor: DesignTokens.Text.secondary))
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

private struct DeveloperPathRow: View {
    let title: String
    let path: String
    let copyText: String
    let copyLabel: String

    var body: some View {
        HStack(spacing: DesignTokens.Space.l) {
            VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
                Text(title)
                    .font(Font(DesignTokens.Font.body))
                Text(verbatim: path)
                    .font(Font(DesignTokens.Font.mono))
                    .foregroundStyle(Color(nsColor: DesignTokens.Text.secondary))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            Spacer(minLength: DesignTokens.Space.l)
            SettingsCopyButton(value: copyText, label: copyLabel)
        }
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
    }
}
