import CoreGraphics
import Foundation

/// Lógica pura de "Find the Shot" (sin cámara ni Vision), para poder probarla.
/// Todos los rectángulos son normalizados 0...1 con origen arriba a la izquierda.

enum FindMode: String, CaseIterable, Identifiable {
    case off, auto, yours
    var id: String { rawValue }
}

/// Convierte entre el fotograma completo de la cámara y lo que se ve en el visor
/// (el visor recorta el fotograma cuando la relación es distinta).
enum FrameMap {
    /// `f` = proporción (ancho/alto) del fotograma; `r` = proporción del visor.
    static func toView(_ p: CGPoint, frame f: CGFloat, view r: CGFloat) -> CGPoint {
        var x = p.x, y = p.y
        if r > f, f > 0 { y = 0.5 + (y - 0.5) * (r / f) } else if r < f, r > 0 { x = 0.5 + (x - 0.5) * (f / r) }
        return CGPoint(x: x, y: y)
    }

    static func toFrame(_ p: CGPoint, frame f: CGFloat, view r: CGFloat) -> CGPoint {
        var x = p.x, y = p.y
        if r > f, r > 0 { y = 0.5 + (y - 0.5) * (f / r) } else if r < f, f > 0 { x = 0.5 + (x - 0.5) * (r / f) }
        return CGPoint(x: x, y: y)
    }

    static func rectToView(_ rect: CGRect, frame f: CGFloat, view r: CGFloat) -> CGRect {
        let a = toView(CGPoint(x: rect.minX, y: rect.minY), frame: f, view: r)
        let b = toView(CGPoint(x: rect.maxX, y: rect.maxY), frame: f, view: r)
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }

    static func rectToFrame(_ rect: CGRect, frame f: CGFloat, view r: CGFloat) -> CGRect {
        let a = toFrame(CGPoint(x: rect.minX, y: rect.minY), frame: f, view: r)
        let b = toFrame(CGPoint(x: rect.maxX, y: rect.maxY), frame: f, view: r)
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }
}

enum Guidance: Equatable {
    case aligned
    case searching
    case moveLeft, moveRight, tiltUp, tiltDown
    case zoomIn, zoomOut

    var key: String {
        switch self {
        case .aligned: return "find.aligned"
        case .searching: return "find.searching"
        case .moveLeft: return "find.moveLeft"
        case .moveRight: return "find.moveRight"
        case .tiltUp: return "find.tiltUp"
        case .tiltDown: return "find.tiltDown"
        case .zoomIn: return "find.zoomIn"
        case .zoomOut: return "find.zoomOut"
        }
    }

    var symbol: String {
        switch self {
        case .aligned: return "checkmark.circle.fill"
        case .searching: return "viewfinder"
        case .moveLeft: return "arrow.left"
        case .moveRight: return "arrow.right"
        case .tiltUp: return "arrow.up"
        case .tiltDown: return "arrow.down"
        case .zoomIn: return "plus.magnifyingglass"
        case .zoomOut: return "minus.magnifyingglass"
        }
    }

    /// Indica cómo mover el teléfono para que el sujeto llegue al marco.
    /// Si el sujeto está a la derecha del marco, hay que girar el teléfono a la derecha, y así con el resto.
    /// `slack` agranda las tolerancias (para no parpadear al salir de "alineado").
    static func compute(subject: CGRect, target: CGRect, slack: CGFloat = 1) -> Guidance {
        let tol: CGFloat = 0.05 * slack
        let dx = subject.midX - target.midX
        let dy = subject.midY - target.midY
        let ts = target.width * target.height
        let ratio = ts > 0 ? sqrt(max(subject.width * subject.height, 0) / ts) : 1
        let lo: CGFloat = 0.85 / slack, hi: CGFloat = 1.18 * slack
        let scaleErr = ratio > hi ? ratio - 1 : (ratio < lo ? 1 - ratio : 0)
        if abs(dx) <= tol, abs(dy) <= tol, scaleErr == 0 { return .aligned }
        // Se corrige primero lo que más se aleja (en proporción del tamaño del marco).
        let ex = abs(dx) > tol ? abs(dx) : 0
        let ey = abs(dy) > tol ? abs(dy) : 0
        let es = scaleErr * 0.5
        if ex >= ey, ex >= es, ex > 0 { return dx > 0 ? .moveRight : .moveLeft }
        if ey >= es, ey > 0 { return dy > 0 ? .tiltDown : .tiltUp }
        return ratio > 1 ? .zoomOut : .zoomIn
    }
}

/// Sugiere el marco ideal para un sujeto: tamaño razonable y colocado en un punto fuerte de tercios.
enum AutoTarget {
    struct Choice: Equatable { var xIndex: Int; var yIndex: Int }   // 0 = 1/3, 1 = 2/3

    static let thirds: [CGFloat] = [1.0 / 3.0, 2.0 / 3.0]

    static func suggest(subject: CGRect, previous: Choice?) -> (rect: CGRect, choice: Choice) {
        // Tamaño: el del sujeto, pero ni diminuto ni gigante.
        var h = min(max(subject.height, 0.28), 0.72)
        var w = subject.height > 0 ? subject.width * h / subject.height : subject.width
        if w > 0.8 { h *= 0.8 / w; w = 0.8 }
        w = max(w, 0.12)

        let tall = subject.height > subject.width
        let xIndex = pick(subject.midX, previous?.xIndex)
        var cy: CGFloat = 0.45
        var yIndex = 0
        if !tall {
            yIndex = pick(subject.midY, previous?.yIndex)
            cy = thirds[yIndex]
        }
        let center = CGPoint(x: thirds[xIndex], y: cy)
        var rect = CGRect(x: center.x - w / 2, y: center.y - h / 2, width: w, height: h)
        rect.origin.x = min(max(rect.minX, 0.02), 0.98 - w)
        rect.origin.y = min(max(rect.minY, 0.02), 0.98 - h)
        return (rect, Choice(xIndex: xIndex, yIndex: yIndex))
    }

    /// Elige 1/3 o 2/3 con histéresis: solo cambia si el otro punto queda claramente más cerca.
    private static func pick(_ value: CGFloat, _ previous: Int?) -> Int {
        let near = abs(value - thirds[0]) <= abs(value - thirds[1]) ? 0 : 1
        guard let prev = previous, prev != near else { return near }
        let gain = abs(value - thirds[prev]) - abs(value - thirds[near])
        return gain > 0.08 ? near : prev
    }
}

/// Convierte lo que detecta Vision en el recuadro del sujeto.
enum SubjectBox {
    /// Una cara es pequeña: se amplía para incluir cabeza y hombros.
    static func fromFace(_ face: CGRect) -> CGRect {
        let w = face.width * 2.0, h = face.height * 2.6
        var r = CGRect(x: face.midX - w / 2, y: face.minY - face.height * 0.35, width: w, height: h)
        r = r.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        return r.isNull ? face : r
    }

    /// Vision usa origen abajo a la izquierda; el visor usa arriba a la izquierda.
    static func flip(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: 1 - r.maxY, width: r.width, height: r.height)
    }

    static func clamp(_ r: CGRect, minSize: CGFloat = 0.08) -> CGRect {
        var out = r
        out.size.width = min(max(r.width, minSize), 1)
        out.size.height = min(max(r.height, minSize), 1)
        out.origin.x = min(max(r.minX, 0), 1 - out.width)
        out.origin.y = min(max(r.minY, 0), 1 - out.height)
        return out
    }
}
