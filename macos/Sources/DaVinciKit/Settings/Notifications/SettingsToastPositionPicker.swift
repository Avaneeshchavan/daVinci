import AppKit
import SwiftUI

/// The six-corner toast position control. It is a 112 × 64 pt mini screen:
/// two rows of three 30 × 16 pt capsules that fill it evenly, the selected one
/// filled a step lighter with a larger checkmark. Clicking a capsule chooses
/// that corner; the arrow keys move the choice, Space keeps it, and VoiceOver
/// reads each label.
struct SettingsToastPositionPicker: View {
    @Binding var selection: ToastPosition
    @Environment(\.settingsSurface) private var surface
    @FocusState private var isFocused: Bool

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
        .padding(DesignTokens.SettingsNotifications.positionInset)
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
        .contentShape(Rectangle())
        .focusable()
        .focused($isFocused)
        .onMoveCommand(perform: move)
        .onKeyPress(.space) { .handled }
        .onTapGesture { isFocused = true }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Toast position")
        .accessibilityValue(selection.title)
        .accessibilityHint("Use the arrow keys to choose a corner.")
    }

    private func slot(_ position: ToastPosition) -> some View {
        let selected = selection == position
        return Capsule()
            .fill(
                Color(
                    nsColor: selected
                        ? .tertiarySystemFill
                        : .quaternarySystemFill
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
                        .foregroundStyle(.primary)
                }
            }
            .contentShape(Capsule())
            .onTapGesture {
                selection = position
                isFocused = true
            }
            .accessibilityElement()
            .accessibilityLabel(position.title)
            .accessibilityAddTraits(selected ? [.isSelected] : [])
            .accessibilityAction {
                selection = position
            }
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
