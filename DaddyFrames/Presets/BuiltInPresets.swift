import Foundation

/// Presets incluidos en la app: estilos populares hechos desde cero para nuestro motor (nada de Adobe).
enum BuiltInPresets {
    static let collection = "Daddy Frames"
    static let idPrefix = "builtin."

    private static func pts(_ a: [(Double, Double)]) -> [CurvePoint] { a.map { CurvePoint(x: $0.0, y: $0.1) } }

    private static func make(_ key: String, _ name: String, curve: [CurvePoint]? = nil,
                             _ build: (inout DevelopParams) -> Void) -> PresetRecord {
        var p = DevelopParams()
        build(&p)
        var curves: [String: [CurvePoint]] = [:]
        if let curve { curves["rgb"] = curve }
        return PresetRecord(id: idPrefix + key, name: name, collection: collection, favorite: false,
                            values: p.values, curves: curves, warnings: [], source: "incluido",
                            created: Date(timeIntervalSince1970: 0))
    }

    static func isBuiltIn(_ id: String) -> Bool { id.hasPrefix(idPrefix) }

    static let all: [PresetRecord] = [
        make("tealorange", "Teal & Orange", curve: pts([(0, 0.03), (0.25, 0.22), (0.75, 0.80), (1, 0.98)])) { p in
            p[P.contrast] = 0.2; p[P.saturation] = 0.1; p[P.vibrance] = 0.15
            p[P.grade("s", "hue")] = 0.52; p[P.grade("s", "sat")] = 0.40
            p[P.grade("h", "hue")] = 0.07; p[P.grade("h", "sat")] = 0.40
            p[P.hsl("orange", "l")] = 0.1; p[P.hsl("aqua", "s")] = 0.2
        },
        make("moody", "Moody Dark", curve: pts([(0, 0), (0.25, 0.18), (0.75, 0.74), (1, 0.95)])) { p in
            p[P.exposure] = -0.35; p[P.contrast] = 0.25; p[P.highlights] = -0.3; p[P.shadows] = -0.1
            p[P.saturation] = -0.2; p[P.temp] = -0.1
            p[P.grade("s", "hue")] = 0.55; p[P.grade("s", "sat")] = 0.2
            p[P.vignette] = 0.35; p[P.grainAmount] = 0.2
        },
        make("airy", "Bright & Airy") { p in
            p[P.exposure] = 0.5; p[P.contrast] = -0.15; p[P.highlights] = -0.25; p[P.shadows] = 0.4
            p[P.whites] = 0.15; p[P.fade] = 0.15; p[P.saturation] = -0.1; p[P.vibrance] = 0.1
            p[P.temp] = 0.05; p[P.hsl("green", "s")] = -0.2
        },
        make("vintage", "Vintage Fade", curve: pts([(0, 0.08), (0.3, 0.30), (0.75, 0.78), (1, 0.93)])) { p in
            p[P.temp] = 0.25; p[P.saturation] = -0.2; p[P.fade] = 0.35; p[P.contrast] = -0.05
            p[P.grade("s", "hue")] = 0.5; p[P.grade("s", "sat")] = 0.15
            p[P.grade("h", "hue")] = 0.12; p[P.grade("h", "sat")] = 0.3
            p[P.grainAmount] = 0.35; p[P.vignette] = 0.3
        },
        make("matte", "Cinematic Matte", curve: pts([(0, 0.07), (0.3, 0.28), (0.7, 0.74), (1, 0.94)])) { p in
            p[P.contrast] = 0.1; p[P.saturation] = -0.15; p[P.blacks] = 0.1
            p[P.grade("s", "hue")] = 0.55; p[P.grade("s", "sat")] = 0.25
            p[P.grade("h", "hue")] = 0.09; p[P.grade("h", "sat")] = 0.2
            p[P.grainAmount] = 0.15
        },
        make("golden", "Golden Hour") { p in
            p[P.exposure] = 0.15; p[P.temp] = 0.45; p[P.tint] = 0.05; p[P.contrast] = 0.1
            p[P.highlights] = -0.15; p[P.shadows] = 0.2; p[P.vibrance] = 0.2
            p[P.grade("h", "hue")] = 0.09; p[P.grade("h", "sat")] = 0.35
            p[P.hsl("yellow", "s")] = 0.15; p[P.glow] = 0.15
        },
        make("noir", "Film Noir B/N", curve: pts([(0, 0), (0.25, 0.16), (0.75, 0.84), (1, 1)])) { p in
            p[P.saturation] = -1; p[P.contrast] = 0.3; p[P.blacks] = -0.2
            p[P.grainAmount] = 0.45; p[P.grainSize] = 0.4; p[P.vignette] = 0.4
        },
        make("mattebw", "B/N Mate") { p in
            p[P.saturation] = -1; p[P.fade] = 0.3; p[P.contrast] = 0.05; p[P.shadows] = 0.15
            p[P.grainAmount] = 0.3; p[P.grainSize] = 0.3
        },
        make("cross", "Cross Process", curve: pts([(0, 0), (0.25, 0.14), (0.75, 0.88), (1, 1)])) { p in
            p[P.contrast] = 0.2; p[P.saturation] = 0.2
            p[P.temp] = -0.1; p[P.tint] = -0.2
            p[P.grade("s", "hue")] = 0.45; p[P.grade("s", "sat")] = 0.35
            p[P.grade("h", "hue")] = 0.15; p[P.grade("h", "sat")] = 0.4
            p[P.grainAmount] = 0.25
        },
        make("pastel", "Pastel Dream") { p in
            p[P.exposure] = 0.25; p[P.contrast] = -0.25; p[P.saturation] = -0.15; p[P.fade] = 0.3
            p[P.shadows] = 0.3; p[P.temp] = -0.05; p[P.tint] = 0.15
            p[P.grade("s", "hue")] = 0.78; p[P.grade("s", "sat")] = 0.2
            p[P.grade("h", "hue")] = 0.1; p[P.grade("h", "sat")] = 0.15
            p[P.glow] = 0.3; p[P.clarity] = -0.2
        },
        make("urban", "Urban Grit") { p in
            p[P.contrast] = 0.4; p[P.saturation] = -0.3; p[P.clarity] = 0.35; p[P.texture] = 0.3
            p[P.highlights] = -0.2; p[P.blacks] = -0.15; p[P.temp] = -0.08
            p[P.grainAmount] = 0.4; p[P.vignette] = 0.3; p[P.sharpness] = 0.3
        },
        make("portrait", "Warm Portrait") { p in
            p[P.exposure] = 0.15; p[P.contrast] = -0.05; p[P.temp] = 0.18; p[P.tint] = 0.03
            p[P.shadows] = 0.2; p[P.highlights] = -0.1; p[P.texture] = -0.2; p[P.clarity] = -0.1
            p[P.hsl("orange", "s")] = -0.1; p[P.hsl("orange", "l")] = 0.15
            p[P.hsl("green", "s")] = -0.3; p[P.vibrance] = 0.1
        },
        make("bluehour", "Blue Hour") { p in
            p[P.temp] = -0.4; p[P.tint] = -0.05; p[P.contrast] = 0.15; p[P.exposure] = -0.1
            p[P.saturation] = 0.05
            p[P.grade("s", "hue")] = 0.62; p[P.grade("s", "sat")] = 0.35
            p[P.grade("h", "hue")] = 0.55; p[P.grade("h", "sat")] = 0.15
            p[P.hsl("blue", "l")] = -0.2; p[P.vignette] = 0.25
        },
        make("vivid", "Vivid Travel") { p in
            p[P.contrast] = 0.2; p[P.saturation] = 0.25; p[P.vibrance] = 0.35
            p[P.dehaze] = 0.2; p[P.clarity] = 0.2; p[P.highlights] = -0.15; p[P.shadows] = 0.15
            p[P.hsl("blue", "s")] = 0.2; p[P.hsl("green", "s")] = 0.15; p[P.sharpness] = 0.25
        },
        make("sunset", "Sunset Glow") { p in
            p[P.temp] = 0.35; p[P.tint] = 0.2; p[P.contrast] = 0.15; p[P.saturation] = 0.15
            p[P.grade("s", "hue")] = 0.8; p[P.grade("s", "sat")] = 0.3
            p[P.grade("h", "hue")] = 0.05; p[P.grade("h", "sat")] = 0.45
            p[P.hsl("orange", "s")] = 0.2; p[P.hsl("magenta", "s")] = 0.2
            p[P.halation] = 0.3; p[P.glow] = 0.25; p[P.vignette] = 0.2
        }
    ]
}
