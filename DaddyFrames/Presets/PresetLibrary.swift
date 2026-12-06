import Foundation
import SwiftUI

/// Biblioteca de presets en Documents/Presets/<id>.json. Funciona sin internet y sin cuenta.
@MainActor
final class PresetLibrary: ObservableObject {
    static let shared = PresetLibrary()

    @Published private(set) var presets: [PresetRecord] = []
    @Published var toast: String?

    private static var root: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Presets", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    init() { reload() }

    var collections: [String] {
        Array(Set(presets.map(\.collection))).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    func reload() {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.root, includingPropertiesForKeys: nil)) ?? []
        let saved = files.filter { $0.pathExtension == "json" }
            .compactMap { try? dec.decode(PresetRecord.self, from: Data(contentsOf: $0)) }
        // Los incluidos van primero; un archivo guardado con el mismo id solo cambia favorito/colección.
        let overrides = Dictionary(uniqueKeysWithValues: saved.filter { BuiltInPresets.isBuiltIn($0.id) }.map { ($0.id, $0) })
        let builtIns = BuiltInPresets.all.map { b -> PresetRecord in
            var r = b
            if let o = overrides[b.id] { r.favorite = o.favorite; r.collection = o.collection }
            return r
        }
        presets = builtIns + saved.filter { !BuiltInPresets.isBuiltIn($0.id) }.sorted { $0.created < $1.created }
    }

    private func write(_ record: PresetRecord) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(record) else { return }
        try? data.write(to: Self.root.appendingPathComponent("\(record.id).json"), options: .atomic)
    }

    func add(_ new: [PresetRecord]) {
        for r in new { write(r) }
        reload()
    }

    func update(_ id: String, _ change: (inout PresetRecord) -> Void) {
        guard var r = presets.first(where: { $0.id == id }) else { return }
        change(&r)
        write(r)
        reload()
    }

    func toggleFavorite(_ id: String) { update(id) { $0.favorite.toggle() } }
    func move(_ id: String, to collection: String) { update(id) { $0.collection = collection } }

    func delete(_ id: String) {
        try? FileManager.default.removeItem(at: Self.root.appendingPathComponent("\(id).json"))
        reload()
    }

    /// Importa archivos elegidos en Archivos, AirDrop o "Abrir con". Devuelve un resumen en español.
    @discardableResult
    func importURLs(_ urls: [URL]) async -> String {
        let report = await Task.detached(priority: .userInitiated) { () -> PresetImporter.Report in
            var total = PresetImporter.Report()
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
                    total.skipped += 1
                    continue
                }
                let r = PresetImporter.report(data: data, filename: url.lastPathComponent)
                total.presets += r.presets
                total.skipped += r.skipped
            }
            return total
        }.value
        add(report.presets)
        var text: String
        if report.presets.isEmpty {
            text = "No se encontró ningún preset en el archivo."
        } else if report.presets.count == 1 {
            text = "Preset importado: \(report.presets[0].name)"
        } else {
            text = "\(report.presets.count) presets importados"
        }
        if report.skipped > 0 && !report.presets.isEmpty { text += " (\(report.skipped) sin ajustes)" }
        if let w = report.presets.first(where: { !$0.warnings.isEmpty })?.warnings.first, report.presets.count == 1 {
            text += ". " + w
        }
        toast = text
        let shown = text
        Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if toast == shown { toast = nil }
        }
        return text
    }
}
