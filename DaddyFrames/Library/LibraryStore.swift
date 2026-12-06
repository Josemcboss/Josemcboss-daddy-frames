import Foundation
import SwiftData

/// Acceso a la base SwiftData de la librería. Cada llamada usa su propio contexto,
/// así se puede invocar desde cualquier hilo (por ejemplo al terminar una captura).
enum LibraryStore {
    static let container: ModelContainer = {
        do {
            return try ModelContainer(for: LibraryItem.self)
        } catch {
            // Si la base no se puede abrir, la librería sigue funcionando en memoria.
            let config = ModelConfiguration(isStoredInMemoryOnly: true)
            return try! ModelContainer(for: LibraryItem.self, configurations: config)
        }
    }()

    private static func item(_ id: String, in context: ModelContext) -> LibraryItem? {
        var d = FetchDescriptor<LibraryItem>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    /// Crea o actualiza la entrada de una edición. `source` solo se usa al crear.
    static func upsert(_ record: EditRecord, source: String = "camera") {
        let context = ModelContext(container)
        let data = (try? JSONEncoder().encode(record.params)) ?? Data()
        if let existing = item(record.id, in: context) {
            existing.paramsData = data
            existing.hasRaw = record.hasRaw
            existing.modified = Date()
        } else {
            context.insert(LibraryItem(id: record.id, created: record.created, modified: Date(),
                                       hasRaw: record.hasRaw, favorite: false, source: source,
                                       paramsData: data, seed: record.seed))
        }
        try? context.save()
    }

    static func remove(id: String) {
        let context = ModelContext(container)
        if let existing = item(id, in: context) {
            context.delete(existing)
            try? context.save()
        }
    }

    static func setFavorite(_ ids: [String], _ value: Bool) {
        let context = ModelContext(container)
        for id in ids { item(id, in: context)?.favorite = value }
        try? context.save()
    }

    static func load(_ id: String) -> LibraryItem? {
        item(id, in: ModelContext(container))
    }

    /// Añade a SwiftData las ediciones que ya existían en disco antes de la librería.
    static func migrateExisting() {
        let context = ModelContext(container)
        let known = Set(((try? context.fetch(FetchDescriptor<LibraryItem>())) ?? []).map(\.id))
        for record in EditStore.loadAll() where !known.contains(record.id) {
            let data = (try? JSONEncoder().encode(record.params)) ?? Data()
            context.insert(LibraryItem(id: record.id, created: record.created, modified: record.created,
                                       hasRaw: record.hasRaw, favorite: false, source: "camera",
                                       paramsData: data, seed: record.seed))
        }
        try? context.save()
    }
}
