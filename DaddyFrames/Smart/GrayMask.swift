import CoreImage
import CoreGraphics
import CoreVideo
import ImageIO
import UniformTypeIdentifiers

/// Máscara de un canal (0 = nada, 255 = todo), con la primera fila arriba.
struct GrayMask {
    var width: Int
    var height: Int
    var data: [UInt8]

    init(width: Int, height: Int, data: [UInt8]? = nil) {
        self.width = max(width, 1)
        self.height = max(height, 1)
        self.data = data ?? [UInt8](repeating: 0, count: self.width * self.height)
    }

    /// Dibuja la imagen en un contexto de grises (el orden de filas queda fijo y conocido).
    init?(cgImage: CGImage, maxSide: Int? = nil) {
        var w = cgImage.width, h = cgImage.height
        if let maxSide, max(w, h) > maxSide {
            let s = Double(maxSide) / Double(max(w, h))
            w = max(1, Int(Double(w) * s)); h = max(1, Int(Double(h) * s))
        }
        var buf = [UInt8](repeating: 0, count: w * h)
        let ok = buf.withUnsafeMutableBytes { ptr -> Bool in
            guard let ctx = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        self.init(width: w, height: h, data: buf)
    }

    /// Máscara de Vision: un canal de 8 bits o de 32 bits en coma flotante.
    init?(pixelBuffer pb: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        let bpr = CVPixelBufferGetBytesPerRow(pb)
        guard w > 0, h > 0, let base = CVPixelBufferGetBaseAddress(pb) else { return nil }
        var out = [UInt8](repeating: 0, count: w * h)
        switch CVPixelBufferGetPixelFormatType(pb) {
        case kCVPixelFormatType_OneComponent8:
            for y in 0..<h {
                let row = base.advanced(by: y * bpr).assumingMemoryBound(to: UInt8.self)
                for x in 0..<w { out[y * w + x] = row[x] }
            }
        case kCVPixelFormatType_OneComponent32Float:
            for y in 0..<h {
                let row = base.advanced(by: y * bpr).assumingMemoryBound(to: Float.self)
                for x in 0..<w { out[y * w + x] = UInt8(min(max(row[x], 0), 1) * 255) }
            }
        default:
            return nil
        }
        self.init(width: w, height: h, data: out)
    }

    var coverage: Double {
        guard !data.isEmpty else { return 0 }
        var sum = 0
        for v in data where v > 127 { sum += 1 }
        return Double(sum) / Double(data.count)
    }

    func inverted() -> GrayMask {
        GrayMask(width: width, height: height, data: data.map { 255 - $0 })
    }

    func value(atX x: Double, y: Double) -> Double {
        let ix = min(max(Int(x * Double(width)), 0), width - 1)
        let iy = min(max(Int(y * Double(height)), 0), height - 1)
        return Double(data[iy * width + ix]) / 255
    }

    var cgImage: CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.linearGray),
              let provider = CGDataProvider(data: Data(data) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Los valores se leen tal cual (gris lineal), sin curva de gamma.
    func ciImage() -> CIImage? {
        guard let cg = cgImage else { return nil }
        return CIImage(cgImage: cg)
    }

    func writePNG(to url: URL) -> Bool {
        guard let cg = cgImage,
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(dest, cg, nil)
        return CGImageDestinationFinalize(dest)
    }

    /// Desenfoque de caja separable (radio en píxeles).
    func blurred(radius r: Int) -> GrayMask {
        guard r > 0 else { return self }
        var a = data.map { Float($0) }
        a = Self.box(a, width, height, r)
        return GrayMask(width: width, height: height, data: a.map { UInt8(min(max($0, 0), 255)) })
    }

    static func box(_ src: [Float], _ w: Int, _ h: Int, _ r: Int) -> [Float] {
        guard r > 0 else { return src }
        var tmp = [Float](repeating: 0, count: src.count)
        var out = [Float](repeating: 0, count: src.count)
        let n = Float(2 * r + 1)
        for y in 0..<h {
            let row = y * w
            var sum: Float = 0
            for k in -r...r { sum += src[row + min(max(k, 0), w - 1)] }
            for x in 0..<w {
                tmp[row + x] = sum / n
                sum += src[row + min(x + r + 1, w - 1)] - src[row + max(x - r, 0)]
            }
        }
        for x in 0..<w {
            var sum: Float = 0
            for k in -r...r { sum += tmp[min(max(k, 0), h - 1) * w + x] }
            for y in 0..<h {
                out[y * w + x] = sum / n
                sum += tmp[min(y + r + 1, h - 1) * w + x] - tmp[max(y - r, 0) * w + x]
            }
        }
        return out
    }
}

/// Dibujo de pinceladas a una máscara (CPU, sin Core Image).
enum MaskRaster {
    /// - canvas: tamaño en píxeles del «mundo» normalizado (0...1 se escala a este tamaño).
    /// - origin / size: parte del mundo que se dibuja (para retocar solo una zona).
    static func brush(_ strokes: [BrushStroke], canvas: CGSize, origin: CGPoint = .zero, size: CGSize? = nil) -> GrayMask? {
        let out = size ?? canvas
        let w = max(Int(out.width.rounded()), 1), h = max(Int(out.height.rounded()), 1)
        var buf = [UInt8](repeating: 0, count: w * h)
        let short = Double(min(canvas.width, canvas.height))
        let ok = buf.withUnsafeMutableBytes { ptr -> Bool in
            guard let ctx = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.translateBy(x: 0, y: CGFloat(h))
            ctx.scaleBy(x: 1, y: -1)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            for s in strokes where !s.points.isEmpty {
                let g: CGFloat = s.erase ? 0 : 1
                ctx.setStrokeColor(gray: g, alpha: 1)
                ctx.setFillColor(gray: g, alpha: 1)
                let r = max(s.radius * short, 0.5)
                let pts = s.points.map {
                    CGPoint(x: Double($0.x) * Double(canvas.width) - Double(origin.x),
                            y: Double($0.y) * Double(canvas.height) - Double(origin.y))
                }
                if pts.count == 1 {
                    ctx.fillEllipse(in: CGRect(x: pts[0].x - r, y: pts[0].y - r, width: 2 * r, height: 2 * r))
                } else {
                    ctx.setLineWidth(CGFloat(2 * r))
                    ctx.beginPath()
                    ctx.move(to: pts[0])
                    for p in pts.dropFirst() { ctx.addLine(to: p) }
                    ctx.strokePath()
                }
            }
            return true
        }
        return ok ? GrayMask(width: w, height: h, data: buf) : nil
    }
}
