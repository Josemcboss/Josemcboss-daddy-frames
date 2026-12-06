import Foundation
import CoreGraphics

/// Tipo de máscara local. Las de Vision se calculan en el dispositivo (sin internet).
enum MaskKind: String, Codable, CaseIterable {
    case subject, person, sky, background, linear, radial, brush

    var isRaster: Bool { self == .subject || self == .person || self == .sky || self == .background || self == .brush }
    var isAutomatic: Bool { self == .subject || self == .person || self == .sky || self == .background }
    var name: String { L("mask.kind.\(rawValue)") }
}

/// Trazo de pincel en coordenadas normalizadas (0...1, origen arriba a la izquierda).
struct BrushStroke: Codable, Equatable {
    var points: [CGPoint]
    var radius: Double      // fracción del lado corto
    var erase: Bool
}

/// Una máscara con sus propios ajustes de luz y color. Solo guarda parámetros (nunca píxeles).
struct LocalMask: Codable, Equatable, Identifiable {
    var id: String
    var kind: MaskKind
    var invert = false
    var feather = 0.3          // 0...1 suavizado del borde (o de la transición en radial)
    var density = 1.0          // 0...1
    var values: [String: Double] = [:]
    /// lineal: x0, y0, x1, y1 (0 = efecto completo en el primer punto) · radial: cx, cy, rx, ry, ángulo (rad)
    var geo: [Double] = []
    var strokes: [BrushStroke] = []
    var fromPreset = false
    var visible = true

    init(id: String = UUID().uuidString, kind: MaskKind) {
        self.id = id
        self.kind = kind
        switch kind {
        case .linear: geo = [0.5, 0.35, 0.5, 0.65]
        case .radial: geo = [0.5, 0.5, 0.3, 0.3, 0]
        default: break
        }
        if kind == .radial { feather = 0.5 }
    }

    var name: String { kind.name }
    var hasAdjustments: Bool { values.contains { abs($0.value) > 1e-9 } }
}

/// Zona de retoque (borrador de objetos): sanar con relleno clásico o clonar desde otro punto.
struct RetouchSpot: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var clone: Bool = false
    var strokes: [BrushStroke]
    /// Clonar: de dónde se copia, relativo al trazo (fracción del ancho y del alto).
    var dx: Double = 0.12
    var dy: Double = 0
}

extension P {
    static let localBlur = "local.blur"           // 0...1 (solo dentro de máscaras)
    static let bokehAmount = "bokeh.amount"       // 0...1 desenfoque de fondo
    /// Ajustes que se pueden aplicar dentro de una máscara.
    static let localKeys: [String] = [
        exposure, contrast, highlights, shadows, whites, blacks, temp, tint, saturation,
        clarity, texture, sharpness, dehaze, noiseReduction, localBlur
    ]
}
