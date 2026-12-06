import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Motor de revelado: aplica los parámetros sobre la imagen original con Core Image.
/// No guarda píxeles: siempre se parte del original.
final class DevelopEngine: @unchecked Sendable {
    private let context = CIContext()
    private let original: Data
    private let seed: Double
    let previewSource: CIImage
    private let thumbSource: CIImage?
    /// Metadatos EXIF del original (fecha, lente, apertura, velocidad, ISO) para marcos y sello.
    let info: PhotoInfo

    private let lock = NSLock()
    private var cubeCache: [String: Data] = [:]
    /// Carpeta de la edición (Documents/Edits/<id>) donde se guardan las máscaras automáticas.
    var maskDir: URL?
    private let maskLock = NSLock()
    private var maskCache: [String: CIImage] = [:]
    private var maskFailed: Set<String> = []
    private let sRGB = CGColorSpace(name: CGColorSpace.sRGB)

    init?(original: Data, seed: Double, previewMaxSide: Int = 1600, fallbackDate: Date? = nil) {
        guard let preview = Self.downsampled(original, maxSide: previewMaxSide) else { return nil }
        self.original = original
        self.seed = seed
        self.previewSource = preview
        self.thumbSource = Self.downsampled(original, maxSide: 220)
        self.info = PhotoInfo.read(from: original, fallbackDate: fallbackDate)
    }

    /// Motor para el visor en vivo: no tiene foto original, solo procesa fotogramas con `process`.
    init(live seed: Double) {
        self.original = Data()
        self.seed = seed
        self.previewSource = CIImage.empty()
        self.thumbSource = nil
        self.info = PhotoInfo()
    }

    static func downsampled(_ data: Data, maxSide: Int) -> CIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return CIImage(cgImage: cg)
    }

    // MARK: - RAW externos

    static let rawExtensions: Set<String> = ["dng", "cr2", "cr3", "nef", "raf", "arw", "fff", "nrw", "orf", "rw2"]

    /// Revela un RAW (DNG, CR2, CR3, NEF, RAF, ARW, FFF...) con CIRAWFilter y devuelve un JPEG de alta calidad.
    static func decodeRAW(_ data: Data, fileExtension: String) -> Data? {
        let hint = UTType(filenameExtension: fileExtension)?.identifier
        guard let raw = CIRAWFilter(imageData: data, identifierHint: hint),
              let image = raw.outputImage else { return nil }
        let context = CIContext()
        guard let cg = context.createCGImage(image, from: image.extent) else { return nil }
        let output = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return output as Data
    }

    // MARK: - Render

    /// `geometry: false` muestra la foto sin recortar (para dibujar máscaras y retoques sobre ella).
    func renderPreview(_ params: DevelopParams, geometry: Bool = true) -> UIImage? {
        render(previewSource, params, geometry: geometry)
    }

    func renderThumb(_ params: DevelopParams) -> UIImage? {
        guard let thumbSource else { return nil }
        return render(thumbSource, params)
    }

    private func render(_ source: CIImage, _ params: DevelopParams, geometry: Bool = true) -> UIImage? {
        let out = process(source, params, geometry: geometry)
        guard let cg = context.createCGImage(out, from: out.extent) else { return nil }
        if !geometry { return UIImage(cgImage: cg) }
        return UIImage(cgImage: FrameRenderer.render(cg, spec: FinishSpec(params), info: info))
    }

    /// Capa roja translúcida con la máscara, para ver qué zona se está tocando.
    func renderMaskOverlay(_ mask: LocalMask) -> UIImage? {
        let ext = previewSource.extent
        guard var m = maskImage(mask, ext: ext, forOverlay: true) else { return nil }
        m = m.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputAVector": CIVector(x: 0.55, y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: 1, y: 0.15, z: 0.1, w: 0)
        ])
        guard let cg = context.createCGImage(m, from: ext) else { return nil }
        return UIImage(cgImage: cg)
    }

    func analyze() -> AutoAnalysis.Stats? { AutoAnalysis.stats(of: previewSource, context: context) }

    /// Genera (si hace falta) la máscara automática de ese tipo. Devuelve `false` si no se detectó nada.
    @discardableResult
    func prepareMask(_ kind: MaskKind) -> Bool {
        guard kind.isAutomatic else { return true }
        return cachedMask(for: kind == .background ? .subject : kind) != nil
    }

    /// Render a resolución completa y JPEG con los metadatos originales.
    func exportJPEG(_ params: DevelopParams) -> Data? {
        guard let src = CGImageSourceCreateWithData(original as CFData, nil),
              let full = CIImage(data: original, options: [.applyOrientationProperty: true]) else { return nil }
        let origin = full.extent.origin
        let base = full.transformed(by: CGAffineTransform(translationX: -origin.x, y: -origin.y))
        var out = process(base, params)
        if let side = Geo.resizeSide(params), Int(max(out.extent.width, out.extent.height)) > side {
            let f = CIFilter.lanczosScaleTransform()
            f.inputImage = out
            f.scale = Float(Double(side) / Double(max(out.extent.width, out.extent.height)))
            f.aspectRatio = 1
            out = f.outputImage ?? out
        }
        guard let rendered = context.createCGImage(out, from: out.extent) else { return nil }
        let cg = FrameRenderer.render(rendered, spec: FinishSpec(params), info: info)

        var props = (CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]) ?? [:]
        props[kCGImagePropertyOrientation] = 1
        if var tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            props[kCGImagePropertyTIFFDictionary] = tiff
        }
        props.removeValue(forKey: kCGImagePropertyPixelWidth)
        props.removeValue(forKey: kCGImagePropertyPixelHeight)
        props[kCGImageDestinationLossyCompressionQuality] = 0.95

        let output = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return output as Data
    }

    // MARK: - Pipeline

    func process(_ input: CIImage, _ p: DevelopParams, geometry: Bool = true) -> CIImage {
        let ext = input.extent
        let s = Double(ext.width) / 1200.0
        var img = input

        // Retoque (borrador de objetos): primero, para que los demás ajustes traten el resultado como foto original
        if !p.retouch.isEmpty {
            img = Retouch.apply(img, spots: p.retouch, context: context, seed: seed)
        }

        img = adjust(img, p, s: s, ext: ext)

        // Máscaras locales: cada una con sus propios ajustes
        for m in p.masks where m.visible && m.hasAdjustments {
            img = applyMask(img, m, s: s, ext: ext)
        }

        // Fondo desenfocado (profundidad del retrato o máscara del sujeto)
        if p[P.bokehAmount] > 0 { img = bokeh(img, amount: p[P.bokehAmount], s: s, ext: ext) }

        // Recorte, enderezar, perspectiva
        if geometry { img = Geo.apply(img, p) }
        let fx = img.extent

        // Efectos
        if p[P.motion] > 0 { img = motionBlur(img, amount: p[P.motion], s: s, ext: fx) }
        if p[P.halation] > 0 { img = halation(img, amount: p[P.halation], s: s, ext: fx) }
        if p[P.glow] > 0 { img = glow(img, amount: p[P.glow], s: s, ext: fx) }
        if p[P.grainAmount] > 0 { img = grain(img, amount: p[P.grainAmount], size: p[P.grainSize], s: s, ext: fx) }
        if p[P.dust] > 0 { img = dust(img, amount: p[P.dust], s: s, ext: fx) }
        if p[P.scratches] > 0 { img = scratches(img, amount: p[P.scratches], s: s, ext: fx) }
        if p[P.leakAmount] > 0 { img = lightLeak(img, amount: p[P.leakAmount], variant: Int(p[P.leakVariant].rounded()), ext: fx) }
        if p[P.vignette] > 0 { img = vignette(img, amount: p[P.vignette], ext: fx) }

        return img.cropped(to: fx)
    }

    /// Luz, color y detalle (lo que también se aplica dentro de una máscara).
    private func adjust(_ input: CIImage, _ p: DevelopParams, s: Double, ext: CGRect) -> CIImage {
        var img = input

        // Exposición (antes de la LUT, conserva datos fuera de rango)
        if p[P.exposure] != 0 {
            let f = CIFilter.exposureAdjust()
            f.inputImage = img
            f.ev = Float(p[P.exposure])
            img = f.outputImage ?? img
        }

        // Tone Fusion: recupera sombras y altas luces a la vez
        if p[P.toneFusion] > 0 {
            let tf = p[P.toneFusion]
            let f = CIFilter.highlightShadowAdjust()
            f.inputImage = img
            f.shadowAmount = Float(tf * 0.9)
            f.highlightAmount = Float(1 - tf * 0.7)
            f.radius = Float(30 * s)
            img = f.outputImage ?? img
        }

        // Color y tono horneados en una LUT
        let signature = p.lutSignature
        if !signature.isEmpty {
            let f = CIFilter.colorCubeWithColorSpace()
            f.inputImage = img
            f.cubeDimension = Float(ColorLUT.size)
            f.cubeData = cube(for: p, signature: signature)
            f.colorSpace = sRGB
            img = f.outputImage ?? img
        }

        // Detalle (reducción de ruido, textura, claridad, nitidez)
        if p[P.noiseReduction] > 0 {
            let f = CIFilter.noiseReduction()
            f.inputImage = img
            f.noiseLevel = Float(p[P.noiseReduction] * 0.02)
            f.sharpness = 0.4
            img = (f.outputImage ?? img).cropped(to: ext)
        }
        if p[P.clarity] != 0 { img = detail(img, amount: p[P.clarity], radius: 18 * s, ext: ext) }
        if p[P.texture] != 0 { img = detail(img, amount: p[P.texture], radius: 2.5 * s, ext: ext) }
        if p[P.sharpness] > 0 { img = detail(img, amount: p[P.sharpness], radius: 1.2 * s, ext: ext) }
        return img
    }

    private func cube(for p: DevelopParams, signature: String) -> Data {
        lock.lock()
        defer { lock.unlock() }
        if let c = cubeCache[signature] { return c }
        let data = ColorLUT.build(p)
        if cubeCache.count >= 10 { cubeCache.removeAll() }
        cubeCache[signature] = data
        return data
    }

    // MARK: - Máscaras locales

    private func applyMask(_ img: CIImage, _ m: LocalMask, s: Double, ext: CGRect) -> CIImage {
        guard let mask = maskImage(m, ext: ext) else { return img }
        var lp = DevelopParams()
        for (k, v) in m.values where k != P.localBlur { lp[k] = v }
        var adjusted = adjust(img, lp, s: s, ext: ext)
        if let b = m.values[P.localBlur], b > 0 {
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = adjusted.clampedToExtent()
            blur.radius = Float(b * 22 * s)
            adjusted = (blur.outputImage ?? adjusted).cropped(to: ext)
        }
        let f = CIFilter.blendWithMask()
        f.inputImage = adjusted
        f.backgroundImage = img
        f.maskImage = mask
        return (f.outputImage ?? img).cropped(to: ext)
    }

    private func scaled(_ g: CIImage, to ext: CGRect) -> CIImage {
        let sx = ext.width / g.extent.width, sy = ext.height / g.extent.height
        return g.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
            .transformed(by: CGAffineTransform(translationX: ext.minX, y: ext.minY))
    }

    /// Imagen de grises (blanco = se aplica) del tamaño de la foto.
    func maskImage(_ m: LocalMask, ext: CGRect, forOverlay: Bool = false) -> CIImage? {
        var base: CIImage?
        switch m.kind {
        case .linear: base = linearMask(m, ext)
        case .radial: base = radialMask(m, ext)
        case .brush:
            guard !m.strokes.isEmpty else { return nil }
            let sc = min(1.0, 1024.0 / Double(max(ext.width, ext.height)))
            let size = CGSize(width: max(1, (ext.width * sc).rounded()), height: max(1, (ext.height * sc).rounded()))
            guard let g = MaskRaster.brush(m.strokes, canvas: size)?.ciImage() else { return nil }
            base = scaled(g, to: ext)
        case .subject, .person, .sky, .background:
            guard let stored = cachedMask(for: m.kind == .background ? .subject : m.kind) else { return nil }
            var g = scaled(stored, to: ext)
            if m.kind == .background { g = g.applyingFilter("CIColorInvert") }
            base = g
        }
        guard var mask = base else { return nil }
        if m.kind.isRaster && m.feather > 0.01 {
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = mask.clampedToExtent()
            blur.radius = Float(m.feather * 0.03 * Double(max(ext.width, ext.height)))
            mask = (blur.outputImage ?? mask).cropped(to: ext)
        }
        if m.invert { mask = mask.applyingFilter("CIColorInvert") }
        if m.density < 0.999 && !forOverlay {
            let d = CGFloat(max(m.density, 0))
            mask = mask.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: d, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: d, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: d, w: 0)
            ])
        }
        return mask.cropped(to: ext)
    }

    private func linearMask(_ m: LocalMask, _ ext: CGRect) -> CIImage? {
        guard m.geo.count >= 4 else { return nil }
        let W = Double(ext.width), H = Double(ext.height)
        let p0 = CGPoint(x: ext.minX + m.geo[0] * W, y: ext.minY + (1 - m.geo[1]) * H)
        let p1 = CGPoint(x: ext.minX + m.geo[2] * W, y: ext.minY + (1 - m.geo[3]) * H)
        guard hypot(p0.x - p1.x, p0.y - p1.y) > 1 else { return nil }
        let g = CIFilter.smoothLinearGradient()
        g.point0 = p0
        g.point1 = p1
        g.color0 = CIColor.white
        g.color1 = CIColor.black
        return g.outputImage?.cropped(to: ext)
    }

    private func radialMask(_ m: LocalMask, _ ext: CGRect) -> CIImage? {
        guard m.geo.count >= 5 else { return nil }
        let W = Double(ext.width), H = Double(ext.height)
        let cx = ext.minX + m.geo[0] * W, cy = ext.minY + (1 - m.geo[1]) * H
        let rx = max(m.geo[2] * W, 2), ry = max(m.geo[3] * H, 2)
        let g = CIFilter.radialGradient()
        g.center = .zero
        g.radius0 = Float(max(0, 1 - min(max(m.feather, 0.02), 1)))
        g.radius1 = 1
        g.color0 = CIColor.white
        g.color1 = CIColor.black
        guard let unit = g.outputImage else { return nil }
        var t = CGAffineTransform(translationX: CGFloat(cx), y: CGFloat(cy))
        t = t.rotated(by: -CGFloat(m.geo[4]))
        t = t.scaledBy(x: CGFloat(rx), y: CGFloat(ry))
        return unit.transformed(by: t).cropped(to: ext)
    }

    /// Máscara automática en memoria o en disco; si no existe, la calcula y la guarda.
    private func cachedMask(for kind: MaskKind) -> CIImage? {
        let key = kind.rawValue
        maskLock.lock()
        defer { maskLock.unlock() }
        if let c = maskCache[key] { return c }
        if maskFailed.contains(key) { return nil }
        if let url = maskDir?.appendingPathComponent("\(key).png"), FileManager.default.fileExists(atPath: url.path),
           let ci = CIImage(contentsOf: url), ci.extent.width > 0 {
            maskCache[key] = ci
            return ci
        }
        guard let gm = MaskGenerator.generate(kind, original: original, context: context), let ci = gm.ciImage() else {
            maskFailed.insert(key)
            return nil
        }
        if let dir = maskDir {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            _ = gm.writePNG(to: dir.appendingPathComponent("\(key).png"))
        }
        maskCache[key] = ci
        return ci
    }

    private func cachedBokeh() -> CIImage? {
        let key = "bokeh"
        maskLock.lock()
        defer { maskLock.unlock() }
        if let c = maskCache[key] { return c }
        if maskFailed.contains(key) { return nil }
        if let url = maskDir?.appendingPathComponent("bokeh.png"), FileManager.default.fileExists(atPath: url.path),
           let ci = CIImage(contentsOf: url), ci.extent.width > 0 {
            maskCache[key] = ci
            return ci
        }
        guard let gm = MaskGenerator.bokeh(original: original, context: context), let ci = gm.ciImage() else {
            maskFailed.insert(key)
            return nil
        }
        if let dir = maskDir {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            _ = gm.writePNG(to: dir.appendingPathComponent("bokeh.png"))
        }
        maskCache[key] = ci
        return ci
    }

    /// `true` si la foto tiene datos de profundidad o un sujeto detectable para el bokeh.
    func prepareBokeh() -> Bool { cachedBokeh() != nil }

    private func bokeh(_ img: CIImage, amount: Double, s: Double, ext: CGRect) -> CIImage {
        guard let mask = cachedBokeh() else { return img }
        let f = CIFilter.maskedVariableBlur()
        f.inputImage = img.clampedToExtent()
        f.mask = scaled(mask, to: ext)
        f.radius = Float(amount * 26 * s)
        return (f.outputImage ?? img).cropped(to: ext)
    }

    // MARK: - Detalle

    /// Positivo: máscara de enfoque con ese radio. Negativo: suaviza mezclando una copia desenfocada.
    /// Se hace en espacio gamma (como Lightroom): en luz lineal el desenfoque y el enfoque
    /// crean halos y brillos exagerados alrededor de las luces.
    private func detail(_ input: CIImage, amount: Double, radius: Double, ext: CGRect) -> CIImage {
        let img = input.applyingFilter("CILinearToSRGBToneCurve")
        var result: CIImage
        if amount > 0 {
            let f = CIFilter.unsharpMask()
            f.inputImage = img
            f.radius = Float(max(radius, 0.5))
            f.intensity = Float(min(amount, 1) * 0.9)
            result = (f.outputImage ?? img).cropped(to: ext)
        } else {
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = img.clampedToExtent()
            blur.radius = Float(max(radius * 0.5, 0.5))
            guard let blurred = blur.outputImage?.cropped(to: ext) else { return input }
            let faded = blurred.applyingFilter("CIColorMatrix", parameters: [
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(min(-amount, 1)))
            ])
            result = faded.composited(over: img).cropped(to: ext)
        }
        return result.applyingFilter("CISRGBToneCurveToLinear")
    }

    // MARK: - Efectos

    private func motionBlur(_ img: CIImage, amount: Double, s: Double, ext: CGRect) -> CIImage {
        let f = CIFilter.motionBlur()
        f.inputImage = img.clampedToExtent()
        f.radius = Float(amount * 28 * s)
        f.angle = 0
        return (f.outputImage ?? img).cropped(to: ext)
    }

    private func halation(_ img: CIImage, amount: Double, s: Double, ext: CGRect) -> CIImage {
        // Extrae altas luces, las tiñe de rojo/naranja, las desenfoca y las suma en pantalla.
        let threshold = CIFilter.colorMatrix()
        threshold.inputImage = img
        threshold.rVector = CIVector(x: 3, y: 0, z: 0, w: 0)
        threshold.gVector = CIVector(x: 0, y: 3, z: 0, w: 0)
        threshold.bVector = CIVector(x: 0, y: 0, z: 3, w: 0)
        threshold.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        threshold.biasVector = CIVector(x: -2.0, y: -2.0, z: -2.0, w: 0)
        guard let t0 = threshold.outputImage else { return img }

        let clamp = CIFilter.colorClamp()
        clamp.inputImage = t0
        clamp.minComponents = CIVector(x: 0, y: 0, z: 0, w: 0)
        clamp.maxComponents = CIVector(x: 1, y: 1, z: 1, w: 1)
        guard let t1 = clamp.outputImage else { return img }

        let k = amount * 1.4
        let tint = CIFilter.colorMatrix()
        tint.inputImage = t1
        tint.rVector = CIVector(x: 0.3 * k, y: 0.6 * k, z: 0.1 * k, w: 0)
        tint.gVector = CIVector(x: 0.3 * k * 0.3, y: 0.6 * k * 0.3, z: 0.1 * k * 0.3, w: 0)
        tint.bVector = CIVector(x: 0.3 * k * 0.08, y: 0.6 * k * 0.08, z: 0.1 * k * 0.08, w: 0)
        tint.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        guard let t2 = tint.outputImage else { return img }

        let blur = CIFilter.gaussianBlur()
        blur.inputImage = t2.clampedToExtent()
        blur.radius = Float((10 + 28 * amount) * s)
        guard let t3 = blur.outputImage?.cropped(to: ext) else { return img }

        let screen = CIFilter.screenBlendMode()
        screen.inputImage = t3
        screen.backgroundImage = img
        return (screen.outputImage ?? img).cropped(to: ext)
    }

    private func glow(_ img: CIImage, amount: Double, s: Double, ext: CGRect) -> CIImage {
        let f = CIFilter.bloom()
        f.inputImage = img.clampedToExtent()
        f.radius = Float(14 * s * (0.5 + amount))
        f.intensity = Float(amount * 1.2)
        return (f.outputImage ?? img).cropped(to: ext)
    }

    private func noise(_ ext: CGRect, scaleX: Double, scaleY: Double) -> CIImage? {
        guard let n = CIFilter.randomGenerator().outputImage else { return nil }
        let moved = n.transformed(by: CGAffineTransform(translationX: CGFloat(seed * 977.0), y: CGFloat(seed * 463.0)))
        return moved
            .transformed(by: CGAffineTransform(scaleX: CGFloat(scaleX), y: CGFloat(scaleY)))
            .cropped(to: ext)
    }

    private func grain(_ img: CIImage, amount: Double, size: Double, s: Double, ext: CGRect) -> CIImage {
        let g = max(1.0, (0.9 + size * 2.4) * s)
        guard let n = noise(ext, scaleX: g, scaleY: g) else { return img }
        let k = amount * 2.2
        let m = CIFilter.colorMatrix()
        m.inputImage = n
        m.rVector = CIVector(x: CGFloat(k / 3), y: CGFloat(k / 3), z: CGFloat(k / 3), w: 0)
        m.gVector = CIVector(x: CGFloat(k / 3), y: CGFloat(k / 3), z: CGFloat(k / 3), w: 0)
        m.bVector = CIVector(x: CGFloat(k / 3), y: CGFloat(k / 3), z: CGFloat(k / 3), w: 0)
        m.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        let bias = CGFloat(0.5 - k * 0.5)
        m.biasVector = CIVector(x: bias, y: bias, z: bias, w: 1)
        guard let grainImage = m.outputImage?.cropped(to: ext) else { return img }
        let blend = CIFilter.softLightBlendMode()
        blend.inputImage = grainImage
        blend.backgroundImage = img
        return (blend.outputImage ?? img).cropped(to: ext)
    }

    /// Imagen blanca/transparente con motas dispersas a partir de ruido.
    private func specks(_ n: CIImage, channel: Int, threshold: Double, ext: CGRect) -> CIImage? {
        let kk = 90.0
        let row = CIVector(x: channel == 0 ? kk : 0, y: channel == 1 ? kk : 0, z: channel == 2 ? kk : 0, w: 0)
        let m = CIFilter.colorMatrix()
        m.inputImage = n
        m.rVector = row
        m.gVector = row
        m.bVector = row
        m.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        let b = CGFloat(-kk * threshold)
        m.biasVector = CIVector(x: b, y: b, z: b, w: 1)
        guard let t0 = m.outputImage else { return nil }
        let clamp = CIFilter.colorClamp()
        clamp.inputImage = t0
        clamp.minComponents = CIVector(x: 0, y: 0, z: 0, w: 0)
        clamp.maxComponents = CIVector(x: 1, y: 1, z: 1, w: 1)
        return clamp.outputImage?.cropped(to: ext)
    }

    private func dust(_ img: CIImage, amount: Double, s: Double, ext: CGRect) -> CIImage {
        guard let n = noise(ext, scaleX: max(1.5, 2.2 * s), scaleY: max(1.5, 2.2 * s)),
              let sp = specks(n, channel: 0, threshold: 1 - 0.035 * amount, ext: ext) else { return img }
        let screen = CIFilter.screenBlendMode()
        screen.inputImage = sp
        screen.backgroundImage = img
        return (screen.outputImage ?? img).cropped(to: ext)
    }

    private func scratches(_ img: CIImage, amount: Double, s: Double, ext: CGRect) -> CIImage {
        guard let n = noise(ext, scaleX: max(1, 1.2 * s), scaleY: max(40, 140 * s)),
              let sp = specks(n, channel: 1, threshold: 1 - 0.012 * amount, ext: ext) else { return img }
        let screen = CIFilter.screenBlendMode()
        screen.inputImage = sp
        screen.backgroundImage = img
        return (screen.outputImage ?? img).cropped(to: ext)
    }

    private func lightLeak(_ img: CIImage, amount: Double, variant: Int, ext: CGRect) -> CIImage {
        let w = ext.width, h = ext.height
        let v = ((variant % 4) + 4) % 4
        let centers: [CGPoint] = [
            CGPoint(x: 0, y: h * 0.75), CGPoint(x: w, y: h * 0.3),
            CGPoint(x: w * 0.5, y: h), CGPoint(x: 0, y: h * 0.1)
        ]
        let colors: [CIColor] = [
            CIColor(red: 1.0, green: 0.35, blue: 0.05, alpha: CGFloat(0.95 * amount)),
            CIColor(red: 1.0, green: 0.55, blue: 0.15, alpha: CGFloat(0.95 * amount)),
            CIColor(red: 0.95, green: 0.2, blue: 0.35, alpha: CGFloat(0.95 * amount)),
            CIColor(red: 1.0, green: 0.7, blue: 0.2, alpha: CGFloat(0.95 * amount))
        ]
        let g = CIFilter.radialGradient()
        g.center = centers[v]
        g.radius0 = 0
        g.radius1 = Float(max(w, h) * 0.7)
        g.color0 = colors[v]
        g.color1 = CIColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let leak = g.outputImage?.cropped(to: ext) else { return img }
        let screen = CIFilter.screenBlendMode()
        screen.inputImage = leak
        screen.backgroundImage = img
        return (screen.outputImage ?? img).cropped(to: ext)
    }

    private func vignette(_ img: CIImage, amount: Double, ext: CGRect) -> CIImage {
        let f = CIFilter.vignetteEffect()
        f.inputImage = img
        f.center = CGPoint(x: ext.midX, y: ext.midY)
        f.radius = Float(min(ext.width, ext.height) * 0.85)
        f.intensity = Float(amount)
        f.falloff = 0.5
        return (f.outputImage ?? img).cropped(to: ext)
    }
}
