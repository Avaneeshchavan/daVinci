import AppKit
import SwiftUI

/// The translucent backdrop for a sidebar column: an `NSVisualEffectView`
/// with `Glass.sidebarMaterial`, blending behind the window and following the
/// window's active state, as the system's sidebars do. It draws no fill, rim
/// or border of its own; Reduce Transparency is handled by the system.
struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = DesignTokens.Glass.paneFallbackMaterial
        view.blendingMode = .behindWindow
        // Pinned active for one sidebar tone in and out of key, the same
        // choice D47 makes for the pane card material.
        view.state = .active
        view.setAccessibilityElement(false)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = DesignTokens.Glass.paneFallbackMaterial
    }
}

extension View {
    /// Puts the translucent sidebar material behind a sidebar column and
    /// removes the list's own opaque fill so the material shows.
    func sidebarMaterialBackground() -> some View {
        scrollContentBackground(.hidden)
            .background {
                SidebarMaterial().ignoresSafeArea()
            }
    }
}
