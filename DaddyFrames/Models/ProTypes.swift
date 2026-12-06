import CoreGraphics
import Foundation

/// Guías de composición que se pueden mostrar sobre el visor.
enum GuideStyle: String, CaseIterable, Identifiable {
    case thirds, golden, rabatment, center, horizon
    var id: String { rawValue }
    var name: String { L("guide.\(rawValue)") }
    var symbol: String {
        switch self {
        case .thirds: return "grid"
        case .golden: return "circle.grid.3x3"
        case .rabatment: return "square.split.2x1"
        case .center: return "plus.viewfinder"
        case .horizon: return "level"
        }
    }

    /// Segmentos de la guía para un visor de este tamaño (el horizonte lo dibuja la vista, con el sensor de movimiento).
    static func segments(_ style: GuideStyle, in size: CGSize) -> [(CGPoint, CGPoint)] {
        let w = size.width, h = size.height
        func v(_ x: CGFloat) -> (CGPoint, CGPoint) { (CGPoint(x: x, y: 0), CGPoint(x: x, y: h)) }
        func hz(_ y: CGFloat) -> (CGPoint, CGPoint) { (CGPoint(x: 0, y: y), CGPoint(x: w, y: y)) }
        switch style {
        case .thirds:
            return [v(w / 3), v(2 * w / 3), hz(h / 3), hz(2 * h / 3)]
        case .golden:
            let a: CGFloat = 0.381966, b: CGFloat = 0.618034
            return [v(w * a), v(w * b), hz(h * a), hz(h * b)]
        case .rabatment:
            // Cuadrados que salen de cada extremo del lado largo.
            if h >= w { return [hz(w), hz(h - w)] }
            return [v(h), v(w - h)]
        case .center:
            let r = min(w, h) * 0.06
            let c = CGPoint(x: w / 2, y: h / 2)
            return [(CGPoint(x: c.x - r, y: c.y), CGPoint(x: c.x + r, y: c.y)),
                    (CGPoint(x: c.x, y: c.y - r), CGPoint(x: c.x, y: c.y + r))]
        case .horizon:
            return []
        }
    }
}

/// Presets de balance de blancos manual (grados Kelvin).
struct WBPreset: Identifiable, Equatable {
    let id: String
    let kelvin: Float?     // nil = automático
    var name: String { L("wb.\(id)") }

    static let all: [WBPreset] = [
        WBPreset(id: "auto", kelvin: nil),
        WBPreset(id: "tungsten", kelvin: 3200),
        WBPreset(id: "fluorescent", kelvin: 4200),
        WBPreset(id: "sun", kelvin: 5500),
        WBPreset(id: "cloudy", kelvin: 6500),
        WBPreset(id: "shade", kelvin: 7500)
    ]
    static let minKelvin: Float = 2500
    static let maxKelvin: Float = 10000
}

/// Histograma por canal (0...1 normalizado al máximo).
struct Histogram: Equatable {
    var luma: [Float]
    var r: [Float]
    var g: [Float]
    var b: [Float]

    static let bins = 64
    static let empty = Histogram(luma: [], r: [], g: [], b: [])

    static func compute(rgba px: [UInt8], count n: Int) -> Histogram {
        let bins = Self.bins
        var l = [Float](repeating: 0, count: bins), r = l, g = l, b = l
        guard n > 0, px.count >= n * 4 else { return .empty }
        for i in 0..<n {
            let rr = Int(px[i * 4]), gg = Int(px[i * 4 + 1]), bb = Int(px[i * 4 + 2])
            let lum = (rr * 54 + gg * 183 + bb * 19) >> 8
            l[min(lum * bins / 256, bins - 1)] += 1
            r[rr * bins / 256] += 1
            g[gg * bins / 256] += 1
            b[bb * bins / 256] += 1
        }
        let peak = max(l.max() ?? 1, r.max() ?? 1, g.max() ?? 1, b.max() ?? 1, 1)
        return Histogram(luma: l.map { $0 / peak }, r: r.map { $0 / peak }, g: g.map { $0 / peak }, b: b.map { $0 / peak })
    }
}

/// Lectura técnica del hardware en este momento.
struct DeviceReadout: Equatable {
    var lens = ""
    var iso: Float = 0
    var shutter: Double = 0
    var aperture: Float = 0
    var focalEquivalent: Double = 0
    var lensPosition: Float = 0
    var kelvin: Float = 0
    var ev: Float = 0
    var minFocusMM: Int = 0
    var resolution = ""
    var macroSupported = false
    var battery: Int = -1
    var thermal = ""

    var shutterLabel: String {
        guard shutter > 0 else { return "—" }
        if shutter >= 0.5 { return String(format: "%.1f s", shutter) }
        return "1/\(Int((1 / shutter).rounded()))"
    }
}

enum HUDItem: String, Identifiable {
    case wb, focus, ev, tech
    var id: String { rawValue }
}
