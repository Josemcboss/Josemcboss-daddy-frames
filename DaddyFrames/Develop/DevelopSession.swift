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
            if oldValue == params { return }
            if !applyingPreset { activePreset = nil }
            if !timeTravel {
                history.record(old: oldValue)
                canUndo = history.canUndo
                canRedo = history.canRedo
            }
            paramsChanged()
        }
    }
    private var history = UndoHistory()
    private var timeTravel = false
    @Published var canUndo = false
    @Published var canRedo = false

    // Edición inteligente
    @Published var quickActions: [AutoAnalysis.Action] = []
    @Published var versions: [EditVersion] = []
    @Published var selectedMaskID: String?
    @Published var showMaskOverlay = true
    @Published var maskOverlay: UIImage?
    @Published var analyzing = false
    @Published var brushSize = 0.04
    @Published var brushErase = false
    @Published var retouchClone = false
    @Published var cloneDX = 0.12
    @Published var cloneDY = 0.0
    /// Al dibujar máscaras o retoques se muestra la foto completa, sin el recorte.
    @Published var editingSpace = false { didSet { if oldValue != editingSpace { scheduleRender() } } }
    @Published var adaptive = UserDefaults.standard.bool(forKey: "adaptivePresets") {
        didSet {
            UserDefaults.standard.set(adaptive, forKey: "adaptivePresets")
            if let a = activePreset { setActive(a) }
        }
    }
    private var stats: AutoAnalysis.Stats?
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
            engine?.maskDir = EditStore.maskDir(record.id)
        } else {
            engine = nil
        }
        fromRaw = EditStore.isFromRaw(record)
        originalImage = engine?.renderPreview(DevelopParams())
        preview = originalImage
        versions = VersionStore.load(record.id)
        scheduleRender()
        buildLookThumbs()
        analyze()
    }

    private func analyze() {
        guard let engine else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let st = engine.analyze()
            Task { @MainActor in
                self?.stats = st
                if let st { self?.quickActions = AutoAnalysis.actions(for: st) }
            }
        }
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
        var merged = PresetMerge.apply(a.record, to: a.base, amount: a.amount)
        if adaptive, let st = stats {
            for (key, delta) in AutoAnalysis.adaptiveDelta(for: st) {
                merged[key] = min(max(merged[key] + delta * a.amount, -2), 2)
            }
        }
        params = merged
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
        let geo = !editingSpace
        let overlayMask: LocalMask? = (showMaskOverlay && editingSpace) ? selectedMask : nil
        queue.async { [weak self] in
            if gate.current != gen { return }
            let img = engine.renderPreview(p, geometry: geo)
            let overlay = overlayMask.flatMap { engine.renderMaskOverlay($0) }
            if gate.current != gen { return }
            Task { @MainActor in
                self?.preview = img
                self?.maskOverlay = overlay
            }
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
        newEngine.maskDir = EditStore.maskDir(record.id)
        analyze()
        fromRaw = raw
        presetThumbs = [:]
        lookThumbs = [:]
        originalImage = newEngine.renderPreview(DevelopParams())
        scheduleRender()
        buildLookThumbs()
        flush()
        flash(L(raw ? "toast.rawOn" : "toast.rawOff"))
    }

    // MARK: - Deshacer, rehacer y versiones

    func undo() {
        guard let prev = history.popUndo(current: params) else { return }
        timeTravel = true
        params = prev
        timeTravel = false
        canUndo = history.canUndo
        canRedo = history.canRedo
    }

    func redo() {
        guard let next = history.popRedo(current: params) else { return }
        timeTravel = true
        params = next
        timeTravel = false
        canUndo = history.canUndo
        canRedo = history.canRedo
    }

    func saveVersion(name: String? = nil) {
        let n = name ?? "\(L("hist.version")) \(versions.count + 1)"
        versions.insert(EditVersion(name: n, params: params), at: 0)
        VersionStore.save(versions, id: record.id)
        flash(L("hist.saved"))
    }

    func restore(_ v: EditVersion) {
        params = v.params
        flash(String(format: L("hist.restored"), v.name))
    }

    func deleteVersion(_ v: EditVersion) {
        versions.removeAll { $0.id == v.id }
        VersionStore.save(versions, id: record.id)
    }

    func copySettings() {
        SettingsClipboard.copied = params
        flash(L("clip.copied"))
    }

    func pasteSettings(groups: Set<SettingsGroup>) {
        guard let src = SettingsClipboard.copied else { return }
        params = SettingsClipboard.paste(src, into: params, groups: groups)
        flash(L("clip.pasted"))
    }

    /// Guarda la edición actual como archivo .dfpreset para compartir.
    func presetFileURL(name: String) -> URL? {
        let rec = PresetMerge.record(name: name, from: params)
        return PresetFile.write(rec)
    }

    // MARK: - Acciones automáticas

    func apply(_ action: AutoAnalysis.Action) {
        var p = params
        for (k, v) in action.changes { p[k] = v }
        params = p
        flash(L("auto.applied"))
    }

    // MARK: - Máscaras

    var selectedMask: LocalMask? { params.masks.first { $0.id == selectedMaskID } }

    func addMask(_ kind: MaskKind) {
        if kind.isAutomatic {
            guard let engine, !analyzing else { return }
            analyzing = true
            Task.detached {
                let ok = engine.prepareMask(kind)
                await self.finishAdding(kind, ok: ok)
            }
        } else {
            insert(LocalMask(kind: kind))
        }
    }

    private func finishAdding(_ kind: MaskKind, ok: Bool) {
        analyzing = false
        if ok { insert(LocalMask(kind: kind)) } else { flash(L("mask.notFound"), seconds: 3) }
    }

    private func insert(_ m: LocalMask) {
        var p = params
        p.masks.append(m)
        params = p
        selectedMaskID = m.id
        showMaskOverlay = true
    }

    func updateMask(_ id: String, _ change: (inout LocalMask) -> Void) {
        guard let i = params.masks.firstIndex(where: { $0.id == id }) else { return }
        var p = params
        change(&p.masks[i])
        params = p
    }

    func removeMask(_ id: String) {
        params.masks.removeAll { $0.id == id }
        if selectedMaskID == id { selectedMaskID = params.masks.last?.id }
        maskOverlay = nil
    }

    func maskValue(_ id: String, _ key: String) -> Binding<Double> {
        Binding(
            get: { self.params.masks.first { $0.id == id }?.values[key] ?? 0 },
            set: { v in
                self.updateMask(id) {
                    if abs(v) < 1e-9 { $0.values.removeValue(forKey: key) } else { $0.values[key] = v }
                }
            })
    }

    func maskFeather(_ id: String) -> Binding<Double> {
        Binding(get: { self.params.masks.first { $0.id == id }?.feather ?? 0 },
                set: { v in self.updateMask(id) { $0.feather = v } })
    }

    func maskDensity(_ id: String) -> Binding<Double> {
        Binding(get: { self.params.masks.first { $0.id == id }?.density ?? 1 },
                set: { v in self.updateMask(id) { $0.density = v } })
    }

    func commitBrush(_ points: [CGPoint]) {
        guard !points.isEmpty, let m = selectedMask, m.kind == .brush else { return }
        let stroke = BrushStroke(points: points, radius: brushSize, erase: brushErase)
        updateMask(m.id) { $0.strokes.append(stroke) }
    }

    // MARK: - Retoque

    func addRetouch(_ points: [CGPoint]) {
        guard !points.isEmpty else { return }
        let spot = RetouchSpot(clone: retouchClone,
                               strokes: [BrushStroke(points: points, radius: brushSize, erase: false)],
                               dx: cloneDX, dy: cloneDY)
        var p = params
        p.retouch.append(spot)
        params = p
    }

    func clearRetouch() { params.retouch = [] }

    // MARK: - Bokeh

    func setBokeh(_ amount: Double) {
        if amount > 0, let engine, !analyzing, params[P.bokehAmount] == 0 {
            analyzing = true
            Task.detached {
                let ok = engine.prepareBokeh()
                await self.finishBokeh(ok, amount)
            }
        } else {
            params[P.bokehAmount] = amount
        }
    }

    private func finishBokeh(_ ok: Bool, _ amount: Double) {
        analyzing = false
        if ok { params[P.bokehAmount] = amount } else { flash(L("bokeh.notFound"), seconds: 3) }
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
