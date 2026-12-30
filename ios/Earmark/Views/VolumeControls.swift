import AVKit
import MediaPlayer
import SwiftUI

/// The system volume slider. iOS only lets apps change device volume through
/// MPVolumeView, so this wraps it (it also moves with the hardware buttons).
struct SystemVolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let v = MPVolumeView(frame: .zero)
        v.showsVolumeSlider = true
        v.setRouteButtonImage(UIImage(), for: .normal) // route picker is shown separately
        v.tintColor = UIColor(Theme.accent)
        return v
    }
    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}

/// AirPlay / Bluetooth output picker.
struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.prioritizesVideoDevices = false
        v.activeTintColor = UIColor(Theme.accent)
        v.tintColor = .secondaryLabel
        return v
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

struct VolumeRow: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "speaker.fill").foregroundStyle(.secondary).font(.caption)
            SystemVolumeSlider().frame(height: 34)
            Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary).font(.caption)
            RoutePicker().frame(width: 34, height: 34)
        }
    }
}
