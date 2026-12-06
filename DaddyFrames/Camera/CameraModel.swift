import AVFoundation
import Combine
import SwiftUI
import UIKit

@MainActor
final class CameraModel: ObservableObject {
    let service = CameraService()

    init() {
        // Solo avisa cuando cambia la pose elegida (no al mover la silueta).
        poses.$current.dropFirst().sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
    }

    @Published var authorization: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @Published var caps = CameraCapabilities()
    @Published var ratio: FrameRatio = .r34 { didSet { syncFind() } }
    @Published var flash: FlashSetting = .off
    /// Guías de composición visibles (tercios por defecto).
    @Published var guides: Set<GuideStyle> = [.thirds] {
        didSet {
            if guides.contains(.horizon) { level.start() } else { level.stop() }
        }
    }
    var showGrid: Bool {
        get { guides.contains(.thirds) }
        set { if newValue { guides.insert(.thirds) } else { guides.remove(.thirds) } }
    }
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

    // Cámara Pro
    private var bag = Set<AnyCancellable>()
    let find = FindModel()
    let poses = PoseModel()
    @Published var showPoses = false
    let pipeline = LivePipeline()
    let sink = LiveSink()
    let level = LevelMonitor()
    @Published var histogram = Histogram.empty
    @Published var showHistogram = false { didSet { pushLive() } }
    @Published var zebras = false { didSet { pushLive() } }
    @Published var peaking = false { didSet { pushLive() } }
    @Published var loupe = false { didSet { pushLive() } }
    @Published var loupePoint = CGPoint(x: 0.5, y: 0.5) { didSet { pushLive() } }
    @Published var liveLookName: String?
    @Published var wbKelvin: Float?
    @Published var wbTint: Float = 0
    @Published var manualFocus = false
    @Published var lensPosition: Float = 0.5
    @Published var macroAuto = true
    @Published var macroSupported = false
    @Published var manualFocusSupported = false
    @Published var processZero = false
    @Published var hud: HUDItem?
    @Published var readout = DeviceReadout()
    @Published var showLooks = false
    private var liveLookParams: DevelopParams?

    // Video
    @Published var videoMode = false { didSet { syncFind() } }
    @Published var videoSettings = VideoSettings.load() { didSet { videoSettings.save(); syncFind() } }
    @Published var videoCaps = VideoCaps()
    @Published var isRecording = false
    @Published var recStatus = RecStatus()
    @Published var hudVisible = true
    @Published var showMedia = false
    @Published var liveLUTName: String?
    @Published var lutAmount = 1.0 { didSet { pushLive() } }
    private var liveLUT: CubeLUT?
    private var statusTask: Task<Void, Never>?
    private var readoutTask: Task<Void, Never>?

    var liveVisible: Bool { liveLookParams != nil || liveLUT != nil || zebras || peaking }

    private var lastRecord: EditRecord?
    private var focusToken = 0
    private var pinchBase: CGFloat?
    private var started = false

    /// Proporción (ancho/alto) del visor: la foto usa la relación elegida; el video 16:9 (o 9:16).
    var viewRatio: CGFloat {
        guard videoMode else { return ratio.value }
        return videoSettings.landscape ? 16.0 / 9.0 : 9.0 / 16.0
    }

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
        wireLive()
    }

    private func wireLive() {
        let pipeline = self.pipeline
        let finder = find.engine
        service.onFrame = { pb in pipeline.handle(pb); finder.handle(pb) }
        syncFind()
        pipeline.onImage = { [weak self] main, loupe in
            self?.sink.main?.show(main)
            self?.sink.loupe?.show(loupe)
        }
        pipeline.onHistogram = { [weak self] h in
            Task { @MainActor in self?.histogram = h }
        }
        UIDevice.current.isBatteryMonitoringEnabled = true
        readoutTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self else { return }
                if self.hud != nil { self.refreshReadout() }
            }
        }
    }

    /// Le dice a Find the Shot qué proporción tiene el visor y el fotograma de la cámara.
    func syncFind() {
        find.update(frameAspect: videoMode ? viewRatio : 0.75, viewRatio: viewRatio)
    }

    func refreshReadout() {
        guard var r = service.readout() else { return }
        let level = UIDevice.current.batteryLevel
        r.battery = level < 0 ? -1 : Int((level * 100).rounded())
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: r.thermal = L("tech.thermal.nominal")
        case .fair: r.thermal = L("tech.thermal.fair")
        case .serious: r.thermal = L("tech.thermal.serious")
        case .critical: r.thermal = L("tech.thermal.critical")
        @unknown default: r.thermal = "—"
        }
        readout = r
    }

    func pushLive() {
        var s = LivePipeline.Settings()
        s.look = liveLookParams
        s.lut = liveLUT
        s.lutAmount = lutAmount
        s.zebras = zebras
        s.peaking = peaking
        s.loupe = loupe
        s.loupePoint = loupePoint
        s.histogram = showHistogram
        pipeline.update(s)
        if !liveVisible { sink.main?.show(nil) }
        if !loupe { sink.loupe?.show(nil) }
        if !showHistogram { histogram = .empty }
    }

    // MARK: - Cámara Pro

    /// Look o preset aplicado en vivo; al disparar, la foto queda con ese look como edición (no destructiva).
    func setLiveLook(name: String?, params: DevelopParams?) {
        liveLookName = name
        liveLookParams = params
        pushLive()
    }

    func toggleGuide(_ g: GuideStyle) {
        if guides.contains(g) { guides.remove(g) } else { guides.insert(g) }
    }

    func setWB(_ kelvin: Float?) {
        wbKelvin = kelvin
        service.setWhiteBalance(kelvin: kelvin, tint: wbTint)
    }

    func setTint(_ tint: Float) {
        wbTint = tint
        if let k = wbKelvin { service.setWhiteBalance(kelvin: k, tint: tint) }
    }

    func toggleManualFocus() {
        guard manualFocusSupported else { notify(L("toast.noManualFocus")); return }
        manualFocus.toggle()
        service.setLensPosition(manualFocus ? lensPosition : nil)
    }

    func setLensPosition(_ p: Float) {
        lensPosition = p
        if manualFocus { service.setLensPosition(p) }
    }

    func toggleMacro() {
        guard macroSupported else { notify(L("toast.noMacro")); return }
        macroAuto.toggle()
        service.setMacroAuto(macroAuto)
    }

    func selectHUD(_ item: HUDItem) {
        hud = hud == item ? nil : item
        if hud != nil { refreshReadout() }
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
        wbKelvin = nil
        manualFocus = false
        macroSupported = service.macroSupported
        manualFocusSupported = service.supportsManualFocus
        macroAuto = true
    }

    // MARK: - Controles

    func flipCamera() {
        if videoMode { notify(L("video.noFlip")); return }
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
        if let layer = service.previewLayer, layer.bounds.width > 0, layer.bounds.height > 0 {
            // El visor recorta (aspectFill) el fotograma 3:4: se vuelve a las coordenadas del fotograma completo.
            let f: CGFloat = videoMode ? viewRatio : 0.75, r = viewRatio
            var x = location.x / layer.bounds.width, y = location.y / layer.bounds.height
            if r > f { y = 0.5 + (y - 0.5) * (f / r) } else if r < f { x = 0.5 + (x - 0.5) * (r / f) }
            loupePoint = CGPoint(x: min(max(x, 0), 1), y: min(max(y, 0), 1))
        }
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
                    if self.videoMode { self.manualChanged() }
                }
            }
        }
    }

    func manualChanged() {
        if videoMode {
            service.setShutterAngle(videoSettings, iso: iso)
        } else {
            service.setManual(duration: shutterSeconds, iso: iso)
        }
    }

    // MARK: - Video

    func setVideoMode(_ on: Bool) {
        guard on != videoMode, !isRecording else { return }
        if on {
            Task {
                if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                    _ = await AVCaptureDevice.requestAccess(for: .audio)
                }
                if AVCaptureDevice.authorizationStatus(for: .audio) != .authorized { notify(L("video.noMic")) }
                videoMode = true
                manualMode = false
                service.exitManual()
                service.setVideoMode(true, settings: videoSettings) { [weak self] vc in
                    Task { @MainActor in self?.applyVideoCaps(vc) }
                }
                startStatusLoop()
            }
        } else {
            videoMode = false
            manualMode = false
            statusTask?.cancel()
            service.setVideoMode(false, settings: videoSettings) { _ in }
            configure(position: caps.position)
        }
    }

    private func applyVideoCaps(_ vc: VideoCaps) {
        videoCaps = vc
        var s = videoSettings
        if !vc.heights.contains(s.height) { s.height = vc.heights.first ?? 1080 }
        let fpsList = vc.fps(for: s.height)
        if !fpsList.contains(s.fps), let f = fpsList.contains(30) ? 30 : fpsList.first { s.fps = f }
        if !vc.codecs.contains(s.codec) { s.codec = vc.codecs.contains(.hevc) ? .hevc : .h264 }
        if s != videoSettings {
            videoSettings = s
            service.updateVideo(s) { [weak self] v in Task { @MainActor in self?.videoCaps = v } }
        }
        zoomFactor = caps.baseFactor
        manualMode = false
        service.setWhiteBalance(kelvin: wbKelvin, tint: wbTint)
    }

    /// Cambia un ajuste de video y vuelve a configurar la cámara.
    func changeVideo(_ edit: (inout VideoSettings) -> Void) {
        guard !isRecording else { notify(L("video.busy")); return }
        var s = videoSettings
        edit(&s)
        // Una resolución nueva puede no admitir los fps actuales.
        let fpsList = videoCaps.fps(for: s.height)
        if !fpsList.isEmpty, !fpsList.contains(s.fps) {
            s.fps = fpsList.contains(30) ? 30 : (fpsList.first ?? s.fps)
        }
        videoSettings = s
        manualMode = false
        service.updateVideo(s) { [weak self] v in Task { @MainActor in self?.videoCaps = v } }
    }

    func selectMic(_ id: String) {
        service.selectMic(id)
        videoCaps.selectedMic = id
    }

    func toggleRecord() {
        guard videoMode else { return }
        if isRecording {
            service.stopRecording()
            return
        }
        if ClipStore.freeSpaceGB() < 0.5 { notify(L("video.noSpace")); return }
        isRecording = true
        let settings = videoSettings
        let look = liveLookParams ?? DevelopParams()
        let lutName = liveLUTName
        let amount = lutAmount
        service.startRecording(settings) { [weak self] url, error in
            Task { @MainActor in
                guard let self else { return }
                self.isRecording = false
                let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
                guard size > 0 else { self.notify(error?.localizedDescription ?? L("video.failed")); return }
                guard var rec = await ClipStore.add(recorded: url, codec: settings.codec.label) else {
                    self.notify(L("video.failed")); return
                }
                // El video se graba limpio; el look y el LUT en vivo quedan como edición del clip.
                rec.params = look
                rec.lutName = lutName
                rec.lutAmount = amount
                ClipStore.save(rec)
                try? await PhotoSaver.saveVideo(at: ClipStore.videoURL(rec.id))
                self.notify(L("video.saved"))
            }
        }
    }

    private func startStatusLoop() {
        statusTask?.cancel()
        statusTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                var st = RecStatus()
                st.seconds = self.service.recordedSeconds
                st.level = self.videoCaps.hasAudio ? self.service.audioLevel : 0
                let b = UIDevice.current.batteryLevel
                st.battery = b < 0 ? -1 : Int((b * 100).rounded())
                st.freeGB = ClipStore.freeSpaceGB()
                self.recStatus = st
                if self.isRecording, st.freeGB < 0.25 {
                    self.notify(L("video.noSpace"))
                    self.service.stopRecording()
                }
                try? await Task.sleep(nanoseconds: self.isRecording ? 100_000_000 : 400_000_000)
            }
        }
    }

    // MARK: - LUT

    func setLUT(_ name: String?) {
        liveLUTName = name
        liveLUT = name.flatMap { LUTStore.load($0) }
        if name != nil && liveLUT == nil { notify(L("lut.invalid")); liveLUTName = nil }
        pushLive()
    }

    func importLUT(_ url: URL) {
        if let name = LUTStore.importFile(url) { setLUT(name) } else { notify(L("lut.invalid")) }
    }

    // MARK: - Captura

    func capture() {
        if videoMode { toggleRecord(); return }
        guard !isCapturing else { return }
        isCapturing = true
        let wantsRAW = rawEnabled && caps.supportsRAW
        service.capture(flash: flash.avMode, raw: wantsRAW, processZero: processZero, ratio: ratio.value,
                        look: liveLookParams) { [weak self] result in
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
