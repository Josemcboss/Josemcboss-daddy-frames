import UIKit
import ImageIO
import UniformTypeIdentifiers

enum ImageCropper {
    /// Recorta al centro a la relación `ratio` (ancho/alto). Conserva los metadatos EXIF.
    /// Devuelve nil si no hace falta recortar o si algo falla.
    static func crop(_ data: Data, toRatio ratio: CGFloat) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = UIImage(data: data) else { return nil }

        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let current = size.width / size.height
        if abs(current - ratio) < 0.002 { return nil }

        var rect: CGRect
        if current > ratio {
            let w = (size.height * ratio).rounded()
            rect = CGRect(x: ((size.width - w) / 2).rounded(), y: 0, width: w, height: size.height)
        } else {
            let h = (size.width / ratio).rounded()
            rect = CGRect(x: 0, y: ((size.height - h) / 2).rounded(), width: size.width, height: h)
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: rect.size, format: format)
        let cropped = renderer.image { _ in
            image.draw(at: CGPoint(x: -rect.origin.x, y: -rect.origin.y))
        }
        guard let cg = cropped.cgImage else { return nil }

        var props = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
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
}
