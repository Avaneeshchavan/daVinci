import CoreText
import Foundation

/// Follows the installed font set while the app runs. CoreText posts
/// `kCTFontManagerRegisteredFontsChangedNotification` on the local center when
/// any process installs or removes a font, so a font added by an installer or
/// a package manager is used at once instead of after a relaunch. The cached
/// per-cluster answers are dropped first, then `didChange` is posted once on
/// the main queue for the panes and the font list to rebuild.
public enum TerminalFontSet {
    /// Posted on the main queue after the font set changed and the cached
    /// fallback answers were dropped.
    public static let didChange = Notification.Name("TerminalFontSetDidChange")

    nonisolated(unsafe) private static var observing = false
    nonisolated(unsafe) private static var pending = false
    private static let lock = NSLock()

    /// Starts observing. Calling it again does nothing.
    @MainActor
    public static func startObserving() {
        guard !observing else { return }
        observing = true
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetLocalCenter(),
            nil,
            { _, _, _, _, _ in TerminalFontSet.fontsChanged() },
            kCTFontManagerRegisteredFontsChangedNotification,
            nil,
            .deliverImmediately
        )
    }

    /// One install posts several changes, one per face. The cache drops on
    /// each, and the redraw coalesces into one main-queue turn.
    static func fontsChanged() {
        TerminalFallbackFonts.invalidate()
        lock.lock()
        let schedule = !pending
        pending = true
        lock.unlock()
        guard schedule else { return }
        DispatchQueue.main.async {
            lock.lock()
            pending = false
            lock.unlock()
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }
}
