import CoreImage
import UIKit

/// Una edición guardada: referencia al original + parámetros (nunca píxeles editados).
struct EditRecord: Codable, Identifiable, Equatable {
    var id: String
    var created: Date
    var params: DevelopParams
    var hasRaw: Bool
    var seed: Double
}

/// Almacén simple en Documents/Edits/<id>/ (original.jpg, raw.dng, edit.json, thumb.jpg).
/// La Fase 4 construye la librería (SwiftData) sobre esto.
enum EditStore {
    static var root: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Edits", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    static func dir(_ id: String) -> URL { root.appendingPathComponent(id, isDirectory: true) }

    static func create(original: Data, raw: Data?) -> EditRecord? {
        let id = UUID().uuidString
        let d = dir(id)
        do {
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            try original.write(to: d.appendingPathComponent("original.jpg"))
            if let raw { try raw.write(to: d.appendingPathComponent("raw.dng")) }
        } catch { return nil }
        let record = EditRecord(id: id, created: Date(), params: DevelopParams(),
                                hasRaw: raw != nil, seed: Double.random(in: 0..<1))
        save(record)
        if let ci = DevelopEngine.downsampled(original, maxSide: 360),
           let cg = CIContext().createCGImage(ci, from: ci.extent) {
            saveThumbnail(UIImage(cgImage: cg), id: id)
        }
        return record
    }

    static func save(_ record: EditRecord) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(record) else { return }
        try? data.write(to: dir(record.id).appendingPathComponent("edit.json"), options: .atomic)
    }

    static func loadAll() -> [EditRecord] {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let ids = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return ids.compactMap { id -> EditRecord? in
            guard let data = try? Data(contentsOf: dir(id).appendingPathComponent("edit.json")) else { return nil }
            return try? dec.decode(EditRecord.self, from: data)
        }
        .sorted { $0.created > $1.created }
    }

    static func originalData(_ record: EditRecord) -> Data? {
        try? Data(contentsOf: dir(record.id).appendingPathComponent("original.jpg"))
    }

    static func thumbnail(_ record: EditRecord) -> UIImage? {
        UIImage(contentsOfFile: dir(record.id).appendingPathComponent("thumb.jpg").path)
    }

    static func saveThumbnail(_ image: UIImage, id: String) {
        let maxSide: CGFloat = 360
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        try? small.jpegData(compressionQuality: 0.8)?.write(to: dir(id).appendingPathComponent("thumb.jpg"))
    }

    static func delete(_ record: EditRecord) {
        try? FileManager.default.removeItem(at: dir(record.id))
    }
}
