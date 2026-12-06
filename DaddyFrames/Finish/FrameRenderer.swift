import UIKit

/// Estilos de marco. El número es el valor guardado en `frame.style`.
enum FrameStyle: Int, CaseIterable, Identifiable {
    case none = 0, plain, white, paper, black, negative, specs

    var id: Int { rawValue }

    var name: String {
        switch self {
        case .none: return L("finish.style.none")
        case .plain: return "Plain"
        case .white: return "White"
        case .paper: return "Paper"
        case .black: return "Black"
        case .negative: return "Negative"
        case .specs: return "Specs"
        }
    }
}

/// Lo que el acabado necesita saber, leído de los parámetros de la edición.
struct FinishSpec: Equatable {
    var style: FrameStyle
    var size: Double
    var dark: Bool
    var stampOn: Bool
    var stampFormat: Int
    var stampColor: Int
    var stampPos: Int
    var stampSize: Double

    init(_ p: DevelopParams) {
        style = FrameStyle(rawValue: Int(p[P.frameStyle].rounded())) ?? .none
        size = min(max(p[P.frameSize], -1), 1)
        dark = p[P.frameDark] > 0.5
        stampOn = p[P.stampOn] > 0.5
        stampFormat = Int(p[P.stampFormat].rounded())
        stampColor = Int(p[P.stampColor].rounded())
        stampPos = Int(p[P.stampPos].rounded())
        stampSize = min(max(p[P.stampSize], -1), 1)
    }

    var isActive: Bool { style != .none || stampOn }
}

/// Dibuja marco y sello alrededor de la foto ya revelada. Todo se calcula a partir del lado corto,
/// así la vista previa y la exportación a resolución completa se ven igual.
enum FrameRenderer {

    // MARK: - Medidas

    /// Márgenes del marco para una foto cuyo lado corto mide `short`.
    static func insets(_ style: FrameStyle, short: CGFloat, size: Double) -> UIEdgeInsets {
        let unit = short * 0.045 * CGFloat(1 + size * 0.6)
        func box(_ side: CGFloat, top: CGFloat, bottom: CGFloat) -> UIEdgeInsets {
            UIEdgeInsets(top: top.rounded(), left: side.rounded(), bottom: bottom.rounded(), right: side.rounded())
        }
        switch style {
        case .none: return .zero
        case .plain: return box(unit * 0.7, top: unit * 0.7, bottom: unit * 0.7)
        case .white: return box(unit, top: unit, bottom: unit * 3.2)
        case .paper: return box(unit * 1.2, top: unit * 1.2, bottom: unit * 3.4)
        case .black: return box(unit, top: unit, bottom: unit)
        case .negative: return box(unit * 0.6, top: unit * 2.4, bottom: unit * 2.4)
        case .specs: return box(unit, top: unit, bottom: unit * 3.8)
        }
    }

    // MARK: - Texto del sello

    /// Formato clásico de cámara de rollo. 0: '24 12 06 · 1: 06 12 '24 · 2: 2024.12.06
    static func stampText(_ date: Date, format: Int) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let y = c.year ?? 0
        let yy = String(format: "%02d", y % 100)
        let mm = String(format: "%02d", c.month ?? 0)
        let dd = String(format: "%02d", c.day ?? 0)
        switch format {
        case 1: return "\(dd) \(mm) '\(yy)"
        case 2: return "\(y).\(mm).\(dd)"
        default: return "'\(yy) \(mm) \(dd)"
        }
    }

    static let stampColors: [UIColor] = [
        UIColor(red: 1.0, green: 0.52, blue: 0.08, alpha: 1),   // naranja
        UIColor(red: 1.0, green: 0.2, blue: 0.15, alpha: 1),    // rojo
        UIColor(red: 1.0, green: 0.85, blue: 0.2, alpha: 1),    // amarillo
        UIColor(white: 1, alpha: 1)                              // blanco
    ]

    // MARK: - Dibujo

    static func render(_ photo: CGImage, spec: FinishSpec, info: PhotoInfo) -> CGImage {
        guard spec.isActive else { return photo }
        let w = CGFloat(photo.width)
        let h = CGFloat(photo.height)
        let short = min(w, h)
        let ins = insets(spec.style, short: short, size: spec.size)
        let canvas = CGSize(width: w + ins.left + ins.right, height: h + ins.top + ins.bottom)
        let photoRect = CGRect(x: ins.left, y: ins.top, width: w, height: h)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: canvas, format: format)
        let image = renderer.image { ctx in
            let cg = ctx.cgContext
            if spec.style != .none {
                background(spec, canvas: canvas, short: short, in: cg)
            }
            UIImage(cgImage: photo).draw(in: photoRect)
            if spec.stampOn, let date = info.date {
                drawStamp(stampText(date, format: spec.stampFormat), spec: spec, photoRect: photoRect, short: short, in: cg)
            }
            switch spec.style {
            case .specs: drawSpecs(info, spec: spec, canvas: canvas, photoRect: photoRect, insets: ins)
            case .negative: drawNegative(info, canvas: canvas, photoRect: photoRect, insets: ins, in: cg)
            default: break
            }
        }
        return image.cgImage ?? photo
    }

    private static func background(_ spec: FinishSpec, canvas: CGSize, short: CGFloat, in cg: CGContext) {
        let color: UIColor
        switch spec.style {
        case .plain: color = UIColor(white: 1, alpha: 1)
        case .white: color = UIColor(red: 0.98, green: 0.98, blue: 0.965, alpha: 1)
        case .paper: color = UIColor(red: 0.93, green: 0.89, blue: 0.80, alpha: 1)
        case .black: color = UIColor(white: 0.03, alpha: 1)
        case .negative: color = UIColor(red: 0.06, green: 0.045, blue: 0.035, alpha: 1)
        case .specs: color = spec.dark ? UIColor(white: 0.07, alpha: 1) : UIColor(white: 0.97, alpha: 1)
        case .none: return
        }
        cg.setFillColor(color.cgColor)
        cg.fill(CGRect(origin: .zero, size: canvas))

        if spec.style == .paper {
            // Fibras de papel: motas fijas (misma semilla, mismo resultado en vista previa y exportación).
            var seed: UInt64 = 20_240_607
            func next() -> CGFloat {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return CGFloat((seed >> 33) & 0xFFFF) / 65535
            }
            let count = min(5000, Int(canvas.width * canvas.height / 2500))
            for _ in 0..<count {
                let x = next() * canvas.width
                let y = next() * canvas.height
                let s = max(1, short * 0.0012 * (0.5 + next()))
                cg.setFillColor(UIColor(red: 0.45, green: 0.33, blue: 0.2, alpha: 0.04 + next() * 0.08).cgColor)
                cg.fill(CGRect(x: x, y: y, width: s * (1 + next() * 2), height: s))
            }
        }
    }

    private static func drawStamp(_ text: String, spec: FinishSpec, photoRect: CGRect, short: CGFloat, in cg: CGContext) {
        let fs = short * 0.036 * CGFloat(1 + spec.stampSize * 0.6)
        let font = UIFont.monospacedSystemFont(ofSize: fs, weight: .bold)
        let index = min(max(spec.stampColor, 0), stampColors.count - 1)
        let color = stampColors[index]
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color.withAlphaComponent(0.95)]
        let size = (text as NSString).size(withAttributes: attrs)
        let margin = short * 0.045
        let right = spec.stampPos == 0 || spec.stampPos == 2
        let bottom = spec.stampPos == 0 || spec.stampPos == 1
        let x = right ? photoRect.maxX - margin - size.width : photoRect.minX + margin
        let y = bottom ? photoRect.maxY - margin - size.height : photoRect.minY + margin
        // Brillo suave, como el LED de las cámaras de rollo.
        cg.saveGState()
        cg.setShadow(offset: .zero, blur: fs * 0.55, color: color.withAlphaComponent(0.9).cgColor)
        (text as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: attrs)
        cg.restoreGState()
        (text as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: attrs)
    }

    /// Ajusta el tamaño de letra para que el texto quepa en `maxWidth`.
    private static func fittedFont(_ text: String, size: CGFloat, weight: UIFont.Weight, maxWidth: CGFloat) -> UIFont {
        let font = UIFont.monospacedSystemFont(ofSize: size, weight: weight)
        let width = (text as NSString).size(withAttributes: [.font: font]).width
        guard width > maxWidth, width > 0 else { return font }
        return UIFont.monospacedSystemFont(ofSize: size * maxWidth / width, weight: weight)
    }

    private static func drawSpecs(_ info: PhotoInfo, spec: FinishSpec, canvas: CGSize, photoRect: CGRect, insets: UIEdgeInsets) {
        let lines = info.specsLines
        let band = CGRect(x: 0, y: photoRect.maxY, width: canvas.width, height: insets.bottom)
        let maxWidth = canvas.width - insets.left * 2
        let main = spec.dark ? UIColor(white: 0.92, alpha: 1) : UIColor(white: 0.1, alpha: 1)
        let soft = spec.dark ? UIColor(white: 0.62, alpha: 1) : UIColor(white: 0.4, alpha: 1)
        let f1 = fittedFont(lines[0], size: band.height * 0.2, weight: .bold, maxWidth: maxWidth)
        let f2 = fittedFont(lines[1], size: band.height * 0.16, weight: .regular, maxWidth: maxWidth)
        let h1 = (lines[0] as NSString).size(withAttributes: [.font: f1]).height
        let h2 = (lines[1] as NSString).size(withAttributes: [.font: f2]).height
        let gap = band.height * 0.04
        var y = band.minY + (band.height - (h1 + h2 + gap)) / 2
        (lines[0] as NSString).draw(at: CGPoint(x: insets.left, y: y), withAttributes: [.font: f1, .foregroundColor: main])
        y += h1 + gap
        (lines[1] as NSString).draw(at: CGPoint(x: insets.left, y: y), withAttributes: [.font: f2, .foregroundColor: soft])
    }

    private static func drawNegative(_ info: PhotoInfo, canvas: CGSize, photoRect: CGRect, insets: UIEdgeInsets, in cg: CGContext) {
        let band = insets.top
        let holeH = band * 0.26
        let holeW = holeH * 1.5
        let pitch = holeW * 2.1
        let hole = UIColor(red: 0.92, green: 0.89, blue: 0.82, alpha: 1)
        let ink = UIColor(red: 0.95, green: 0.6, blue: 0.15, alpha: 0.9)

        let day = info.date.map { Calendar.current.component(.day, from: $0) } ?? 12
        let frameNo = max(1, day)
        let label = "DADDY FRAMES 400   ▸ \(frameNo)   \(frameNo)A   ▸ \(frameNo + 1)   \(frameNo + 1)A"
        let font = fittedFont(label, size: band * 0.17, weight: .bold, maxWidth: canvas.width * 0.92)
        let textH = (label as NSString).size(withAttributes: [.font: font]).height

        // Banda superior: perforaciones afuera, texto pegado a la foto.
        // Banda inferior: al revés.
        let rows: [(y: CGFloat, text: CGFloat)] = [
            (band * 0.14, band * 0.62 - textH / 2),
            (photoRect.maxY + band - band * 0.14 - holeH, photoRect.maxY + band * 0.38 - textH / 2)
        ]
        for row in rows {
            var x = pitch / 2
            cg.setFillColor(hole.cgColor)
            while x + holeW < canvas.width {
                let path = UIBezierPath(roundedRect: CGRect(x: x, y: row.y, width: holeW, height: holeH), cornerRadius: holeH * 0.25)
                cg.addPath(path.cgPath)
                cg.fillPath()
                x += pitch
            }
            (label as NSString).draw(at: CGPoint(x: canvas.width * 0.04, y: row.text),
                                     withAttributes: [.font: font, .foregroundColor: ink])
        }
    }
}
