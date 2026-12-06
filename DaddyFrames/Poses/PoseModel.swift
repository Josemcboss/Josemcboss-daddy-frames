import SwiftUI

/// Silueta de pose activa sobre el visor (solo guía: no entra en la foto).
@MainActor
final class PoseModel: ObservableObject {
    @Published var current: Pose?
    @Published var rect = CGRect(x: 0.2, y: 0.12, width: 0.6, height: 0.76)   // en coordenadas 0...1 del visor
    @Published var flipped = false
    @Published var opacity = 0.45

    func select(_ pose: Pose?) {
        current = pose
        flipped = false
    }

    /// Acomoda el marco de la silueta con la proporción de la pose, ocupando ~75 % del alto del visor.
    func fit(viewSize: CGSize) {
        guard let pose = current, viewSize.width > 0, viewSize.height > 0 else { return }
        let b = PoseGeometry.shape(for: pose).bounds
        guard b.height > 0 else { return }
        let aspect = b.width / b.height
        var hPx = viewSize.height * 0.75
        var wPx = hPx * aspect
        if wPx > viewSize.width * 0.92 { wPx = viewSize.width * 0.92; hPx = wPx / aspect }
        let w = wPx / viewSize.width, h = hPx / viewSize.height
        rect = CGRect(x: (1 - w) / 2, y: (1 - h) / 2 + 0.02, width: w, height: h)
    }

    func setRect(_ r: CGRect) {
        var v = r
        v.size.width = min(max(v.width, 0.1), 1)
        v.size.height = min(max(v.height, 0.1), 1)
        v.origin.x = min(max(v.minX, 0), 1 - v.width)
        v.origin.y = min(max(v.minY, 0), 1 - v.height)
        rect = v
    }
}
