import CoreImage
import Vision

/// Máscaras automáticas calculadas en el dispositivo (Vision y Core Image, sin internet).
enum MaskGenerator {
    static let workSide = 1024

    static func workingImage(_ original: Data, context: CIContext) -> CGImage? {
        guard let ci = DevelopEngine.downsampled(original, maxSide: workSide) else { return nil }
        return context.createCGImage(ci, from: ci.extent)
    }

    /// Genera la máscara de un tipo automático. `.background` es el sujeto invertido.
    static func generate(_ kind: MaskKind, original: Data, context: CIContext) -> GrayMask? {
        guard let cg = workingImage(original, context: context) else { return nil }
        switch kind {
        case .subject: return subject(cg)
        case .person: return person(cg)
        case .background: return subject(cg)?.inverted()
        case .sky: return sky(cg)
        default: return nil
        }
    }

    // MARK: - Sujeto y persona (Vision)

    static func subject(_ cg: CGImage) -> GrayMask? {
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        let request = VNGenerateForegroundInstanceMaskRequest()
        do {
            try handler.perform([request])
            if let obs = request.results?.first {
                let buffer = try obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler)
                if let m = GrayMask(pixelBuffer: buffer), m.coverage > 0.003 { return m }
            }
        } catch {}
        return person(cg)
    }

    static func person(_ cg: CGImage) -> GrayMask? {
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        do {
            try handler.perform([request])
            guard let obs = request.results?.first as? VNPixelBufferObservation else { return nil }
            guard let m = GrayMask(pixelBuffer: obs.pixelBuffer), m.coverage > 0.003 else { return nil }
            return m
        } catch { return nil }
    }

    // MARK: - Cielo (aproximado: color y posición, no es IA)

    /// Recorre cada columna desde arriba mientras el color siga pareciendo cielo (azul, nubes o gris claro)
    /// y no cambie bruscamente. Es una aproximación: va bien con cielos abiertos.
    static func sky(_ cg: CGImage) -> GrayMask? {
        let scale = 256.0 / Double(max(cg.width, cg.height))
        let w = max(Int(Double(cg.width) * scale), 8), h = max(Int(Double(cg.height) * scale), 8)
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ok = px.withUnsafeMutableBytes { ptr -> Bool in
            guard let ctx = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        return skyMask(rgba: px, width: w, height: h)
    }

    static func skyMask(rgba px: [UInt8], width w: Int, height h: Int) -> GrayMask? {
        func lum(_ i: Int) -> Double {
            (0.299 * Double(px[i]) + 0.587 * Double(px[i + 1]) + 0.114 * Double(px[i + 2])) / 255
        }
        func isSky(_ i: Int) -> Bool {
            let r = Double(px[i]) / 255, g = Double(px[i + 1]) / 255, b = Double(px[i + 2]) / 255
            let mx = max(r, g, b), mn = min(r, g, b)
            let sat = mx > 0 ? (mx - mn) / mx : 0
            let blueish = b > r + 0.03 && b >= g * 0.95 && mx > 0.25
            let cloud = sat < 0.2 && mx > 0.6
            return blueish || cloud
        }
        var out = [UInt8](repeating: 0, count: w * h)
        for x in 0..<w {
            var prev = -1.0
            for y in 0..<h {
                let i = (y * w + x) * 4
                guard isSky(i) else { break }
                let l = lum(i)
                if prev >= 0 && abs(l - prev) > 0.12 { break }
                prev = l
                out[y * w + x] = 255
            }
        }
        let mask = GrayMask(width: w, height: h, data: out).blurred(radius: 3)
        // Un cielo de menos del 3 % de la foto casi seguro es un falso positivo.
        return mask.coverage > 0.03 ? mask : nil
    }

    // MARK: - Fondo desenfocado (bokeh)

    /// 255 = desenfocar. Con datos de profundidad (fotos retrato) usa la distancia al plano de enfoque;
    /// si no, usa el fondo del sujeto detectado.
    static func bokeh(original: Data, context: CIContext) -> GrayMask? {
        let subjectMask = generate(.subject, original: original, context: context)
        if let depth = depthMask(original: original, context: context, subject: subjectMask) { return depth }
        return subjectMask?.inverted()
    }

    static func depthMask(original: Data, context: CIContext, subject: GrayMask?) -> GrayMask? {
        let opts: [CIImageOption: Any] = [.auxiliaryDisparity: true, .applyOrientationProperty: true]
        guard let disp = CIImage(data: original, options: opts),
              disp.extent.width > 8, disp.extent.height > 8, disp.extent.width.isFinite else { return nil }
        let w = Int(disp.extent.width), h = Int(disp.extent.height)
        var floats = [Float](repeating: 0, count: w * h)
        context.render(disp, toBitmap: &floats, rowBytes: w * 4, bounds: disp.extent, format: .Rf, colorSpace: nil)
        let sorted = floats.filter { $0.isFinite }.sorted()
        guard sorted.count > 16 else { return nil }
        let lo = sorted[Int(Double(sorted.count) * 0.02)]
        let hi = sorted[min(Int(Double(sorted.count) * 0.98), sorted.count - 1)]
        guard hi - lo > 1e-4 else { return nil }
        // Disparidad normalizada a 0...1 en 8 bits (la lectura de filas queda fija con CGImage).
        let scale = 1 / (hi - lo)
        let norm = disp.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: CGFloat(scale), y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: CGFloat(scale), y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: CGFloat(scale), y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: CGFloat(-lo * scale), y: CGFloat(-lo * scale), z: CGFloat(-lo * scale), w: 0)
        ])
        guard let cg = context.createCGImage(norm, from: disp.extent, format: .L8, colorSpace: CGColorSpaceCreateDeviceGray()),
              let d = GrayMask(cgImage: cg) else { return nil }
        // Plano de enfoque: la profundidad media del sujeto, o la del centro.
        var sum = 0.0, n = 0.0
        for y in 0..<d.height {
            for x in 0..<d.width {
                let fx = (Double(x) + 0.5) / Double(d.width), fy = (Double(y) + 0.5) / Double(d.height)
                let inFocusZone: Bool
                if let subject { inFocusZone = subject.value(atX: fx, y: fy) > 0.5 }
                else { inFocusZone = abs(fx - 0.5) < 0.1 && abs(fy - 0.5) < 0.1 }
                if inFocusZone { sum += Double(d.data[y * d.width + x]); n += 1 }
            }
        }
        guard n > 0 else { return nil }
        let focus = sum / n
        var out = [UInt8](repeating: 0, count: d.data.count)
        for i in 0..<out.count {
            let diff = abs(Double(d.data[i]) - focus) / 255
            let t = min(max((diff - 0.06) / 0.30, 0), 1)
            out[i] = UInt8(t * t * (3 - 2 * t) * 255)
        }
        return GrayMask(width: d.width, height: d.height, data: out).blurred(radius: 2)
    }
}
