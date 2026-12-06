import Foundation

/// Un look es sólo un punto de partida: un conjunto de parámetros que se puede desarmar y ajustar.
struct FilmLook: Identifiable {
    let id: String
    let name: String
    let params: DevelopParams
}

enum FilmLooks {
    private static func make(_ id: String, _ name: String, curve: [CurvePoint]? = nil,
                             _ build: (inout DevelopParams) -> Void) -> FilmLook {
        var p = DevelopParams()
        p.lookID = id
        build(&p)
        if let curve { p.curves["rgb"] = curve }
        return FilmLook(id: id, name: name, params: p)
    }

    private static func pts(_ a: [(Double, Double)]) -> [CurvePoint] { a.map { CurvePoint(x: $0.0, y: $0.1) } }

    static let none = make("none", "Original") { _ in }

    static let all: [FilmLook] = [
        none,
        make("gold200", "Gold 200", curve: pts([(0, 0.04), (0.25, 0.24), (0.75, 0.80), (1, 0.97)])) { p in
            p[P.temp] = 0.35; p[P.tint] = 0.05; p[P.contrast] = 0.12; p[P.saturation] = 0.12
            p[P.fade] = 0.18; p[P.shadows] = 0.1
            p[P.grade("s", "hue")] = 0.58; p[P.grade("s", "sat")] = 0.15
            p[P.grade("h", "hue")] = 0.11; p[P.grade("h", "sat")] = 0.30
            p[P.grainAmount] = 0.35; p[P.grainSize] = 0.3; p[P.halation] = 0.15; p[P.vignette] = 0.2
        },
        make("portra400", "Portra 400") { p in
            p[P.temp] = 0.15; p[P.contrast] = -0.10; p[P.saturation] = -0.08
            p[P.fade] = 0.20; p[P.shadows] = 0.25; p[P.highlights] = -0.15
            p[P.hsl("orange", "l")] = 0.15; p[P.hsl("orange", "s")] = -0.05
            p[P.hsl("green", "h")] = 0.2; p[P.hsl("green", "s")] = -0.25
            p[P.grade("s", "hue")] = 0.50; p[P.grade("s", "sat")] = 0.10
            p[P.grainAmount] = 0.2; p[P.grainSize] = 0.2
        },
        make("ektar100", "Ektar 100") { p in
            p[P.contrast] = 0.25; p[P.saturation] = 0.35; p[P.blacks] = -0.1
            p[P.temp] = 0.05; p[P.hsl("red", "s")] = 0.2; p[P.hsl("blue", "s")] = 0.2
            p[P.grainAmount] = 0.12; p[P.grainSize] = 0.1; p[P.vignette] = 0.15
        },
        make("superia", "Superia 400") { p in
            p[P.temp] = -0.10; p[P.tint] = -0.25; p[P.contrast] = 0.15; p[P.saturation] = 0.15
            p[P.fade] = 0.12
            p[P.hsl("green", "h")] = -0.3; p[P.hsl("green", "s")] = 0.2
            p[P.grade("s", "hue")] = 0.42; p[P.grade("s", "sat")] = 0.22
            p[P.grade("h", "hue")] = 0.90; p[P.grade("h", "sat")] = 0.12
            p[P.grainAmount] = 0.4; p[P.grainSize] = 0.35
        },
        make("cine800", "Cine 800T", curve: pts([(0, 0.02), (0.3, 0.26), (0.7, 0.78), (1, 1)])) { p in
            p[P.temp] = -0.35; p[P.tint] = -0.1; p[P.contrast] = 0.15; p[P.saturation] = 0.05
            p[P.exposure] = 0.1
            p[P.grade("s", "hue")] = 0.52; p[P.grade("s", "sat")] = 0.35
            p[P.grade("h", "hue")] = 0.05; p[P.grade("h", "sat")] = 0.35
            p[P.halation] = 0.75; p[P.glow] = 0.25
            p[P.grainAmount] = 0.45; p[P.grainSize] = 0.4; p[P.vignette] = 0.25
        },
        make("velvia", "Velvia") { p in
            p[P.contrast] = 0.35; p[P.saturation] = 0.5; p[P.blacks] = -0.15; p[P.whites] = 0.05
            p[P.hsl("green", "s")] = 0.25; p[P.hsl("red", "s")] = 0.2
            p[P.grainAmount] = 0.1; p[P.vignette] = 0.2
        },
        make("polaroid", "Instant", curve: pts([(0, 0.08), (0.3, 0.30), (0.75, 0.80), (1, 0.94)])) { p in
            p[P.temp] = 0.25; p[P.tint] = 0.1; p[P.contrast] = -0.05; p[P.saturation] = -0.12
            p[P.fade] = 0.35
            p[P.grade("s", "hue")] = 0.55; p[P.grade("s", "sat")] = 0.25
            p[P.grainAmount] = 0.25; p[P.grainSize] = 0.25
            p[P.vignette] = 0.4; p[P.leakAmount] = 0.25; p[P.leakVariant] = 1; p[P.dust] = 0.2
        },
        make("disposable", "Desechable") { p in
            p[P.temp] = 0.12; p[P.contrast] = 0.3; p[P.saturation] = 0.1; p[P.highlights] = 0.1
            p[P.blacks] = -0.1; p[P.exposure] = 0.15
            p[P.grainAmount] = 0.5; p[P.grainSize] = 0.45; p[P.vignette] = 0.55; p[P.glow] = 0.2
            p[P.dust] = 0.25; p[P.scratches] = 0.12
        },
        make("trix", "Tri-X B/N", curve: pts([(0, 0), (0.25, 0.19), (0.75, 0.82), (1, 1)])) { p in
            p[P.saturation] = -1; p[P.contrast] = 0.3; p[P.blacks] = -0.1
            p[P.grainAmount] = 0.65; p[P.grainSize] = 0.5; p[P.vignette] = 0.3
        },
        make("noir", "Noir suave") { p in
            p[P.saturation] = -1; p[P.contrast] = 0.1; p[P.fade] = 0.25; p[P.shadows] = 0.15
            p[P.grade("s", "hue")] = 0.6; p[P.grade("s", "sat")] = 0.08
            p[P.grainAmount] = 0.3; p[P.grainSize] = 0.3; p[P.glow] = 0.2; p[P.dust] = 0.25
        },
        make("super8", "Súper 8") { p in
            p[P.temp] = 0.3; p[P.contrast] = 0.1; p[P.saturation] = -0.1; p[P.fade] = 0.3
            p[P.grade("h", "hue")] = 0.1; p[P.grade("h", "sat")] = 0.3
            p[P.grainAmount] = 0.7; p[P.grainSize] = 0.6; p[P.vignette] = 0.5
            p[P.scratches] = 0.4; p[P.dust] = 0.4; p[P.leakAmount] = 0.3; p[P.leakVariant] = 2
            p[P.motion] = 0.05; p[P.halation] = 0.3
        },
    ]

    static func look(id: String?) -> FilmLook? { all.first { $0.id == id } }
}
