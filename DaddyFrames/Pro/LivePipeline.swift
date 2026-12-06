import CoreImage
import CoreImage.CIFilterBuiltins
import QuartzCore
import UIKit

/// Recibe los fotogramas de la cámara y calcula (fuera del hilo principal) el look en vivo,
/// las zebras, el focus peaking, la lupa y el histograma.
final class LivePipeline: @unchecked Sendable {
    struct Settings {
        var look: DevelopParams?
        var lut: CubeLUT?
        var lutAmount = 1.0
        var zebras = false
        var peaking = false
        var loupe = false
        var loupePoint = CGPoint(x: 0.5, y: 0.5)   // 0...1, origen arriba a la izquierda
        var histogram = false

        var drawsImage: Bool { look != nil || lut != nil || zebras || peaking || loupe }
        var needsFrames: Bool { drawsImage || histogram }
    }

    private let lock = NSLock()
    private var settings = Settings()
    private let context = CIContext()
    private let engine = DevelopEngine(live: 0.5)
    private var lastFrame = 0.0
    private var lastHistogram = 0.0
    private var pending = false

    /// (imagen del visor, lupa) — se llama en el hilo principal.
    var onImage: ((CGImage?, CGImage?) -> Void)?
    var onHistogram: ((Histogram) -> Void)?

    func update(_ s: Settings) {
        lock.lock(); settings = s; lock.unlock()
    }

    func handle(_ pb: CVPixelBuffer) {
        lock.lock(); let s = settings; lock.unlock()
        guard s.needsFrames else { return }
        let now = CACurrentMediaTime()
        let wantsHistogram = s.histogram && now - lastHistogram > 0.25
        let wantsImage = s.drawsImage && now - lastFrame > 1.0 / 24
        guard wantsHistogram || wantsImage else { return }

        let full = CIImage(cvPixelBuffer: pb)
        guard full.extent.width > 8 else { return }
        let side = max(full.extent.width, full.extent.height)

        if wantsHistogram {
            lastHistogram = now
            if let h = Self.histogram(of: full, side: side, context: context) {
                DispatchQueue.main.async { [weak self] in self?.onHistogram?(h) }
            }
        }
        guard wantsImage else { return }
        lastFrame = now

        let k = min(1, 720 / side)
        var img = full.transformed(by: CGAffineTransform(scaleX: k, y: k))
        img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
        let ext = img.extent
        var out = img
        if let look = s.look { out = engine.process(out, look, geometry: false).cropped(to: ext) }
        if let lut = s.lut { out = lut.apply(to: out, amount: s.lutAmount) }
        if s.zebras { out = Self.zebras(out, ext: ext) }
        if s.peaking { out = Self.peaking(out, source: img, ext: ext) }
        let main = (s.look != nil || s.lut != nil || s.zebras || s.peaking) ? context.createCGImage(out, from: ext) : nil

        var loupe: CGImage?
        if s.loupe {
            let size = full.extent.width * 0.16
            let cx = full.extent.minX + s.loupePoint.x * full.extent.width
            let cy = full.extent.minY + (1 - s.loupePoint.y) * full.extent.height
            var rect = CGRect(x: cx - size / 2, y: cy - size / 2, width: size, height: size)
            rect.origin.x = min(max(rect.minX, full.extent.minX), full.extent.maxX - size)
            rect.origin.y = min(max(rect.minY, full.extent.minY), full.extent.maxY - size)
            var crop = full.cropped(to: rect)
            if s.peaking { crop = Self.peaking(crop, source: crop, ext: rect) }
            loupe = context.createCGImage(crop, from: rect)
        }

        if pending { return }
        pending = true
        DispatchQueue.main.async { [weak self] in
            self?.pending = false
            self?.onImage?(main, loupe)
        }
    }

    // MARK: - Ayudas de exposición y enfoque

    /// Zonas casi blancas con rayas diagonales.
    static func zebras(_ img: CIImage, ext: CGRect) -> CIImage {
        let k: CGFloat = 40
        let m = CIFilter.colorMatrix()
        m.inputImage = img
        let row = CIVector(x: 0.2126 * k, y: 0.7152 * k, z: 0.0722 * k, w: 0)
        m.rVector = row; m.gVector = row; m.bVector = row
        m.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        let b = -k * 0.95
        m.biasVector = CIVector(x: b, y: b, z: b, w: 1)
        guard let t0 = m.outputImage else { return img }
        let clamp = CIFilter.colorClamp()
        clamp.inputImage = t0
        clamp.minComponents = CIVector(x: 0, y: 0, z: 0, w: 0)
        clamp.maxComponents = CIVector(x: 1, y: 1, z: 1, w: 1)
        guard let mask = clamp.outputImage else { return img }
        let stripes = CIFilter.stripesGenerator()
        stripes.center = .zero
        stripes.color0 = CIColor(red: 1, green: 1, blue: 1, alpha: 0.8)
        stripes.color1 = CIColor(red: 0, green: 0, blue: 0, alpha: 0.0)
        stripes.width = 5
        stripes.sharpness = 1
        guard let sp = stripes.outputImage else { return img }
        let rotated = sp.transformed(by: CGAffineTransform(rotationAngle: .pi / 4)).cropped(to: ext)
        let striped = rotated.composited(over: img)
        let blend = CIFilter.blendWithMask()
        blend.inputImage = striped
        blend.backgroundImage = img
        blend.maskImage = mask.cropped(to: ext)
        return (blend.outputImage ?? img).cropped(to: ext)
    }

    /// Bordes nítidos resaltados en amarillo.
    static func peaking(_ img: CIImage, source: CIImage, ext: CGRect) -> CIImage {
        let e = CIFilter.edges()
        e.inputImage = source
        e.intensity = 4
        guard let edges = e.outputImage else { return img }
        let m = CIFilter.colorMatrix()
        m.inputImage = edges
        let k: CGFloat = 3
        let row = CIVector(x: k / 3, y: k / 3, z: k / 3, w: 0)
        m.rVector = row; m.gVector = row; m.bVector = row
        m.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        m.biasVector = CIVector(x: -0.8, y: -0.8, z: -0.8, w: 1)
        guard let t0 = m.outputImage else { return img }
        let clamp = CIFilter.colorClamp()
        clamp.inputImage = t0
        clamp.minComponents = CIVector(x: 0, y: 0, z: 0, w: 0)
        clamp.maxComponents = CIVector(x: 1, y: 1, z: 1, w: 1)
        guard let mask = clamp.outputImage else { return img }
        let color = CIImage(color: CIColor(red: 1, green: 0.85, blue: 0.1)).cropped(to: ext)
        let blend = CIFilter.blendWithMask()
        blend.inputImage = color
        blend.backgroundImage = img
        blend.maskImage = mask.cropped(to: ext)
        return (blend.outputImage ?? img).cropped(to: ext)
    }

    static func histogram(of full: CIImage, side: CGFloat, context: CIContext) -> Histogram? {
        let k = 96 / side
        let small = full.transformed(by: CGAffineTransform(scaleX: k, y: k))
        guard let cg = context.createCGImage(small, from: small.extent),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ok = px.withUnsafeMutableBytes { ptr -> Bool in
            guard let ctx = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? Histogram.compute(rgba: px, count: w * h) : nil
    }
}
