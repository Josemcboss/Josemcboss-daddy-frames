import CoreImage
import CoreImage.CIFilterBuiltins

/// Recorte, enderezar, rotar, perspectiva y tamaño de exportación. Todo son parámetros.
enum Geo {
    static let angle = "crop.angle"       // grados, -45...45 (+ = en sentido horario)
    static let rotate = "crop.rotate"     // giros de 90° (0...3)
    static let flip = "crop.flip"         // 0/1 espejo horizontal
    static let vert = "crop.vert"         // -1...1 perspectiva vertical
    static let horiz = "crop.horiz"       // -1...1 perspectiva horizontal
    static let ratio = "crop.ratio"       // índice en `ratios`
    static let ratioSwap = "crop.swap"         // 0/1 gira la proporción (vertical ↔ horizontal)
    static let zoom = "crop.zoom"         // 0...3 (zoom adicional = 1 + valor)
    static let panX = "crop.panx"         // -1...1
    static let panY = "crop.pany"         // -1...1
    static let resize = "resize.side"     // índice en `resizeSides` (solo al exportar)

    static let keys: Set<String> = [angle, rotate, flip, vert, horiz, ratio, ratioSwap, zoom, panX, panY, resize]

    struct Ratio {
        let name: String
        let longOverShort: Double?   // nil = la del original
        let landscape: Bool          // horizontal por defecto
    }

    static let ratios: [Ratio] = [
        Ratio(name: "Original", longOverShort: nil, landscape: false),
        Ratio(name: "1:1", longOverShort: 1, landscape: false),
        Ratio(name: "4:5", longOverShort: 1.25, landscape: false),
        Ratio(name: "9:16", longOverShort: 16.0 / 9.0, landscape: false),
        Ratio(name: "3:4", longOverShort: 4.0 / 3.0, landscape: false),
        Ratio(name: "2:3", longOverShort: 1.5, landscape: false),
        Ratio(name: "16:9", longOverShort: 16.0 / 9.0, landscape: true),
        Ratio(name: "1.91:1", longOverShort: 1.91, landscape: true)
    ]

    /// Lado largo al exportar (0 = tamaño original).
    static let resizeSides: [Int] = [0, 1080, 1350, 1920, 2048, 3000, 4096]

    static func resizeSide(_ p: DevelopParams) -> Int? {
        let i = Int(p[resize].rounded())
        guard i > 0, i < resizeSides.count else { return nil }
        return resizeSides[i]
    }

    static func isActive(_ p: DevelopParams) -> Bool {
        p[angle] != 0 || Int(p[rotate].rounded()) % 4 != 0 || p[flip] != 0 || p[vert] != 0
            || p[horiz] != 0 || Int(p[ratio].rounded()) != 0 || p[zoom] != 0 || p[panX] != 0 || p[panY] != 0
    }

    /// Factor del mayor rectángulo centrado, con el mismo aspecto, que cabe sin bordes vacíos
    /// tras enderezar y corregir la perspectiva.
    static func autoFactor(width w: Double, height h: Double, degrees: Double, vert v: Double, horiz hz: Double) -> Double {
        let t = abs(degrees) * .pi / 180
        var k = 1.0
        if t > 1e-6 {
            let k1 = 1 / (cos(t) + (h / w) * sin(t))
            let k2 = 1 / (cos(t) + (w / h) * sin(t))
            k = min(k1, k2)
        }
        let dv = abs(v) * 0.15
        let dh = abs(hz) * 0.15
        k *= (1 - dv) / (1 + dv) * (1 - dh) / (1 + dh)
        // Pequeño margen solo si hay giro o perspectiva (los bordes quedan interpolados).
        return min(k, 1) * (t > 1e-6 || dv > 0 || dh > 0 ? 0.995 : 1)
    }

    /// Tamaño de la imagen tras girar 90°, enderezar y corregir perspectiva (antes del recorte libre).
    static func baseSize(source: CGSize, _ p: DevelopParams) -> CGSize {
        var w = Double(source.width), h = Double(source.height)
        if Int(p[rotate].rounded()) % 2 != 0 { swap(&w, &h) }
        let k = autoFactor(width: w, height: h, degrees: p[angle], vert: p[vert], horiz: p[horiz])
        return CGSize(width: w * k, height: h * k)
    }

    /// Rectángulo del recorte (origen abajo-izquierda, como Core Image) dentro de una imagen W×H.
    static func cropRect(width W: Double, height H: Double, _ p: DevelopParams) -> CGRect {
        let idx = min(max(Int(p[ratio].rounded()), 0), ratios.count - 1)
        let r = ratios[idx]
        var aspect = W / H
        if let long = r.longOverShort {
            var portrait = r.landscape ? false : (H >= W)
            if p[ratioSwap] > 0.5 { portrait.toggle() }
            aspect = portrait ? 1 / long : long
        }
        var w0 = W, h0 = H
        if W / H > aspect { w0 = H * aspect } else { h0 = W / aspect }
        let z = 1 + max(p[zoom], 0)
        let w = w0 / z, h = h0 / z
        let px = min(max(p[panX], -1), 1), py = min(max(p[panY], -1), 1)
        let cx = W / 2 + px * (W - w) / 2
        let cy = H / 2 + py * (H - h) / 2
        return CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h)
    }

    static func apply(_ input: CIImage, _ p: DevelopParams) -> CIImage {
        guard isActive(p) else { return input }
        var img = input.transformed(by: CGAffineTransform(translationX: -input.extent.minX, y: -input.extent.minY))

        // Giros de 90° (horario) y espejo
        let q = ((Int(p[rotate].rounded()) % 4) + 4) % 4
        if q != 0 {
            img = img.transformed(by: CGAffineTransform(rotationAngle: -CGFloat(q) * .pi / 2))
            img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
        }
        if p[flip] > 0.5 {
            img = img.transformed(by: CGAffineTransform(scaleX: -1, y: 1))
            img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
        }
        let w = Double(img.extent.width), h = Double(img.extent.height)
        let cx = w / 2, cy = h / 2

        // Perspectiva
        let v = p[vert], hz = p[horiz]
        if abs(v) > 1e-6 || abs(hz) > 1e-6 {
            let d = 0.15 * w * abs(v)
            let e = 0.15 * h * abs(hz)
            var tl = CGPoint(x: 0, y: h), tr = CGPoint(x: w, y: h)
            var bl = CGPoint(x: 0, y: 0), br = CGPoint(x: w, y: 0)
            if v > 0 { tl.x += d; tr.x -= d } else { bl.x += d; br.x -= d }
            if hz > 0 { tr.y -= e; br.y += e } else { tl.y -= e; bl.y += e }
            let f = CIFilter.perspectiveTransform()
            f.inputImage = img
            f.topLeft = tl
            f.topRight = tr
            f.bottomLeft = bl
            f.bottomRight = br
            img = f.outputImage ?? img
        }

        // Enderezar: gira alrededor del centro
        let deg = p[angle]
        if abs(deg) > 1e-6 {
            var t = CGAffineTransform(translationX: cx, y: cy)
            t = t.rotated(by: -CGFloat(deg) * .pi / 180)
            t = t.translatedBy(x: -cx, y: -cy)
            img = img.transformed(by: t)
        }

        // Recorte automático sin bordes vacíos, y luego el recorte del usuario
        let k = autoFactor(width: w, height: h, degrees: deg, vert: v, horiz: hz)
        let bw = w * k, bh = h * k
        let auto = CGRect(x: cx - bw / 2, y: cy - bh / 2, width: bw, height: bh)
        let user = cropRect(width: bw, height: bh, p)
        let rect = CGRect(x: auto.minX + user.minX, y: auto.minY + user.minY, width: user.width, height: user.height)
        img = img.cropped(to: rect)
        return img.transformed(by: CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
    }
}
