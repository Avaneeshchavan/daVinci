import AppKit
import SwiftUI

/// The translucent backdrop for a sidebar column: an `NSVisualEffectView`
/// with `Glass.sidebarMaterial`, blending behind the window and following the
/// window's active state, as the system's sidebars do. It draws no fill, rim
/// or border of its own; Reduce Transparency is handled by the system.
struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = DesignTokens.Glass.sidebarMaterial
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        view.setAccessibilityElement(false)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = DesignTokens.Glass.sidebarMaterial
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
