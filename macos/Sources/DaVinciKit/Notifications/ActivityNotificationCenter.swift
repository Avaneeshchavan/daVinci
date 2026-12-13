import AppKit
import Foundation
import Workspace

/// Routes the activity daVinci can detect into its channels: a system
/// notification, the Dock badge and a sound. The daemon reports a program's
/// OSC 9;4 progress through `pane.info`; that is the one live source, so the
/// state is Working while the report is present, Failed while it reports an
/// error, and Done when a report that lasted the command threshold clears.
///
/// The centre owns the per-pane state, so every channel reads one table and
/// the badge count is the number of panes in a badged state. It is
/// `@MainActor` because the Dock tile, the notification centre and `NSSound`
/// are; the routing table itself lives in `ActivityRouting` and is pure.
@MainActor
public final class ActivityNotificationCenter {
    public static let shared = ActivityNotificationCenter(observesActivation: true)

    /// When a program's progress report has to have lasted before its end is
    /// Done. It is the same ten seconds the finished-command policy uses.
    public static var doneThreshold: TimeInterval { FinishedNoticePolicy.defaultThreshold }

    public private(set) var preferences: NotificationPreferences
    /// Installed by the app: checks the live system authorisation, then posts.
    public var deliver: ((FinishedNotice) -> Void)?
    /// Plays one system sound at the volume. Tests record the calls.
    public var playSound: ((String, Int) -> Bool)?
    /// Writes the Dock badge, or nil to clear it.
    public var setBadge: ((String?) -> Void)?
    /// Only post a system notification while the app is not focused.
    public var isAppActive: () -> Bool
    public var now: () -> Date

    private struct Sample {
        var started: Date
        var state: ActivityState
    }

    private var samples: [PaneID: Sample] = [:]
    private var titles: [PaneID: String] = [:]
    /// The panes currently counted in each state. Working is live membership;
    /// Failed and Done stay until the user views the app.
    private var pending: [ActivityState: Set<PaneID>] = [:]

    private init(observesActivation: Bool) {
        preferences = .default
        isAppActive = { NSApp.isActive }
        now = Date.init
        let player = SystemSoundPlayer()
        playSound = { [player] name, volume in
            player.play(name, volume: volume)
        }
        setBadge = { label in
            NSApp.dockTile.badgeLabel = label
        }
        if observesActivation {
            NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    ActivityNotificationCenter.shared.viewed()
                }
            }
        }
    }

    /// A centre with its own recorders, for the checks.
    public init(
        preferences: NotificationPreferences = .default,
        deliver: ((FinishedNotice) -> Void)? = nil,
        playSound: ((String, Int) -> Bool)? = nil,
        setBadge: ((String?) -> Void)? = nil,
        isAppActive: @escaping () -> Bool = { false },
        now: @escaping () -> Date = Date.init
    ) {
        self.preferences = preferences
        self.deliver = deliver
        self.playSound = playSound
        self.setBadge = setBadge
        self.isAppActive = isAppActive
        self.now = now
    }

    // MARK: - Configuration

    /// Applies a new configuration. A master switch change re-counts the live
    /// states at once, so the Dock follows the pane without waiting for an
    /// event.
    public func apply(_ next: NotificationPreferences) {
        guard next != preferences else { return }
        preferences = next
        refreshBadge()
    }

    /// Connects the real Notification Center. It is kept out of the checks,
    /// which inject their own recorder, so the test runner never asks the
    /// system for authorisation.
    public func configureSystemDelivery(onActivate: @escaping (PaneID) -> Void = { _ in }) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let presenter = SystemFinishedNoticePresenter(onActivate: onActivate)
        deliver = { notice in
            Task { @MainActor in
                let permission = await SystemNotificationPermission().permission()
                guard permission == .allowed else { return }
                presenter.present(notice)
            }
        }
    }

    // MARK: - Pane activity

    /// One poll answer for one pane. A nil progress is a pane that no longer
    /// reports activity. Repeated answers for the same state do nothing, so a
    /// half-second poll never repeats a sound or a banner.
    public func noteProgress(
        pane: PaneID,
        title: String,
        progress: WorkspacePaneProgress?,
        at date: Date? = nil
    ) {
        let at = date ?? now()
        titles[pane] = title
        guard let progress else {
            finish(pane: pane, at: at)
            return
        }
        let state: ActivityState = progress.state == .error ? .failed : .working
        guard var sample = samples[pane] else {
            samples[pane] = Sample(started: at, state: state)
            if state == .working {
                pending[.working, default: []].insert(pane)
            } else {
                pending[.failed, default: []].insert(pane)
            }
            fire(state, pane: pane, title: title)
            refreshBadge()
            return
        }
        if sample.state != state {
            sample.state = state
            samples[pane] = sample
            if state == .working {
                pending[.working, default: []].insert(pane)
            } else {
                pending[.working, default: []].remove(pane)
            }
            fire(state, pane: pane, title: title)
        } else if state == .working {
            // A viewed badge comes back while the program still works.
            pending[.working, default: []].insert(pane)
        } else {
            pending[.failed, default: []].insert(pane)
        }
        refreshBadge()
    }

    /// A pane's program stopped reporting progress. A working sample that
    /// lasted the threshold becomes Done; a failed sample stays failed.
    private func finish(pane: PaneID, at date: Date) {
        defer { refreshBadge() }
        guard let sample = samples.removeValue(forKey: pane) else {
            pending[.working, default: []].remove(pane)
            return
        }
        pending[.working, default: []].remove(pane)
        guard sample.state == .working else { return }
        guard date.timeIntervalSince(sample.started) >= Self.doneThreshold else { return }
        pending[.done, default: []].insert(pane)
        fire(.done, pane: pane, title: titles[pane] ?? "")
    }

    /// A pane closed. Its counts leave every state.
    public func forget(_ pane: PaneID) {
        samples[pane] = nil
        titles[pane] = nil
        for state in pending.keys {
            pending[state]?.remove(pane)
        }
        refreshBadge()
    }

    /// The user is looking at the app. Failed and Done leave the badge; a
    /// working program adds itself back on the next poll because it is still
    /// working.
    public func viewed() {
        pending.removeAll()
        refreshBadge()
    }

    /// The panes counted in `state`, for the checks.
    public func panes(in state: ActivityState) -> Set<PaneID> {
        pending[state] ?? []
    }

    /// The live badge number before it becomes a label.
    public var badgeCount: Int {
        pending.reduce(0) { total, entry in
            ActivityRouting.delivery(for: entry.key, preferences: preferences)
                .contains(.dockBadge)
                ? total + entry.value.count
                : total
        }
    }

    // MARK: - Delivery

    private func fire(_ state: ActivityState, pane: PaneID, title: String) {
        let delivery = ActivityRouting.delivery(for: state, preferences: preferences)
        if delivery.contains(.systemNotification), !isAppActive() {
            deliver?(notice(for: state, pane: pane, title: title))
        }
        if delivery.contains(.sound) {
            let channels = preferences.channels(for: state)
            _ = playSound?(channels.soundName, preferences.volume)
        }
    }

    private func notice(
        for state: ActivityState,
        pane: PaneID,
        title: String
    ) -> FinishedNotice {
        let name = title.isEmpty ? "A program" : title
        switch state {
        case .working:
            return FinishedNotice(pane: pane, title: "Working", body: "\(name) reports progress.")
        case .failed:
            return FinishedNotice(pane: pane, title: "Failed", body: "\(name) reported an error.", isFailure: true)
        case .done:
            return FinishedNotice(pane: pane, title: "Done", body: "\(name) finished.")
        }
    }

    private func refreshBadge() {
        let count = badgeCount
        setBadge?(count > 0 ? String(count) : nil)
    }
}
