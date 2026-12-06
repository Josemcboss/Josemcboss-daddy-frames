import Foundation
import SwiftData

/// Entrada de la librería: índice SwiftData de cada edición.
/// Los archivos pesados (original.jpg, raw.dng, thumb.jpg) siguen en Documents/Edits/<id>/;
/// aquí viven los parámetros (nunca píxeles) y los datos para ordenar y filtrar.
@Model
final class LibraryItem {
    @Attribute(.unique) var id: String
    var created: Date
    var modified: Date
    var hasRaw: Bool
    var favorite: Bool
    /// "camera", "photos" o "file"
    var source: String
    var paramsData: Data
    var seed: Double

    init(id: String, created: Date, modified: Date, hasRaw: Bool, favorite: Bool,
         source: String, paramsData: Data, seed: Double) {
        self.id = id
        self.created = created
        self.modified = modified
        self.hasRaw = hasRaw
        self.favorite = favorite
        self.source = source
        self.paramsData = paramsData
        self.seed = seed
    }

    var params: DevelopParams {
        (try? JSONDecoder().decode(DevelopParams.self, from: paramsData)) ?? DevelopParams()
    }

    /// Registro para abrir el revelado.
    var record: EditRecord {
        EditRecord(id: id, created: created, params: params, hasRaw: hasRaw, seed: seed)
    }
}
