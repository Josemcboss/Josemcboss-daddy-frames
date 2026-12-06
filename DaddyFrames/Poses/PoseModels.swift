import CoreGraphics
import Foundation

/// Una figura humana por ángulos (cinemática simple). Los ángulos son absolutos, en grados, medidos desde "hacia abajo":
/// 0 = abajo, 90 = a la derecha de la pantalla, -90 = a la izquierda, 180 = arriba.
struct PoseFigure: Codable, Equatable {
    var dx: Double = 0          // desplazamiento horizontal (en alturas de persona)
    var s: Double = 1           // escala relativa
    var lean: Double = 0        // inclinación del torso
    var head: Double = 0        // inclinación extra de la cabeza
    var turn: Double = 1        // 1 = de frente, menos = girado (hombros y caderas más estrechos)
    var arms: [Double] = [-6, -3, 6, 3]    // brazo izq, antebrazo izq, brazo der, antebrazo der
    var legs: [Double] = [-3, 0, 3, 0]     // muslo izq, pantorrilla izq, muslo der, pantorrilla der
    var py: Double = 0.49       // altura de la pelvis sobre el suelo (0.49 de pie)
}

struct Pose: Codable, Identifiable, Equatable {
    var id: String
    var cat: String
    var figures: [PoseFigure]

    var name: String { L("pose.\(id)") }
}

struct PoseCatalog: Codable {
    var categories: [String]
    var poses: [Pose]

    /// Las siluetas viven en Resources/poses.json: para agregar más (hasta 200 o más) basta añadir entradas allí.
    static let shared: PoseCatalog = {
        guard let url = Bundle.main.url(forResource: "poses", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode(PoseCatalog.self, from: data) else {
            return PoseCatalog(categories: [], poses: [])
        }
        return catalog
    }()

    func poses(in category: String) -> [Pose] { poses.filter { $0.cat == category } }
}

/// Segmentos y círculos de una pose ya calculados, en unidades de "altura de persona".
struct PoseShape {
    struct Line { var a: CGPoint; var b: CGPoint; var width: CGFloat }
    struct Dot { var c: CGPoint; var r: CGFloat }
    var lines: [Line] = []
    var dots: [Dot] = []
    var bounds: CGRect = .zero
}

enum PoseGeometry {
    private static func dir(_ degrees: Double) -> CGPoint {
        let r = degrees * .pi / 180
        return CGPoint(x: sin(r), y: cos(r))
    }

    private static func step(_ p: CGPoint, _ d: CGPoint, _ len: Double, _ s: Double) -> CGPoint {
        CGPoint(x: p.x + d.x * len * s, y: p.y + d.y * len * s)
    }

    static func shape(for pose: Pose, flipped: Bool = false) -> PoseShape {
        var out = PoseShape()
        for f in pose.figures { add(f, to: &out) }
        if flipped {
            out.lines = out.lines.map { .init(a: CGPoint(x: -$0.a.x, y: $0.a.y), b: CGPoint(x: -$0.b.x, y: $0.b.y), width: $0.width) }
            out.dots = out.dots.map { .init(c: CGPoint(x: -$0.c.x, y: $0.c.y), r: $0.r) }
        }
        out.bounds = bounds(of: out)
        return out
    }

    private static func add(_ f: PoseFigure, to out: inout PoseShape) {
        let arms = f.arms.count == 4 ? f.arms : [-6, -3, 6, 3]
        let legs = f.legs.count == 4 ? f.legs : [-3, 0, 3, 0]
        let s = f.s
        let turn = 0.35 + 0.65 * f.turn
        let pelvis = CGPoint(x: f.dx, y: -f.py * s)
        let lr = f.lean * .pi / 180
        let up = CGPoint(x: sin(lr), y: -cos(lr))
        let perp = CGPoint(x: cos(lr), y: sin(lr))
        let neck = CGPoint(x: pelvis.x + up.x * 0.30 * s, y: pelvis.y + up.y * 0.30 * s)
        let hr = (f.lean + f.head) * .pi / 180
        let headC = CGPoint(x: neck.x + sin(hr) * 0.107 * s, y: neck.y - cos(hr) * 0.107 * s)
        let sh = 0.105 * s * turn, hp = 0.06 * s * turn
        let sL = CGPoint(x: neck.x - perp.x * sh, y: neck.y - perp.y * sh)
        let sR = CGPoint(x: neck.x + perp.x * sh, y: neck.y + perp.y * sh)
        let eL = step(sL, dir(arms[0]), 0.17, s), hL = step(eL, dir(arms[1]), 0.16, s)
        let eR = step(sR, dir(arms[2]), 0.17, s), hR = step(eR, dir(arms[3]), 0.16, s)
        let pL = CGPoint(x: pelvis.x - hp, y: pelvis.y), pR = CGPoint(x: pelvis.x + hp, y: pelvis.y)
        let kL = step(pL, dir(legs[0]), 0.245, s), fL = step(kL, dir(legs[1]), 0.245, s)
        let kR = step(pR, dir(legs[2]), 0.245, s), fR = step(kR, dir(legs[3]), 0.245, s)

        func line(_ a: CGPoint, _ b: CGPoint, _ w: Double) { out.lines.append(.init(a: a, b: b, width: CGFloat(w * s))) }
        line(neck, pelvis, 0.15)
        line(sL, sR, 0.06)
        line(pL, pR, 0.07)
        line(sL, pL, 0.05); line(sR, pR, 0.05)
        line(neck, headC, 0.04)
        out.dots.append(.init(c: headC, r: CGFloat(0.062 * s)))
        line(sL, eL, 0.052); line(eL, hL, 0.044)
        line(sR, eR, 0.052); line(eR, hR, 0.044)
        line(pL, kL, 0.085); line(kL, fL, 0.065)
        line(pR, kR, 0.085); line(kR, fR, 0.065)
    }

    private static func bounds(of shape: PoseShape) -> CGRect {
        var minX = CGFloat.infinity, minY = CGFloat.infinity, maxX = -CGFloat.infinity, maxY = -CGFloat.infinity
        func grow(_ p: CGPoint, _ r: CGFloat) {
            minX = min(minX, p.x - r); maxX = max(maxX, p.x + r)
            minY = min(minY, p.y - r); maxY = max(maxY, p.y + r)
        }
        for l in shape.lines { grow(l.a, l.width / 2); grow(l.b, l.width / 2) }
        for d in shape.dots { grow(d.c, d.r) }
        guard minX.isFinite, maxX.isFinite else { return .zero }
        let pad: CGFloat = 0.03
        return CGRect(x: minX - pad, y: minY - pad, width: maxX - minX + pad * 2, height: maxY - minY + pad * 2)
    }
}
