import SwiftUI
import UIKit

/// Contador atómico para descartar renders obsoletos mientras se arrastra un slider.
final class RenderGate: @unchecked Sendable {
    private var n = 0
    private let lock = NSLock()
    func next() -> Int { lock.lock(); defer { lock.unlock() }; n += 1; return n }
    var current: Int { lock.lock(); defer { lock.unlock() }; return n }
}

@MainActor
final class DevelopSession: ObservableObject, Identifiable {
    var id: String { record.id }
    private(set) var record: EditRecord
    let engine: DevelopEngine?

    @Published var params: DevelopParams {
        didSet { paramsChanged() }
    }
    @Published var preview: UIImage?
    @Published var originalImage: UIImage?
    @Published var lookThumbs: [String: UIImage] = [:]
    @Published var showOriginal = false
    @Published var isExporting = false
    @Published var message: String?

    private let gate = RenderGate()
    private let queue = DispatchQueue(label: "daddyframes.render", qos: .userInitiated)
    private var saveToken = 0

    init(record: EditRecord) {
        self.record = record
        self.params = record.params
        if let data = EditStore.originalData(record) {
            engine = DevelopEngine(original: data, seed: record.seed)
        } else {
            engine = nil
        }
        originalImage = engine?.renderPreview(DevelopParams())
        preview = originalImage
        scheduleRender()
        buildLookThumbs()
    }

    func binding(_ key: String) -> Binding<Double> {
        Binding(get: { self.params[key] }, set: { self.params[key] = $0 })
    }

    func curveBinding(_ channel: String) -> Binding<[CurvePoint]> {
        Binding(get: { self.params.curve(channel) }, set: { self.params.curves[channel] = $0 })
    }

    func apply(_ look: FilmLook) { params = look.params }

    func resetAll() { params = DevelopParams() }

    // MARK: - Render

    private func paramsChanged() {
        scheduleRender()
        scheduleSave()
    }

    private func scheduleRender() {
        guard let engine else { return }
        let gen = gate.next()
        let gate = self.gate
        let p = params
        queue.async { [weak self] in
            if gate.current != gen { return }
            let img = engine.renderPreview(p)
            if gate.current != gen { return }
            Task { @MainActor in self?.preview = img }
        }
    }

    private func buildLookThumbs() {
        guard let engine else { return }
        queue.async { [weak self] in
            for look in FilmLooks.all {
                let img = engine.renderThumb(look.params)
                Task { @MainActor in
                    if let img { self?.lookThumbs[look.id] = img }
                }
            }
        }
    }

    // MARK: - Guardado no destructivo

    private func scheduleSave() {
        saveToken += 1
        let token = saveToken
        Task {
            try? await Task.sleep(nanoseconds: 600_000_000)
            if token == saveToken { flush() }
        }
    }

    /// Guarda los parámetros (y una miniatura del resultado) en disco.
    func flush() {
        record.params = params
        EditStore.save(record)
        if let preview { EditStore.saveThumbnail(preview, id: record.id) }
    }

    // MARK: - Exportar

    private func finishExport(_ text: String) async {
        isExporting = false
        message = text
        try? await Task.sleep(nanoseconds: 2_200_000_000)
        if message == text { message = nil }
    }

    func exportToPhotos() {
        guard let engine, !isExporting else { return }
        isExporting = true
        let p = params
        Task.detached {
            let data = engine.exportJPEG(p)
            var text = "No se pudo exportar"
            if let data {
                do {
                    try await PhotoSaver.save(processed: data, raw: nil)
                    text = "Guardada en el carrete"
                } catch {
                    text = error.localizedDescription
                }
            }
            await self.finishExport(text)
        }
    }
}
