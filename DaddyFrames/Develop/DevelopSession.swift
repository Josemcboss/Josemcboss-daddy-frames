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
    private(set) var engine: DevelopEngine?
    @Published var fromRaw = false

    @Published var params: DevelopParams {
        didSet {
            if !applyingPreset { activePreset = nil }
            paramsChanged()
        }
    }
    /// Preset de Lightroom aplicado con intensidad ajustable. Se descarta si se toca otro control.
    @Published var activePreset: ActivePreset?
    @Published var presetThumbs: [String: UIImage] = [:]
    private var applyingPreset = false
    private var thumbsInFlight: Set<String> = []
    private let thumbQueue = DispatchQueue(label: "daddyframes.presetthumbs", qos: .utility)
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
            engine = DevelopEngine(original: data, seed: record.seed, fallbackDate: record.created)
        } else {
            engine = nil
        }
        fromRaw = EditStore.isFromRaw(record)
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

    /// Un look es un punto de partida de color: conserva el marco y el sello elegidos.
    func apply(_ look: FilmLook) {
        var p = look.params
        for key in P.finishKeys { if let v = params.values[key] { p.values[key] = v } }
        params = p
    }

    // MARK: - Presets

    struct ActivePreset: Equatable {
        var record: PresetRecord
        var base: DevelopParams
        var amount: Double
    }

    func applyPreset(_ record: PresetRecord) {
        let base = activePreset?.base ?? params
        setActive(ActivePreset(record: record, base: base, amount: 1))
        if let w = record.warnings.first { flash(w, seconds: 4) }
    }

    func setPresetAmount(_ amount: Double) {
        guard var a = activePreset else { return }
        a.amount = amount
        setActive(a)
    }

    func removePreset() {
        guard let a = activePreset else { return }
        applyingPreset = true
        params = a.base
        applyingPreset = false
        activePreset = nil
    }

    private func setActive(_ a: ActivePreset) {
        applyingPreset = true
        params = PresetMerge.apply(a.record, to: a.base, amount: a.amount)
        applyingPreset = false
        activePreset = a
    }

    /// Miniatura del preset sobre la foto (sin otros ajustes), calculada al aparecer en pantalla.
    func ensurePresetThumb(_ record: PresetRecord) {
        guard let engine, presetThumbs[record.id] == nil, !thumbsInFlight.contains(record.id) else { return }
        thumbsInFlight.insert(record.id)
        let p = PresetMerge.apply(record, to: DevelopParams(), amount: 1)
        let id = record.id
        thumbQueue.async { [weak self] in
            let img = engine.renderThumb(p)
            Task { @MainActor in
                self?.thumbsInFlight.remove(id)
                if let img { self?.presetThumbs[id] = img }
            }
        }
    }

    func saveCurrentAsPreset(name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let record = PresetMerge.record(name: clean.isEmpty ? "Mi preset" : clean, from: params)
        PresetLibrary.shared.add([record])
        flash("Preset guardado: \(record.name)")
    }

    /// Crea un .xmp temporal con la edición actual o con un preset de la biblioteca.
    func exportXMP(name: String, params: DevelopParams, includeExtras: Bool) -> URL? {
        XMPExporter.write(name: name, params: params, includeExtras: includeExtras)
    }

    func flash(_ text: String, seconds: Double = 2.2) {
        message = text
        Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if message == text { message = nil }
        }
    }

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

    // MARK: - Base RAW

    var hasRaw: Bool { record.hasRaw }

    /// Revela de nuevo desde el RAW original; los ajustes se conservan, solo cambia la base.
    func useRawBase() {
        guard record.hasRaw, !isExporting else { return }
        isExporting = true
        let rec = record
        Task.detached {
            var ok = false
            if let raw = EditStore.rawData(rec),
               let jpeg = DevelopEngine.decodeRAW(raw, fileExtension: "dng") {
                ok = EditStore.useRawBase(rec, jpeg: jpeg)
            }
            await self.baseChanged(ok, fromRaw: true)
        }
    }

    /// Vuelve al JPEG que hizo la cámara.
    func useCameraBase() {
        guard !isExporting else { return }
        isExporting = true
        let rec = record
        Task.detached {
            let ok = EditStore.useCameraBase(rec)
            await self.baseChanged(ok, fromRaw: false)
        }
    }

    private func baseChanged(_ ok: Bool, fromRaw raw: Bool) {
        isExporting = false
        guard ok, let data = EditStore.originalData(record),
              let newEngine = DevelopEngine(original: data, seed: record.seed) else {
            flash(L("toast.rawFail"))
            return
        }
        engine = newEngine
        fromRaw = raw
        presetThumbs = [:]
        lookThumbs = [:]
        originalImage = newEngine.renderPreview(DevelopParams())
        scheduleRender()
        buildLookThumbs()
        flush()
        flash(L(raw ? "toast.rawOn" : "toast.rawOff"))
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
