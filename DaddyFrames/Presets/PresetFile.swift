import Foundation

/// Archivo `.dfpreset` para compartir un preset completo (ajustes, curvas y máscaras) sin pasar por Lightroom.
enum PresetFile {
    static let fileExtension = "dfpreset"

    static func encode(_ record: PresetRecord) -> Data? {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? enc.encode(record)
    }

    static func decode(_ data: Data) -> PresetRecord? {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard var r = try? dec.decode(PresetRecord.self, from: data) else { return nil }
        // Es un preset nuevo en esta biblioteca.
        r.id = UUID().uuidString
        r.favorite = false
        r.source = fileExtension
        r.collection = PresetRecord.defaultCollection
        r.created = Date()
        if var masks = r.masks {
            for i in masks.indices { masks[i].fromPreset = false }
            r.masks = masks
        }
        return (r.values.isEmpty && r.curves.isEmpty && (r.masks ?? []).isEmpty) ? nil : r
    }

    /// Archivo temporal listo para la hoja de compartir.
    static func write(_ record: PresetRecord) -> URL? {
        guard let data = encode(record) else { return nil }
        let safe = record.name.map { "/\\:*?\"<>|".contains($0) ? "-" : String($0) }.joined()
        let name = safe.trimmingCharacters(in: .whitespaces).isEmpty ? "Preset" : safe
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).\(fileExtension)")
        do { try data.write(to: url, options: .atomic); return url } catch { return nil }
    }
}
