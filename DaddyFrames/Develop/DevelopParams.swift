import Foundation
import CoreGraphics

struct CurvePoint: Codable, Equatable {
    var x: Double
    var y: Double
}

/// Claves de parámetros. Todos los valores por defecto son 0 (neutro).
enum P {
    // Luz
    static let exposure = "exposure"       // -2...2 EV
    static let contrast = "contrast"       // -1...1
    static let highlights = "highlights"   // -1...1
    static let shadows = "shadows"         // -1...1
    static let whites = "whites"           // -1...1
    static let blacks = "blacks"           // -1...1
    static let fade = "fade"               // 0...1
    static let toneFusion = "toneFusion"   // 0...1
    static let temp = "temp"               // -1...1 (+ = cálido)
    static let tint = "tint"               // -1...1 (+ = magenta)
    static let texture = "texture"         // -1...1
    static let clarity = "clarity"         // -1...1
    static let dehaze = "dehaze"           // -1...1
    static let vibrance = "vibrance"       // -1...1
    static let sharpness = "sharpness"     // 0...1
    static let noiseReduction = "noise"    // 0...1
    // Color
    static let saturation = "saturation"   // -1...1
    static let bands = ["red", "orange", "yellow", "green", "aqua", "blue", "purple", "magenta"]
    static let bandNames = ["Rojo", "Naranja", "Amarillo", "Verde", "Aqua", "Azul", "Morado", "Magenta"]
    static func hsl(_ band: String, _ c: String) -> String { "hsl.\(band).\(c)" }      // c: h, s, l  (-1...1)
    static func grade(_ zone: String, _ c: String) -> String { "grade.\(zone).\(c)" }  // zone: s, m, h · c: hue(0...1), sat(0...1), lum(-1...1)
    static func cal(_ primary: String, _ c: String) -> String { "cal.\(primary).\(c)" } // primary: r, g, b · c: hue, sat (-1...1)
    static let calShadowTint = "cal.shadowTint"
    // Efectos
    static let grainAmount = "grain.amount"
    static let grainSize = "grain.size"
    static let halation = "halation"
    static let glow = "glow"
    static let leakAmount = "leak.amount"
    static let leakVariant = "leak.variant" // 0...3 (entero)
    static let scratches = "scratches"
    static let dust = "dust"
    static let motion = "motion"
    static let vignette = "vignette"

    // Acabado (Fase 4): marco y sello de fecha. Son parámetros, no píxeles.
    static let frameStyle = "frame.style"   // 0 ninguno, 1 Plain, 2 White, 3 Paper, 4 Black, 5 Negative, 6 Specs
    static let frameSize = "frame.size"     // -1...1 (grosor relativo)
    static let frameDark = "frame.dark"     // 0/1 (Specs con fondo oscuro)
    static let stampOn = "stamp.on"         // 0/1
    static let stampFormat = "stamp.format" // 0 '24 12 06 · 1 06 12 '24 · 2 2024.12.06
    static let stampColor = "stamp.color"   // 0 naranja, 1 rojo, 2 amarillo, 3 blanco
    static let stampPos = "stamp.pos"       // 0 abajo-der, 1 abajo-izq, 2 arriba-der, 3 arriba-izq
    static let stampSize = "stamp.size"     // -1...1

    static let finishKeys: Set<String> = [
        frameStyle, frameSize, frameDark, stampOn, stampFormat, stampColor, stampPos, stampSize
    ]

    static let effectKeys: Set<String> = Set<String>([
        grainAmount, grainSize, halation, glow, leakAmount, leakVariant,
        scratches, dust, motion, vignette, exposure, toneFusion,
        texture, clarity, sharpness, noiseReduction,
        frameStyle, frameSize, frameDark, stampOn, stampFormat, stampColor, stampPos, stampSize,
        bokehAmount, localBlur
    ]).union(Geo.keys)
}

/// Parámetros de revelado: diccionario plano + curvas. Es lo único que se guarda (no píxeles).
struct DevelopParams: Codable, Equatable {
    var values: [String: Double] = [:]
    var curves: [String: [CurvePoint]] = [:]   // "rgb", "r", "g", "b"
    var lookID: String? = nil
    /// Máscaras locales (Edición Inteligente) y zonas de retoque. Siempre parámetros, nunca píxeles.
    var masks: [LocalMask] = []
    var retouch: [RetouchSpot] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        values = (try? c.decodeIfPresent([String: Double].self, forKey: .values)) ?? [:]
        curves = (try? c.decodeIfPresent([String: [CurvePoint]].self, forKey: .curves)) ?? [:]
        lookID = try? c.decodeIfPresent(String.self, forKey: .lookID)
        masks = (try? c.decodeIfPresent([LocalMask].self, forKey: .masks)) ?? []
        retouch = (try? c.decodeIfPresent([RetouchSpot].self, forKey: .retouch)) ?? []
    }

    private enum Keys: String, CodingKey { case values, curves, lookID, masks, retouch }

    subscript(key: String) -> Double {
        get { values[key] ?? 0 }
        set {
            if abs(newValue) < 1e-9 { values.removeValue(forKey: key) } else { values[key] = newValue }
        }
    }

    func curve(_ channel: String) -> [CurvePoint] { curves[channel] ?? CurveMath.identity }

    var isNeutral: Bool { values.isEmpty && masks.isEmpty && retouch.isEmpty && curves.allSatisfy { $0.value == CurveMath.identity } }

    /// Firma de todo lo que alimenta la LUT de color (sin efectos).
    var lutSignature: String {
        var parts: [String] = []
        for key in values.keys.sorted() where !P.effectKeys.contains(key) {
            parts.append("\(key)=\(values[key] ?? 0)")
        }
        for key in curves.keys.sorted() {
            let pts = curves[key] ?? []
            if pts == CurveMath.identity { continue }
            parts.append("c.\(key)=" + pts.map { String(format: "%.3f,%.3f", $0.x, $0.y) }.joined(separator: ";"))
        }
        return parts.joined(separator: "|")
    }
}

enum CurveMath {
    static let identity = [CurvePoint(x: 0, y: 0), CurvePoint(x: 1, y: 1)]

    /// Tabla de 256 valores con interpolación cúbica monótona (Fritsch–Carlson).
    static func table(_ points: [CurvePoint]) -> [Float] {
        let p = points.sorted { $0.x < $1.x }
        let n = p.count
        guard n >= 2 else { return (0..<256).map { Float($0) / 255 } }
        var d = [Double](repeating: 0, count: n - 1)
        var m = [Double](repeating: 0, count: n)
        for i in 0..<(n - 1) {
            let dx = max(p[i + 1].x - p[i].x, 1e-6)
            d[i] = (p[i + 1].y - p[i].y) / dx
        }
        m[0] = d[0]
        m[n - 1] = d[n - 2]
        if n > 2 {
            for i in 1..<(n - 1) {
                m[i] = d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2
            }
        }
        for i in 0..<(n - 1) {
            if d[i] == 0 {
                m[i] = 0
                m[i + 1] = 0
            } else {
                let a = m[i] / d[i]
                let b = m[i + 1] / d[i]
                let s = a * a + b * b
                if s > 9 {
                    let t = 3 / s.squareRoot()
                    m[i] = t * a * d[i]
                    m[i + 1] = t * b * d[i]
                }
            }
        }
        var out = [Float](repeating: 0, count: 256)
        var seg = 0
        for k in 0..<256 {
            let x = Double(k) / 255
            if x <= p[0].x { out[k] = Float(p[0].y); continue }
            if x >= p[n - 1].x { out[k] = Float(p[n - 1].y); continue }
            while seg < n - 2 && x > p[seg + 1].x { seg += 1 }
            let h = max(p[seg + 1].x - p[seg].x, 1e-6)
            let t = (x - p[seg].x) / h
            let t2 = t * t
            let t3 = t2 * t
            let h00 = 2 * t3 - 3 * t2 + 1
            let h10 = t3 - 2 * t2 + t
            let h01 = -2 * t3 + 3 * t2
            let h11 = t3 - t2
            let y = h00 * p[seg].y + h10 * h * m[seg] + h01 * p[seg + 1].y + h11 * h * m[seg + 1]
            out[k] = Float(min(max(y, 0), 1))
        }
        return out
    }

    static func eval(_ table: [Float], _ x: Float) -> Float {
        let f = min(max(x, 0), 1) * 255
        let i = Int(f)
        let j = min(i + 1, 255)
        return table[i] + (table[j] - table[i]) * (f - Float(i))
    }
}
