import AVFoundation
import SwiftUI

/// Shows the picture of whichever channel the tuner has chosen. Each channel has its own layer, so changing
/// channel only swaps which layer is on screen: nothing has to be loaded, which is what keeps a flip instant.
#if os(macOS)
import AppKit

struct TunerSurface: NSViewRepresentable {
    let layer: AVPlayerLayer?

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let layer else { view.layer?.sublayers?.forEach { $0.removeFromSuperlayer() }; return }
        if layer.superlayer === view.layer { return }
        view.layer?.sublayers?.forEach { $0.removeFromSuperlayer() }
        layer.frame = view.bounds
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        view.layer?.addSublayer(layer)
    }
}
#else
import UIKit

struct TunerSurface: UIViewRepresentable {
    let layer: AVPlayerLayer?

    final class Host: UIView {
        override func layoutSubviews() {
            super.layoutSubviews()
            layer.sublayers?.forEach { $0.frame = bounds }
        }
    }

    func makeUIView(context: Context) -> Host {
        let view = Host()
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ view: Host, context: Context) {
        guard let layer else { view.layer.sublayers?.forEach { $0.removeFromSuperlayer() }; return }
        if layer.superlayer === view.layer { return }
        view.layer.sublayers?.forEach { $0.removeFromSuperlayer() }
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
    }
}
#endif
