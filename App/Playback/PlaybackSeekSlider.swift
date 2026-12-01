import SwiftUI
import UIKit

/// Native tracking events separate preview, release, cancellation and VoiceOver
/// adjustment. A preview never changes VLC until the gesture is committed.
struct PlaybackSeekSlider: UIViewRepresentable {
    let position: TimeInterval
    let duration: TimeInterval
    let canSeek: Bool
    let onPreview: (TimeInterval?) -> Void
    let onSeek: (TimeInterval) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UISlider {
        let slider = UISlider()
        slider.minimumValue = 0
        slider.tintColor = .white
        slider.maximumTrackTintColor = .white.withAlphaComponent(0.35)
        slider.accessibilityLabel = String(localized: "Playback position")
        slider.accessibilityIdentifier = "playbackPosition"
        slider.addTarget(context.coordinator, action: #selector(Coordinator.begin(_:)), for: .touchDown)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.change(_:)), for: .valueChanged)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.end(_:)), for: [.touchUpInside, .touchUpOutside])
        slider.addTarget(context.coordinator, action: #selector(Coordinator.cancel(_:)), for: .touchCancel)
        return slider
    }

    func updateUIView(_ slider: UISlider, context: Context) {
        context.coordinator.parent = self
        slider.isEnabled = canSeek
        let maximum = duration.isFinite && duration > 0 ? duration : 1
        slider.maximumValue = Float(maximum)
        if !slider.isTracking && !context.coordinator.editing {
            slider.value = Float(position.isFinite ? min(max(position, 0), maximum) : 0)
        }
    }

    final class Coordinator: NSObject {
        var parent: PlaybackSeekSlider
        private(set) var editing = false
        private var changed = false
        private var initialValue: Float = 0
        private var lastSubmittedValue: Float?
        init(_ parent: PlaybackSeekSlider) { self.parent = parent }

        @objc func begin(_ slider: UISlider) {
            editing = true
            changed = false
            initialValue = slider.value
            lastSubmittedValue = nil
            parent.onPreview(TimeInterval(slider.value))
        }

        @objc func change(_ slider: UISlider) {
            guard slider.isEnabled else { return }
            if slider.isTracking || editing {
                changed = true
                parent.onPreview(TimeInterval(slider.value))
            } else {
                // Accessibility/keyboard adjustments do not send touch-up events.
                submit(slider.value)
            }
        }

        @objc func end(_ slider: UISlider) {
            let commit = changed && slider.value != initialValue && slider.isEnabled
            editing = false; changed = false
            if commit { submit(slider.value) }
            parent.onPreview(nil)
        }

        private func submit(_ value: Float) {
            // UIKit can deliver a final valueChanged after touchUp. It must not
            // start a second identical provider seek for the same adjustment.
            guard value != lastSubmittedValue else { return }
            lastSubmittedValue = value
            parent.onSeek(TimeInterval(value))
        }

        @objc func cancel(_ slider: UISlider) {
            editing = false; changed = false
            parent.onPreview(nil)
        }
    }
}
