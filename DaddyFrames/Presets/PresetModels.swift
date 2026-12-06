import Foundation

/// Un preset guardado en la biblioteca (importado de Lightroom o creado aquí).
struct PresetRecord: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var collection: String
    var favorite: Bool
    var values: [String: Double]            // incluye ceros explícitos: un 0 del preset reinicia ese control
    var curves: [String: [CurvePoint]]
    var warnings: [String]
    var source: String                      // xmp, dng, lrtemplate, propio
    var created: Date
    /// Máscaras locales del preset (de Lightroom o propias). Opcional para leer presets guardados antes.
    var masks: [LocalMask]? = nil

    static let defaultCollection = "Importados"
}

/// Combina un preset con los ajustes de base de la foto, con intensidad 0...1.
enum PresetMerge {
    /// Valores que no deben interpolarse (son un color o una opción, no una cantidad).
    private static func isDiscrete(_ key: String) -> Bool {
        key == P.leakVariant || (key.hasPrefix("grade.") && key.hasSuffix(".hue"))
    }

    static func apply(_ preset: PresetRecord, to base: DevelopParams, amount: Double) -> DevelopParams {
        let a = min(max(amount, 0), 1)
        var out = base
        for (key, target) in preset.values {
            let from = base.values[key] ?? 0
            out[key] = isDiscrete(key) ? (a > 0 ? target : from) : from + (target - from) * a
        }
        if let masks = preset.masks, !masks.isEmpty {
            out.masks = base.masks.filter { !$0.fromPreset }
            for var m in masks {
                m.id = preset.id + "." + m.id
                m.fromPreset = true
                m.density = min(max(m.density * a, 0), 1)
                if a > 0 { out.masks.append(m) }
            }
        }
        for (channel, points) in preset.curves {
            if a >= 1 {
                out.curves[channel] = points
                continue
            }
            let baseTable = CurveMath.table(base.curve(channel))
            out.curves[channel] = points.map { pt in
                let current = Double(CurveMath.eval(baseTable, Float(pt.x)))
                return CurvePoint(x: pt.x, y: current + (pt.y - current) * a)
            }
        }
        return out
    }

    /// Convierte los parámetros actuales en un preset propio.
    static func record(name: String, from params: DevelopParams) -> PresetRecord {
        var curves: [String: [CurvePoint]] = [:]
        for (k, v) in params.curves where v != CurveMath.identity { curves[k] = v }
        return PresetRecord(id: UUID().uuidString, name: name, collection: "Mis presets", favorite: false,
                            values: params.values.filter { !P.finishKeys.contains($0.key) && !Geo.keys.contains($0.key) },
                            curves: curves, warnings: [], source: "propio", created: Date(),
                            masks: params.masks.isEmpty ? nil : params.masks.map { var m = $0; m.fromPreset = false; return m })
    }
}
