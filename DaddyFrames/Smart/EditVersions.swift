import Foundation

/// Versión con nombre de una edición (solo parámetros). Se guarda junto a la edición.
struct EditVersion: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var name: String
    var date: Date = Date()
    var params: DevelopParams
}

enum VersionStore {
    private static func url(_ id: String) -> URL {
        EditStore.dir(id).appendingPathComponent("versions.json")
    }

    static func load(_ id: String) -> [EditVersion] {
        guard let data = try? Data(contentsOf: url(id)) else { return [] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode([EditVersion].self, from: data)) ?? []
    }

    static func save(_ versions: [EditVersion], id: String) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(versions) else { return }
        try? data.write(to: url(id), options: .atomic)
    }
}

/// Pila de deshacer/rehacer. Los cambios seguidos (arrastrar un slider) cuentan como uno solo.
struct UndoHistory {
    private(set) var undo: [DevelopParams] = []
    private(set) var redo: [DevelopParams] = []
    private var lastChange = Date.distantPast
    let limit = 100
    var window: TimeInterval = 0.8

    var canUndo: Bool { !undo.isEmpty }
    var canRedo: Bool { !redo.isEmpty }

    /// Llamar con el valor anterior cada vez que cambian los parámetros.
    mutating func record(old: DevelopParams, now: Date = Date()) {
        defer { lastChange = now }
        redo.removeAll()
        if now.timeIntervalSince(lastChange) < window, !undo.isEmpty { return }
        undo.append(old)
        if undo.count > limit { undo.removeFirst(undo.count - limit) }
    }

    mutating func popUndo(current: DevelopParams) -> DevelopParams? {
        guard let prev = undo.popLast() else { return nil }
        redo.append(current)
        lastChange = .distantPast
        return prev
    }

    mutating func popRedo(current: DevelopParams) -> DevelopParams? {
        guard let next = redo.popLast() else { return nil }
        undo.append(current)
        lastChange = .distantPast
        return next
    }
}
