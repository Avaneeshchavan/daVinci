import AppKit
import Combine
import Foundation

/// One command in the Developer menu. Every case is an action the app already
/// performs, so the menu exposes no placeholder.
public enum DeveloperMenuAction: String, CaseIterable, Sendable {
    case reloadConfiguration
    case openConfigurationFile
    case revealSocket
    case openLog
    case copySocketPath

    public var title: String {
        switch self {
        case .reloadConfiguration: "Reload Configuration"
        case .openConfigurationFile: "Open Configuration File"
        case .revealSocket: "Reveal Socket in Finder"
        case .openLog: "Open Daemon Log"
        case .copySocketPath: "Copy Socket Path"
        }
    }
}

/// The Developer menu. It exists only while `developer.mode` is on, and it
/// observes the Settings model so the switch adds or removes it without a
/// relaunch. The menu holds live actions only: reload, open, reveal and copy.
@MainActor
public final class DeveloperMenuController: NSObject {
    public static let title = "Developer"

    /// The menu bar to keep in step. The controller inserts before Window and
    /// never reorders anything else.
    public weak var mainMenu: NSMenu?
    public var handler: ((DeveloperMenuAction) -> Void)?

    private var observation: AnyCancellable?

    /// Follow the live flag. The publisher sends the current value at once, so
    /// a menu built before the first config load still matches the file.
    public func observe(_ model: SettingsModel) {
        observation = model.$developerMode
            .removeDuplicates()
            .sink { [weak self] enabled in
                self?.apply(enabled: enabled)
            }
    }

    /// Insert or remove the menu. Applying the same state twice does nothing.
    public func apply(enabled: Bool) {
        guard let mainMenu else { return }
        let existing = mainMenu.items.first { $0.submenu?.title == Self.title }
        if enabled {
            guard existing == nil else { return }
            let index = mainMenu.items.firstIndex {
                $0.submenu?.title == "Window" || $0.submenu?.title == "Help"
            } ?? mainMenu.numberOfItems
            mainMenu.insertItem(menuItem(), at: index)
        } else if let existing {
            mainMenu.removeItem(existing)
        }
    }

    private func menuItem() -> NSMenuItem {
        let item = NSMenuItem(title: Self.title, action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: Self.title)
        for action in DeveloperMenuAction.allCases {
            let entry = NSMenuItem(
                title: action.title,
                action: #selector(performAction(_:)),
                keyEquivalent: ""
            )
            entry.target = self
            entry.representedObject = action.rawValue
            submenu.addItem(entry)
        }
        item.submenu = submenu
        return item
    }

    @objc private func performAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let action = DeveloperMenuAction(rawValue: raw)
        else { return }
        handler?(action)
    }
}
