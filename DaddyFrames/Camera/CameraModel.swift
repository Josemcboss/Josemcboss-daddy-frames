import AVFoundation
import SwiftUI
import UIKit

@MainActor
final class CameraModel: ObservableObject {
    let service = CameraService()

    @Published var authorization: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @Published var caps = CameraCapabilities()
    @Published var ratio: FrameRatio = .r34
    @Published var flash: FlashSetting = .off
    @Published var showGrid = true
    @Published var zoomFactor: CGFloat = 1
    @Published var ev: Float = 0
    @Published var manualMode = false
    @Published var shutterSlider: Double = 0.5   // 0 = más rápido ... 1 = más lento (escala logarítmica)
    @Published var iso: Float = 100
    @Published var rawEnabled = false
    @Published var isCapturing = false
    @Published var toast: String?
    @Published var focusPoint: CGPoint?
    @Published var developRecord: EditRecord?
    @Published var lastThumb: UIImage?
    @Published var showEdits = false
    @Published var showSettings = false
    @Published var showFileImporter = false

    private var lastRecord: EditRecord?
    private var focusToken = 0
    private var pinchBase: CGFloat?
    private var started = false

    var displayZoom: CGFloat { zoomFactor / max(caps.baseFactor, 0.01) }

    var shutterSeconds: Double {
        let s = caps.minDuration * pow(caps.maxDuration / caps.minDuration, shutterSlider)
        return s.isFinite && s > 0 ? s : 1.0 / 60.0
    }

    var shutterLabel: String {
        let s = shutterSeconds
        if s >= 0.5 { return String(format: "%.1f s", s) }
        return "1/\(Int((1 / s).rounded()))"
    }

    // MARK: - Ciclo de vida

    func start() async {
        var status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .video)
            status = AVCaptureDevice.authorizationStatus(for: .video)
        }
        authorization = status
        guard status == .authorized, !started else { return }
        started = true
        configure(position: .back)
        service.start()
    }

    func scenePhaseChanged(_ phase: ScenePhase) {
        guard authorization == .authorized, started else { return }
        if phase == .active { service.start() } else { service.stop() }
    }

    private func configure(position: AVCaptureDevice.Position) {
        service.configure(position: position) { [weak self] caps in
            Task { @MainActor in self?.apply(caps) }
        }
    }

    private func apply(_ caps: CameraCapabilities) {
        self.caps = caps
        zoomFactor = caps.baseFactor
        ev = 0
        manualMode = false
        iso = min(max(iso, caps.minISO), caps.maxISO)
        if !caps.hasFlash { flash = .off }
        if !caps.supportsRAW { rawEnabled = false }
    }

    // MARK: - Controles

    func flipCamera() {
        configure(position: caps.position == .back ? .front : .back)
    }

    func cycleFlash() { flash = flash.next }

    func setZoom(_ factor: CGFloat) {
        guard factor.isFinite else { return }
        let c = min(max(factor, caps.minZoom), caps.maxZoom)
        zoomFactor = c
        service.setZoom(c, animated: false)
    }

    func selectLens(_ stop: LensStop) {
        let c = min(max(stop.deviceFactor, caps.minZoom), caps.maxZoom)
        zoomFactor = c
        service.setZoom(c, animated: true)
    }

    func pinchChanged(_ magnification: CGFloat) {
        guard magnification.isFinite, magnification > 0 else { return }
        if pinchBase == nil { pinchBase = zoomFactor }
        setZoom((pinchBase ?? zoomFactor) * magnification)
    }

    func pinchEnded() { pinchBase = nil }

    func focus(at location: CGPoint) {
        guard let layer = service.previewLayer else { return }
        let devicePoint = layer.captureDevicePointConverted(fromLayerPoint: location)
        service.focus(at: devicePoint)
        focusPoint = location
        focusToken += 1
        let token = focusToken
        Task {
            try? await Task.sleep(nanoseconds: 1_300_000_000)
            if token == focusToken { focusPoint = nil }
        }
    }

    func setEV(_ value: Float) {
        ev = value
        service.setExposureBias(value)
    }

    func toggleManual() {
        if manualMode {
            manualMode = false
            service.exitManual()
            service.setExposureBias(ev)
        } else {
            manualMode = true
            service.enterManual { [weak self] duration, iso in
                Task { @MainActor in
                    guard let self else { return }
                    let d = min(max(duration, self.caps.minDuration), self.caps.maxDuration)
                    let slider = log(d / self.caps.minDuration) / log(self.caps.maxDuration / self.caps.minDuration)
                    self.shutterSlider = slider.isFinite ? min(max(slider, 0), 1) : 0.5
                    self.iso = min(max(iso, self.caps.minISO), self.caps.maxISO)
                }
            }
        }
    }

    func manualChanged() {
        service.setManual(duration: shutterSeconds, iso: iso)
    }

    // MARK: - Captura

    func capture() {
        guard !isCapturing else { return }
        isCapturing = true
        let wantsRAW = rawEnabled && caps.supportsRAW
        service.capture(flash: flash.avMode, raw: wantsRAW, ratio: ratio.value) { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                self.isCapturing = false
                switch result {
                case .success(let record):
                    self.showToast(wantsRAW ? "Foto + RAW guardados" : "Foto guardada")
                    if let record { self.lastThumb = EditStore.thumbnail(record); self.lastRecord = record }
                case .failure(let error): self.showToast(error.localizedDescription)
                }
            }
        }
    }

    func openLast() {
        if let r = lastRecord ?? EditStore.loadAll().first { developRecord = r }
    }

    func importPhoto(_ data: Data) {
        if let r = EditStore.create(original: data, raw: nil, source: "photos") {
            lastRecord = r
            lastThumb = EditStore.thumbnail(r)
            developRecord = r
        } else {
            showToast("No se pudo importar la foto")
        }
    }

    func loadLastThumb() {
        if lastThumb == nil, let r = EditStore.loadAll().first {
            lastRecord = r
            lastThumb = EditStore.thumbnail(r)
        }
    }

    func notify(_ text: String) { showToast(text) }

    func importFile(_ url: URL) {
        Task.detached {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let ext = url.pathExtension.lowercased()
            guard let data = try? Data(contentsOf: url) else {
                await self.notify(L("toast.importFail")); return
            }
            var record: EditRecord?
            if DevelopEngine.rawExtensions.contains(ext) {
                if let jpeg = DevelopEngine.decodeRAW(data, fileExtension: ext) {
                    record = EditStore.create(original: jpeg, raw: data, source: "file")
                }
            } else {
                record = EditStore.create(original: data, raw: nil, source: "file")
            }
            await self.openImported(record)
        }
    }

    private func openImported(_ record: EditRecord?) {
        guard let record else { showToast(L("toast.importFail")); return }
        lastRecord = record
        lastThumb = EditStore.thumbnail(record)
        developRecord = record
    }

    private func showToast(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if toast == text { toast = nil }
        }
    }
}
