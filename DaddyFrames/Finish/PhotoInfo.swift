import Foundation
import ImageIO

/// Datos de la toma leídos del EXIF del original. Alimentan el marco "Specs" y el sello de fecha.
struct PhotoInfo: Equatable {
    var date: Date?
    var camera: String?
    var lens: String?
    var focalLength: Double?   // mm (equivalente a 35 mm si el EXIF lo trae)
    var aperture: Double?      // número f
    var shutter: Double?       // segundos
    var iso: Int?

    init(date: Date? = nil, camera: String? = nil, lens: String? = nil, focalLength: Double? = nil,
         aperture: Double? = nil, shutter: Double? = nil, iso: Int? = nil) {
        self.date = date
        self.camera = camera
        self.lens = lens
        self.focalLength = focalLength
        self.aperture = aperture
        self.shutter = shutter
        self.iso = iso
    }

    /// Lee el EXIF; si el archivo no trae fecha de la toma se usa `fallbackDate` (la de creación de la edición).
    static func read(from data: Data, fallbackDate: Date?) -> PhotoInfo {
        var info = PhotoInfo(date: fallbackDate)
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else { return info }
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]

        if let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String, let d = parseDate(text) {
            info.date = d
        }
        info.camera = clean(tiff[kCGImagePropertyTIFFModel] as? String)
        info.lens = clean(exif[kCGImagePropertyExifLensModel] as? String)
        if let f35 = (exif[kCGImagePropertyExifFocalLenIn35mmFilm] as? NSNumber)?.doubleValue, f35 > 0 {
            info.focalLength = f35
        } else if let f = (exif[kCGImagePropertyExifFocalLength] as? NSNumber)?.doubleValue, f > 0 {
            info.focalLength = f
        }
        if let a = (exif[kCGImagePropertyExifFNumber] as? NSNumber)?.doubleValue, a > 0 { info.aperture = a }
        if let t = (exif[kCGImagePropertyExifExposureTime] as? NSNumber)?.doubleValue, t > 0 { info.shutter = t }
        if let list = exif[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber], let first = list.first {
            info.iso = first.intValue
        }
        return info
    }

    private static func clean(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }

    /// El EXIF guarda la fecha como "2024:12:06 18:30:00" en hora local de la toma.
    static func parseDate(_ text: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return f.date(from: text)
    }

    // MARK: - Texto

    var apertureText: String? {
        guard let a = aperture else { return nil }
        let rounded = (a * 10).rounded() / 10
        return rounded == rounded.rounded() ? String(format: "f/%.0f", rounded) : String(format: "f/%.1f", rounded)
    }

    var shutterText: String? {
        guard let t = shutter else { return nil }
        if t >= 1 { return t == t.rounded() ? String(format: "%.0f s", t) : String(format: "%.1f s", t) }
        return "1/\(Int((1 / t).rounded())) s"
    }

    var focalText: String? {
        guard let f = focalLength else { return nil }
        return String(format: "%.0f mm", f)
    }

    var isoText: String? {
        guard let i = iso else { return nil }
        return "ISO \(i)"
    }

    /// Dos líneas para el marco Specs: lente (o cámara) y los datos de exposición.
    var specsLines: [String] {
        let first = lens ?? camera ?? "Daddy Frames"
        let parts = [focalText, apertureText, shutterText, isoText].compactMap { $0 }
        return [first, parts.isEmpty ? "Sin datos EXIF" : parts.joined(separator: "  ·  ")]
    }
}
