import Foundation

/// Grupos de ajustes que se pueden copiar y pegar entre fotos.
enum SettingsGroup: String, CaseIterable, Identifiable {
    case light, color, curves, effects, finish, geometry, masks, retouch
    var id: String { rawValue }
    var name: String { L("clip.group.\(rawValue)") }

    /// Por defecto no se pega el retoque (depende de dónde estén los objetos de cada foto).
    static let defaults: Set<SettingsGroup> = [.light, .color, .curves, .effects, .finish, .masks]

    private static let lightKeys: Set<String> = [
        P.exposure, P.toneFusion, P.contrast, P.highlights, P.shadows, P.whites, P.blacks, P.fade,
        P.temp, P.tint, P.texture, P.clarity, P.dehaze, P.sharpness, P.noiseReduction
    ]

    static func group(ofKey key: String) -> SettingsGroup {
        if lightKeys.contains(key) { return .light }
        if P.finishKeys.contains(key) { return .finish }
        if Geo.keys.contains(key) { return .geometry }
        if P.effectKeys.contains(key) || key == P.bokehAmount { return .effects }
        return .color   // vibrance, saturation, hsl.*, grade.*, cal.*
    }
}

enum SettingsClipboard {
    static var copied: DevelopParams?

    static var hasCopy: Bool { copied != nil }

    /// Qué grupos tiene realmente algo que pegar.
    static func available(in params: DevelopParams) -> Set<SettingsGroup> {
        var out: Set<SettingsGroup> = []
        for key in params.values.keys { out.insert(SettingsGroup.group(ofKey: key)) }
        if params.curves.contains(where: { $0.value != CurveMath.identity }) { out.insert(.curves) }
        if params.lookID != nil { out.insert(.color) }
        if !params.masks.isEmpty { out.insert(.masks) }
        if !params.retouch.isEmpty { out.insert(.retouch) }
        return out
    }

    /// Sustituye en `dest` los ajustes de los grupos elegidos por los de `source`.
    static func paste(_ source: DevelopParams, into dest: DevelopParams, groups: Set<SettingsGroup>) -> DevelopParams {
        var out = dest
        for key in Array(out.values.keys) where groups.contains(SettingsGroup.group(ofKey: key)) {
            out.values.removeValue(forKey: key)
        }
        for (key, v) in source.values where groups.contains(SettingsGroup.group(ofKey: key)) { out.values[key] = v }
        if groups.contains(.curves) {
            out.curves = source.curves
        }
        if groups.contains(.color) { out.lookID = source.lookID }
        if groups.contains(.masks) { out.masks = source.masks }
        if groups.contains(.retouch) { out.retouch = source.retouch }
        return out
    }
}
