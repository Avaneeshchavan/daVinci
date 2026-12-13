import AppKit
import SwiftUI

/// The six-corner toast position control, drawn the way macOS illustrates a
/// placement: a 112 × 64 pt mini window with three muted traffic-light dots
/// and two rows of three toast-shaped capsules. The selected capsule is the
/// solid label colour with an inverse checkmark, the macOS thumbnail
/// convention. Clicking a capsule chooses that corner; the arrow keys move the
/// choice, Space keeps it, and VoiceOver reads each position.
struct SettingsToastPositionPicker: View {
    @Binding var selection: ToastPosition
    @Environment(\.settingsSurface) private var surface
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isFocused: Bool
    @State private var hovered: ToastPosition?

    private let rows: [[ToastPosition]] = [
        [.topLeading, .top, .topTrailing],
        [.bottomLeading, .bottom, .bottomTrailing],
    ]

    var body: some View {
        VStack(spacing: DesignTokens.SettingsNotifications.positionRowGap) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: DesignTokens.SettingsNotifications.positionSlotGap) {
                    ForEach(row) { position in
                        slot(position)
                    }
                }
            }
        }
        .padding(.horizontal, DesignTokens.SettingsNotifications.positionInset)
        .padding(.top, DesignTokens.SettingsNotifications.positionTopInset)
        .padding(.bottom, DesignTokens.SettingsNotifications.positionInset)
        .frame(
            width: DesignTokens.SettingsNotifications.positionWidth,
            height: DesignTokens.SettingsNotifications.positionHeight
        )
        .background(
            RoundedRectangle(
                cornerRadius: DesignTokens.SettingsNotifications.positionRadius,
                style: .continuous
            )
            .fill(surface.field)
        )
        .overlay(alignment: .topLeading) {
            trafficLights
                .padding(DesignTokens.SettingsNotifications.positionDotInset)
        }
        .overlay {
            RoundedRectangle(
                cornerRadius: DesignTokens.SettingsNotifications.positionRadius,
                style: .continuous
            )
            .strokeBorder(
                Color(
                    nsColor: isFocused
                        ? DesignTokens.Settings.controlTint
                        : .separatorColor
                ),
                lineWidth: DesignTokens.SettingsNotifications.positionBorderWidth
            )
        }
        .contentShape(Rectangle())
        // Tab and accessibility still reach the picker; no pointer
        // interaction moves keyboard focus to it.
        .focusable(interactions: [])
        .focused($isFocused)
        // The system focus effect belongs to this focusable view, so it has to
        // be disabled after focusable() or it draws an accent-coloured ring.
        // Keyboard focus instead brightens the picker's own graphite edge.
        .focusEffectDisabled()
        .onMoveCommand(perform: move)
        .onKeyPress(.space) { .handled }
        .animation(selectionAnimation, value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityHint("Use the arrow keys to choose a corner.")
    }

    private var trafficLights: some View {
        HStack(spacing: DesignTokens.SettingsNotifications.positionDotGap) {
            dot(.systemRed)
            dot(.systemYellow)
            dot(.systemGreen)
        }
        .accessibilityHidden(true)
    }

    private func dot(_ color: NSColor) -> some View {
        Circle()
            .fill(Color(nsColor: color).opacity(DesignTokens.SettingsNotifications.positionDotOpacity))
            .frame(
                width: DesignTokens.SettingsNotifications.positionDot,
                height: DesignTokens.SettingsNotifications.positionDot
            )
    }

    private func slot(_ position: ToastPosition) -> some View {
        let selected = selection == position
        let highlighted = hovered == position
        return Button {
            selection = position
        } label: {
            Capsule()
                .fill(
                    Color(
                        nsColor: selected
                            ? .labelColor
                            : (highlighted ? .secondarySystemFill : .tertiarySystemFill)
                    )
                )
                .frame(
                    width: DesignTokens.SettingsNotifications.positionSlotWidth,
                    height: DesignTokens.SettingsNotifications.positionSlotHeight
                )
                .overlay {
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(
                                size: DesignTokens.SettingsNotifications.positionCheckSymbol,
                                weight: .semibold
                            ))
                            .foregroundStyle(Color(nsColor: .windowBackgroundColor))
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside {
                hovered = position
            } else if hovered == position {
                hovered = nil
            }
        }
        .accessibilityLabel("Toast position, \(position.title)")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private var selectionAnimation: Animation? {
        reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.72)
    }

    private func move(_ direction: MoveCommandDirection) {
        let order = ToastPosition.allCases
        guard let index = order.firstIndex(of: selection) else { return }
        let step: Int
        switch direction {
        case .left: step = -1
        case .right: step = 1
        case .up: step = -3
        case .down: step = 3
        default: return
        }
        let next = index + step
        guard order.indices.contains(next) else { return }
        selection = order[next]
    }
}

/// A native `NSSlider` with tick marks. SwiftUI's slider cannot draw the
/// measured ticks, so this wraps the system control instead of drawing one.
struct SettingsVolumeSlider: NSViewRepresentable {
    @Binding var value: Double
    let marks: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(value: $value)
    }

    func makeNSView(context: Context) -> NSSlider {
        let slider = NSSlider(
            value: value,
            minValue: 0,
            maxValue: 100,
            target: context.coordinator,
            action: #selector(Coordinator.changed(_:))
        )
        slider.isContinuous = true
        slider.numberOfTickMarks = marks
        slider.tickMarkPosition = .below
        slider.allowsTickMarkValuesOnly = false
        slider.setAccessibilityLabel("Sound volume")
        slider.setAccessibilityMinValue(0)
        slider.setAccessibilityMaxValue(100)
        return slider
    }

    func updateNSView(_ slider: NSSlider, context: Context) {
        if abs(slider.doubleValue - value) > 0.5 {
            slider.doubleValue = value
        }
        context.coordinator.value = $value
    }

    @MainActor
    final class Coordinator {
        var value: Binding<Double>

        init(value: Binding<Double>) {
            self.value = value
        }

        @objc func changed(_ sender: NSSlider) {
            value.wrappedValue = sender.doubleValue
        }
    }
}
