import CoreImage
import CoreImage.CIFilterBuiltins

/// Borrador de objetos con métodos clásicos (sin IA): sanar rellena con el entorno y clonar copia otra zona.
enum Retouch {
    /// Relleno por pirámide (push-pull) con textura de ruido igualada al entorno.
    /// - pixels: RGBA8 opaco (w×h). - mask: 0...1 (w×h). Devuelve RGBA8 premultiplicado cuyo alfa es la zona cambiada.
    static func heal(pixels: [UInt8], mask: [Float], width w: Int, height h: Int, seed: UInt32 = 7) -> [UInt8] {
        let n = w * h
        guard pixels.count >= n * 4, mask.count >= n, w > 0, h > 0 else { return [UInt8](repeating: 0, count: n * 4) }

        // Agujero = máscara > 0.2, ensanchado 2 px.
        var hole = [Float](repeating: 0, count: n)
        for i in 0..<n where mask[i] > 0.2 { hole[i] = 1 }
        hole = dilate(hole, w, h, 2)

        // Nivel 0: color conocido (sumas) y peso.
        var sumV = [Float](repeating: 0, count: n * 3)
        var sumW = [Float](repeating: 0, count: n)
        for i in 0..<n where hole[i] < 0.5 {
            sumW[i] = 1
            for c in 0..<3 { sumV[i * 3 + c] = Float(pixels[i * 4 + c]) / 255 }
        }

        struct Level { var w: Int; var h: Int; var v: [Float]; var wt: [Float] }
        var levels = [Level(w: w, h: h, v: sumV, wt: sumW)]
        while let last = levels.last, max(last.w, last.h) > 2, levels.count < 14 {
            let nw = (last.w + 1) / 2, nh = (last.h + 1) / 2
            var v = [Float](repeating: 0, count: nw * nh * 3)
            var wt = [Float](repeating: 0, count: nw * nh)
            for y in 0..<last.h {
                for x in 0..<last.w {
                    let j = (y / 2) * nw + (x / 2), i = y * last.w + x
                    wt[j] += last.wt[i]
                    for c in 0..<3 { v[j * 3 + c] += last.v[i * 3 + c] }
                }
            }
            levels.append(Level(w: nw, h: nh, v: v, wt: wt))
        }

        // Subida: color normalizado de cada nivel, rellenando los huecos con el nivel más grueso.
        var up = [Float]()
        var upW = 0, upH = 0
        for l in stride(from: levels.count - 1, through: 0, by: -1) {
            let lv = levels[l]
            let area = Float(1 << (2 * l))
            var color = [Float](repeating: 0.5, count: lv.w * lv.h * 3)
            for y in 0..<lv.h {
                for x in 0..<lv.w {
                    let i = y * lv.w + x
                    let cover = min(lv.wt[i] / area, 1)
                    var fallback: [Float] = [0.5, 0.5, 0.5]
                    if !up.isEmpty {
                        let fx = (Float(x) + 0.5) / 2 - 0.5, fy = (Float(y) + 0.5) / 2 - 0.5
                        fallback = sample(up, upW, upH, fx, fy)
                    }
                    for c in 0..<3 {
                        let own = lv.wt[i] > 0 ? lv.v[i * 3 + c] / lv.wt[i] : fallback[c]
                        color[i * 3 + c] = own * cover + fallback[c] * (1 - cover)
                    }
                }
            }
            up = color; upW = lv.w; upH = lv.h
        }

        // Textura: desviación del detalle fino en la zona conocida.
        var acc: Float = 0, count: Float = 0
        for y in 1..<max(h - 1, 1) {
            for x in 1..<max(w - 1, 1) {
                let i = y * w + x
                if hole[i] > 0.5 { continue }
                var m: Float = 0
                var near = false
                for dy in -1...1 { for dx in -1...1 {
                    let j = (y + dy) * w + (x + dx)
                    if hole[j] > 0.5 { near = true }
                    m += Float(pixels[j * 4 + 1]) / 255
                } }
                if near { continue }
                let d = Float(pixels[i * 4 + 1]) / 255 - m / 9
                acc += d * d; count += 1
            }
        }
        let amp = count > 0 ? min((acc / count).squareRoot() * 1.6, 0.08) : 0

        // Alfa suave alrededor del agujero.
        let alpha = GrayMask.box(hole, w, h, 3)

        var out = [UInt8](repeating: 0, count: n * 4)
        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x
                let a = min(alpha[i] * 1.6, 1)
                if a <= 0.002 { continue }
                let noise = (rnd(x, y, seed) + rnd(x, y, seed &+ 1) + rnd(x, y, seed &+ 2) - 1.5) * 2 * amp * (hole[i] > 0.5 ? 1 : 0.5)
                for c in 0..<3 {
                    let v = min(max(up[i * 3 + c] + noise, 0), 1)
                    out[i * 4 + c] = UInt8(v * a * 255)
                }
                out[i * 4 + 3] = UInt8(a * 255)
            }
        }
        return out
    }

    private static func rnd(_ x: Int, _ y: Int, _ seed: UInt32) -> Float {
        var v = UInt32(truncatingIfNeeded: x) &* 374761393 &+ UInt32(truncatingIfNeeded: y) &* 668265263 &+ seed &* 2246822519
        v = (v ^ (v >> 13)) &* 1274126177
        v ^= v >> 16
        return Float(v & 0xFFFF) / 65535
    }

    private static func sample(_ a: [Float], _ w: Int, _ h: Int, _ fx: Float, _ fy: Float) -> [Float] {
        let x0 = min(max(Int(fx.rounded(.down)), 0), w - 1), y0 = min(max(Int(fy.rounded(.down)), 0), h - 1)
        let x1 = min(x0 + 1, w - 1), y1 = min(y0 + 1, h - 1)
        let tx = min(max(fx - Float(x0), 0), 1), ty = min(max(fy - Float(y0), 0), 1)
        var out: [Float] = [0, 0, 0]
        for c in 0..<3 {
            let top = a[(y0 * w + x0) * 3 + c] * (1 - tx) + a[(y0 * w + x1) * 3 + c] * tx
            let bot = a[(y1 * w + x0) * 3 + c] * (1 - tx) + a[(y1 * w + x1) * 3 + c] * tx
            out[c] = top * (1 - ty) + bot * ty
        }
        return out
    }

    private static func dilate(_ a: [Float], _ w: Int, _ h: Int, _ r: Int) -> [Float] {
        var tmp = a, out = a
        for y in 0..<h {
            for x in 0..<w where a[y * w + x] < 0.5 {
                for k in -r...r where x + k >= 0 && x + k < w && a[y * w + x + k] > 0.5 { tmp[y * w + x] = 1; break }
            }
        }
        for y in 0..<h {
            for x in 0..<w where tmp[y * w + x] < 0.5 {
                for k in -r...r where y + k >= 0 && y + k < h && tmp[(y + k) * w + x] > 0.5 { out[y * w + x] = 1; break }
            }
        }
        return out
    }

    // MARK: - Core Image

    /// Aplica todas las zonas de retoque a la imagen (origen en 0,0).
    static func apply(_ input: CIImage, spots: [RetouchSpot], context: CIContext, seed: Double) -> CIImage {
        var img = input
        let ext = input.extent
        for (n, spot) in spots.enumerated() where !spot.strokes.isEmpty {
            img = spot.clone ? clone(img, spot, ext) : healSpot(img, spot, ext, context, seed: UInt32(truncatingIfNeeded: n + Int(seed * 1000)))
        }
        return img.cropped(to: ext)
    }

    private static func clone(_ img: CIImage, _ spot: RetouchSpot, _ ext: CGRect) -> CIImage {
        let sc = min(1.0, 1024.0 / Double(max(ext.width, ext.height)))
        let size = CGSize(width: max(1, (ext.width * sc).rounded()), height: max(1, (ext.height * sc).rounded()))
        guard var mask = MaskRaster.brush(spot.strokes, canvas: size)?.blurred(radius: 2).ciImage() else { return img }
        mask = mask.transformed(by: CGAffineTransform(scaleX: ext.width / mask.extent.width, y: ext.height / mask.extent.height))
            .transformed(by: CGAffineTransform(translationX: ext.minX, y: ext.minY))
        let tx = -CGFloat(spot.dx) * ext.width
        let ty = CGFloat(spot.dy) * ext.height
        let shifted = img.clampedToExtent().transformed(by: CGAffineTransform(translationX: tx, y: ty)).cropped(to: ext)
        let f = CIFilter.blendWithMask()
        f.inputImage = shifted
        f.backgroundImage = img
        f.maskImage = mask.cropped(to: ext)
        return (f.outputImage ?? img).cropped(to: ext)
    }

    private static func healSpot(_ img: CIImage, _ spot: RetouchSpot, _ ext: CGRect, _ context: CIContext, seed: UInt32) -> CIImage {
        let W = Double(ext.width), H = Double(ext.height)
        let short = min(W, H)
        // Zona que cubren los trazos (arriba-izquierda) más un margen para leer el entorno.
        var minX = Double.greatestFiniteMagnitude, minY = minX, maxX = -minX, maxY = -minX
        for s in spot.strokes {
            let r = s.radius * short
            for p in s.points {
                minX = min(minX, Double(p.x) * W - r); maxX = max(maxX, Double(p.x) * W + r)
                minY = min(minY, Double(p.y) * H - r); maxY = max(maxY, Double(p.y) * H + r)
            }
        }
        guard minX <= maxX else { return img }
        let pad = max(24, (maxX - minX + maxY - minY) * 0.15)
        var x0 = max(0, (minX - pad).rounded(.down)), y0 = max(0, (minY - pad).rounded(.down))
        var x1 = min(W, (maxX + pad).rounded(.up)), y1 = min(H, (maxY + pad).rounded(.up))
        // Regiones grandes se limitan para no gastar memoria.
        let maxDim = 1400.0
        if x1 - x0 > maxDim { let c = (minX + maxX) / 2; x0 = max(0, c - maxDim / 2); x1 = min(W, x0 + maxDim) }
        if y1 - y0 > maxDim { let c = (minY + maxY) / 2; y0 = max(0, c - maxDim / 2); y1 = min(H, y0 + maxDim) }
        let rw = Int(x1 - x0), rh = Int(y1 - y0)
        guard rw > 4, rh > 4 else { return img }

        // Región en coordenadas de Core Image (origen abajo-izquierda).
        let rect = CGRect(x: ext.minX + CGFloat(x0), y: ext.minY + CGFloat(H - y1), width: CGFloat(rw), height: CGFloat(rh))
        guard let cg = context.createCGImage(img, from: rect),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return img }
        var px = [UInt8](repeating: 0, count: rw * rh * 4)
        let drawn = px.withUnsafeMutableBytes { ptr -> Bool in
            guard let ctx = CGContext(data: ptr.baseAddress, width: rw, height: rh, bitsPerComponent: 8, bytesPerRow: rw * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: rw, height: rh))
            return true
        }
        guard drawn,
              let mask = MaskRaster.brush(spot.strokes, canvas: CGSize(width: W, height: H),
                                          origin: CGPoint(x: x0, y: y0), size: CGSize(width: rw, height: rh)) else { return img }
        let fill = heal(pixels: px, mask: mask.data.map { Float($0) / 255 }, width: rw, height: rh, seed: seed)
        guard let provider = CGDataProvider(data: Data(fill) as CFData),
              let patch = CGImage(width: rw, height: rh, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rw * 4, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return img }
        let patchImage = CIImage(cgImage: patch).transformed(by: CGAffineTransform(translationX: rect.minX, y: rect.minY))
        return patchImage.composited(over: img).cropped(to: ext)
    }
}
