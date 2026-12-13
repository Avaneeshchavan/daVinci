import AppKit
import SwiftUI

/// Notifications: where in-app toasts sit, the global activity channels, the
/// three states daVinci can detect from a program's OSC 9;4 progress report,
/// and the real system-notification authorisation. Every control writes a
/// `notifications.*` key that the app applies live, or opens the system
/// notification settings; there is no fake position, badge or sound control.
struct NotificationsPane: View {
    @ObservedObject var model: SettingsModel
    var query = ""

    @State private var permission: NotificationPermission?
    @State private var requesting = false

    private var filter: SettingsSearchFilter {
        SettingsSearchFilter(query: query, pane: .notifications)
    }

    private var showsPosition: Bool { filter.shows(.notificationPosition) }

    private var showsSystem: Bool { filter.shows(.notificationSystem) }
    private var showsBadge: Bool { filter.shows(.notificationBadge) }
    private var showsSounds: Bool { filter.shows(.notificationSounds) }
    private var showsVolume: Bool { filter.shows(.notificationVolume) }
    private var showsActivityCard: Bool {
        showsSystem || showsBadge || showsSounds || showsVolume
    }
    private var showsStates: Bool {
        filter.showsRow(["working", "failed", "done", "state", "activity"])
    }

    var body: some View {
        SettingsForm(model: model) {
            if showsPosition {
                SettingsSection("In-App Notifications") {
                    SettingsControlRow(
                        title: "Toast position",
                        detail: "Shown \(model.notifications.position.words)"
                    ) {
                        SettingsToastPositionPicker(selection: positionBinding)
                    }
                } footer: {
                    SettingsFooterNote(
                        "Connecting, failure and undo toasts all use this corner.",
                        icon: "info.circle"
                    )
                }
            }

            if showsActivityCard {
                SettingsSection(
                    "Program Activity",
                    subtitle: "How progress and status from programs is shown"
                ) {
                    if showsSystem {
                        Toggle(isOn: masterBinding(\.systemNotifications)) {
                            SettingsRowLabel(
                                "Show system notifications",
                                detail: "Post one only while daVinci is not the active app."
                            )
                        }
                        .toggleStyle(.switch)
                        SettingsControlRow(
                            title: "Notification permission",
                            detail: permissionDetail
                        ) {
                            HStack(spacing: DesignTokens.Space.s) {
                                Text(permission?.settingsLabel ?? "Checking\u{2026}")
                                    .foregroundStyle(.secondary)
                                permissionButton
                            }
                        }
                    }
                    if showsBadge {
                        Toggle(isOn: masterBinding(\.dockBadge)) {
                            SettingsRowLabel(
                                "Badge the Dock icon",
                                detail: "The number of panes waiting in an enabled state."
                            )
                        }
                        .toggleStyle(.switch)
                    }
                    if showsSounds {
                        Toggle(isOn: masterBinding(\.sounds)) {
                            SettingsRowLabel(
                                "Play sounds",
                                detail: "A state's own sound plays at this volume."
                            )
                        }
                        .toggleStyle(.switch)
                    }
                    if showsVolume {
                        SettingsControlRow(title: "Sound volume") {
                            volumeControl
                        }
                    }
                } footer: {
                    SettingsFooterNote(
                        "A bell or attention request is not reported by the daemon yet, so it has no state here.",
                        icon: "info.circle"
                    )
                }
            }

            if showsStates {
                Section {
                    ForEach(ActivityState.allCases) { state in
                        SettingsActivityRow(model: model, state: state)
                    }
                }
            }

            if filter.filtersControls, !showsPosition, !showsActivityCard, !showsStates {
                SettingsNoMatches(query: query)
            }
        }
        .task { await refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await refresh() }
        }
    }

    // MARK: - Bindings

    private var positionBinding: Binding<ToastPosition> {
        Binding(
            get: { model.notifications.position },
            set: { position in
                model.notifications.position = position
                model.commitNotifications()
            }
        )
    }

    private func masterBinding(
        _ keyPath: WritableKeyPath<NotificationPreferences, Bool>
    ) -> Binding<Bool> {
        Binding(
            get: { model.notifications[keyPath: keyPath] },
            set: { enabled in
                model.notifications[keyPath: keyPath] = enabled
                model.commitNotifications()
            }
        )
    }

    private var volumeBinding: Binding<Double> {
        Binding(
            get: { Double(model.notifications.volume) },
            set: { value in
                let volume = Int(value.rounded())
                guard volume != model.notifications.volume else { return }
                model.notifications.setVolume(volume)
                model.commitNotifications()
            }
        )
    }

    private var volumeControl: some View {
        HStack(spacing: DesignTokens.Space.s) {
            Image(systemName: "speaker.fill")
                .font(.system(size: DesignTokens.Icon.settingsTile))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            SettingsVolumeSlider(
                value: volumeBinding,
                marks: DesignTokens.SettingsNotifications.volumeMarks
            )
            .frame(
                width: DesignTokens.SettingsNotifications.volumeSliderWidth,
                height: DesignTokens.SettingsNotifications.volumeSliderHeight
            )
            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: DesignTokens.Icon.settingsTile))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }

    // MARK: - Permission

    private var permissionDetail: String {
        switch permission {
        case .allowed:
            "daVinci can post activity notices in Notification Center."
        case .denied:
            "Notices are turned off in System Settings."
        case .notDetermined:
            "macOS asks the first time daVinci needs to show a notice."
        case nil:
            "Checking\u{2026}"
        }
    }

    @ViewBuilder private var permissionButton: some View {
        if permission == .notDetermined {
            Button("Allow\u{2026}", action: request)
                .disabled(requesting)
        } else {
            Button("Open System Settings\u{2026}", action: openSystemSettings)
        }
    }

    /// The notification centre needs an app bundle; an unbundled test run
    /// shows the undecided state instead of asking.
    private func refresh() async {
        guard Bundle.main.bundleIdentifier != nil else {
            permission = .notDetermined
            return
        }
        permission = await SystemNotificationPermission().permission()
    }

    private func request() {
        guard !requesting, Bundle.main.bundleIdentifier != nil else { return }
        requesting = true
        Task {
            let result = await SystemNotificationPermission().requestPermission()
            permission = result
            requesting = false
        }
    }

    private func openSystemSettings() {
        var text = "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
        if let bundle = Bundle.main.bundleIdentifier,
           let escaped = bundle.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            text += "?id=\(escaped)"
        }
        guard let url = URL(string: text) else { return }
        NSWorkspace.shared.open(url)
    }
}

/// A state row: a 24 pt tinted circle, the state's name, a live summary of its
/// channels and a chevron to its sub-page. It pushes through the same
/// navigation history the kit's rows use, so Back and Forward include it.
private struct SettingsActivityRow: View {
    @ObservedObject var model: SettingsModel
    let state: ActivityState
    @Environment(\.settingsPush) private var push

    private var tint: NSColor {
        switch state {
        case .working: DesignTokens.Color.settingsTileBlue
        case .failed: DesignTokens.Color.settingsTileRed
        case .done: DesignTokens.Color.settingsTileGreen
        }
    }

    var body: some View {
        Button {
            push(
                SettingsSubpage(
                    id: "notifications.\(state.rawValue)",
                    title: state.title,
                    content: AnyView(
                        SettingsActivityStatePage(model: model, state: state)
                    )
                )
            )
        } label: {
            HStack(spacing: DesignTokens.Space.m) {
                Circle()
                    .fill(Color(nsColor: tint).gradient)
                    .frame(
                        width: DesignTokens.SettingsNotifications.stateGlyph,
                        height: DesignTokens.SettingsNotifications.stateGlyph
                    )
                    .overlay {
                        Image(systemName: state.symbol)
                            .font(.system(
                                size: DesignTokens.SettingsNotifications.stateSymbol,
                                weight: .semibold
                            ))
                            .foregroundStyle(.white)
                    }
                    .accessibilityHidden(true)
                SettingsRowLabel(
                    state.title,
                    detail: model.notifications.channels(for: state).summary
                )
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: DesignTokens.Icon.settingsTile))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(model.notifications.channels(for: state).summary)
        .accessibilityHint("Opens \(state.title) activity settings")
    }
}

public extension NotificationPermission {
    /// The one-line state the Settings pane shows.
    var settingsLabel: String {
        switch self {
        case .allowed: "On"
        case .denied: "Off"
        case .notDetermined: "Needs permission"
        }
    }
}
