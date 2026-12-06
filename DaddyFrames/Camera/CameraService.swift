import AVFoundation
import UIKit

/// Envuelve AVCaptureSession. Toda la configuración corre en `queue`.
final class CameraService: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    weak var previewLayer: AVCaptureVideoPreviewLayer?

    let queue = DispatchQueue(label: "com.josemcboss.daddyframes.camera")
    let photoOutput = AVCapturePhotoOutput()
    let videoOutput = AVCaptureVideoDataOutput()
    private let frameQueue = DispatchQueue(label: "com.josemcboss.daddyframes.frames", qos: .userInitiated)
    /// Fotogramas para el visor en vivo (histograma, zebras, peaking, looks). Se llama en `frameQueue`.
    var onFrame: ((CVPixelBuffer) -> Void)?
    var device: AVCaptureDevice?
    var input: AVCaptureDeviceInput?
    var manualExposure = false
    private var inFlight: [Int64: CaptureProcessor] = [:]
    // Video
    let movieOutput = AVCaptureMovieFileOutput()
    var audioInput: AVCaptureDeviceInput?
    var recordingDelegate: RecordingDelegate?

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(subjectAreaChanged),
            name: AVCaptureDevice.subjectAreaDidChangeNotification,
            object: nil
        )
    }

    // MARK: - Sesión

    func start() {
        queue.async {
            if !self.session.isRunning { self.session.startRunning() }
        }
    }

    func stop() {
        queue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    func configure(position: AVCaptureDevice.Position, completion: @escaping (CameraCapabilities) -> Void) {
        queue.async {
            guard let dev = Self.bestDevice(position: position) else { return }

            self.session.beginConfiguration()
            self.session.sessionPreset = .photo

            if let old = self.input { self.session.removeInput(old) }
            self.input = nil

            guard let newInput = try? AVCaptureDeviceInput(device: dev),
                  self.session.canAddInput(newInput) else {
                self.session.commitConfiguration()
                return
            }
            self.session.addInput(newInput)
            self.input = newInput
            self.device = dev
            self.manualExposure = false

            if !self.session.outputs.contains(self.photoOutput), self.session.canAddOutput(self.photoOutput) {
                self.session.addOutput(self.photoOutput)
            }
            self.photoOutput.maxPhotoQualityPrioritization = .quality
            self.photoOutput.isAppleProRAWEnabled = self.photoOutput.isAppleProRAWSupported
            if !self.session.outputs.contains(self.videoOutput), self.session.canAddOutput(self.videoOutput) {
                self.videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                self.videoOutput.alwaysDiscardsLateVideoFrames = true
                self.videoOutput.setSampleBufferDelegate(self, queue: self.frameQueue)
                self.session.addOutput(self.videoOutput)
            }
            self.session.commitConfiguration()
            if let c = self.videoOutput.connection(with: .video) {
                if c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
                c.automaticallyAdjustsVideoMirroring = false
                if c.isVideoMirroringSupported { c.isVideoMirrored = (position == .front) }
            }

            let caps = Self.capabilities(for: dev, output: self.photoOutput)
            do {
                try dev.lockForConfiguration()
                dev.videoZoomFactor = min(max(caps.baseFactor, caps.minZoom), caps.maxZoom)
                if dev.isFocusModeSupported(.continuousAutoFocus) { dev.focusMode = .continuousAutoFocus }
                if dev.isExposureModeSupported(.continuousAutoExposure) { dev.exposureMode = .continuousAutoExposure }
                dev.unlockForConfiguration()
            } catch {}

            DispatchQueue.main.async { completion(caps) }
        }
    }

    private static func bestDevice(position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        let types: [AVCaptureDevice.DeviceType]
        if position == .front {
            types = [.builtInWideAngleCamera]
        } else {
            types = [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
        }
        for type in types {
            if let d = AVCaptureDevice.default(type, for: .video, position: position) { return d }
        }
        return nil
    }

    static func capabilities(for dev: AVCaptureDevice, output: AVCapturePhotoOutput) -> CameraCapabilities {
        var caps = CameraCapabilities()
        caps.position = dev.position
        caps.hasFlash = dev.hasFlash
        caps.minEV = max(dev.minExposureTargetBias, -3)
        caps.maxEV = min(dev.maxExposureTargetBias, 3)

        let format = dev.activeFormat
        caps.minISO = format.minISO
        caps.maxISO = format.maxISO
        caps.minDuration = max(CMTimeGetSeconds(format.minExposureDuration), 1.0 / 20000.0)
        caps.maxDuration = min(CMTimeGetSeconds(format.maxExposureDuration), 1.0)

        let rawTypes = output.availableRawPhotoPixelFormatTypes
        caps.supportsProRAW = rawTypes.contains { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) }
        caps.supportsRAW = !rawTypes.isEmpty

        // Zoom y lentes
        let switchOvers = dev.virtualDeviceSwitchOverVideoZoomFactors.map { CGFloat(truncating: $0) }
        let hasUltraWide = dev.constituentDevices.contains { $0.deviceType == .builtInUltraWideCamera }
        let base: CGFloat = hasUltraWide ? (switchOvers.first ?? 2) : 1
        caps.baseFactor = base
        caps.minZoom = max(dev.minAvailableVideoZoomFactor, 1)
        caps.maxZoom = min(dev.maxAvailableVideoZoomFactor, base * 15)

        var stops: [LensStop] = []
        if dev.position == .back {
            if hasUltraWide {
                stops.append(LensStop(label: "0,5", displayZoom: 0.5, deviceFactor: 1))
            }
            stops.append(LensStop(label: "1", displayZoom: 1, deviceFactor: base))
            let rest = hasUltraWide ? Array(switchOvers.dropFirst()) : switchOvers
            for f in rest {
                let display = (f / base * 2).rounded() / 2
                stops.append(LensStop(label: Self.format(display), displayZoom: display, deviceFactor: f))
            }
            if !stops.contains(where: { abs($0.displayZoom - 2) < 0.1 }), caps.maxZoom >= base * 2 {
                stops.append(LensStop(label: "2", displayZoom: 2, deviceFactor: base * 2))
                stops.sort { $0.displayZoom < $1.displayZoom }
            }
        }
        caps.lensStops = stops
        return caps
    }

    private static func format(_ v: CGFloat) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%.1f", Double(v)).replacingOccurrences(of: ".", with: ",")
    }

    // MARK: - Zoom, enfoque, exposición

    func setZoom(_ factor: CGFloat, animated: Bool) {
        queue.async {
            guard let d = self.device, factor.isFinite, factor > 0 else { return }
            let f = min(max(factor, d.minAvailableVideoZoomFactor), d.maxAvailableVideoZoomFactor)
            do {
                try d.lockForConfiguration()
                if d.isRampingVideoZoom { d.cancelVideoZoomRamp() }
                if animated { d.ramp(toVideoZoomFactor: f, withRate: 8) } else { d.videoZoomFactor = f }
                d.unlockForConfiguration()
            } catch {}
        }
    }

    /// `point` en coordenadas del dispositivo (0...1), ya convertido desde la capa.
    func focus(at point: CGPoint) {
        queue.async {
            guard let d = self.device else { return }
            do {
                try d.lockForConfiguration()
                if d.isFocusPointOfInterestSupported, d.isFocusModeSupported(.autoFocus) {
                    d.focusPointOfInterest = point
                    d.focusMode = .autoFocus
                }
                if !self.manualExposure, d.isExposurePointOfInterestSupported, d.isExposureModeSupported(.autoExpose) {
                    d.exposurePointOfInterest = point
                    d.exposureMode = .autoExpose
                }
                d.isSubjectAreaChangeMonitoringEnabled = true
                d.unlockForConfiguration()
            } catch {}
        }
    }

    @objc private func subjectAreaChanged() {
        queue.async {
            guard let d = self.device else { return }
            do {
                try d.lockForConfiguration()
                if d.isFocusModeSupported(.continuousAutoFocus) { d.focusMode = .continuousAutoFocus }
                if !self.manualExposure, d.isExposureModeSupported(.continuousAutoExposure) {
                    d.exposureMode = .continuousAutoExposure
                }
                d.isSubjectAreaChangeMonitoringEnabled = false
                d.unlockForConfiguration()
            } catch {}
        }
    }

    func setExposureBias(_ ev: Float) {
        queue.async {
            guard let d = self.device else { return }
            let v = min(max(ev, d.minExposureTargetBias), d.maxExposureTargetBias)
            d.setExposureTargetBias(v, completionHandler: nil)
        }
    }

    func enterManual(completion: @escaping (Double, Float) -> Void) {
        queue.async {
            guard let d = self.device, d.isExposureModeSupported(.custom) else { return }
            let f = d.activeFormat
            let minD = CMTimeGetSeconds(f.minExposureDuration)
            let maxD = CMTimeGetSeconds(f.maxExposureDuration)
            var duration = CMTimeGetSeconds(d.exposureDuration)
            if !duration.isFinite || duration <= 0 { duration = 1.0 / 60.0 }
            duration = min(max(duration, minD), maxD)
            var iso = d.iso
            if !iso.isFinite { iso = f.minISO }
            iso = min(max(iso, f.minISO), f.maxISO)
            self.manualExposure = true
            do {
                try d.lockForConfiguration()
                let time = CMTime(seconds: duration, preferredTimescale: 1_000_000_000)
                d.setExposureModeCustom(duration: time, iso: iso, completionHandler: nil)
                d.unlockForConfiguration()
            } catch {}
            DispatchQueue.main.async { completion(duration, iso) }
        }
    }

    func setManual(duration: Double, iso: Float) {
        queue.async {
            guard let d = self.device, self.manualExposure,
                  duration.isFinite, iso.isFinite, duration > 0 else { return }
            let f = d.activeFormat
            let minD = CMTimeGetSeconds(f.minExposureDuration)
            let maxD = CMTimeGetSeconds(f.maxExposureDuration)
            let dur = CMTime(seconds: min(max(duration, minD), maxD), preferredTimescale: 1_000_000_000)
            let isoValue = min(max(iso, f.minISO), f.maxISO)
            do {
                try d.lockForConfiguration()
                d.setExposureModeCustom(duration: dur, iso: isoValue, completionHandler: nil)
                d.unlockForConfiguration()
            } catch {}
        }
    }

    func exitManual() {
        queue.async {
            guard let d = self.device else { return }
            self.manualExposure = false
            do {
                try d.lockForConfiguration()
                if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure }
                d.unlockForConfiguration()
            } catch {}
        }
    }

    // MARK: - Visor en vivo

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let handler = onFrame, let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        handler(pb)
    }

    // MARK: - Balance de blancos, enfoque manual y macro

    /// `kelvin` nil = automático.
    func setWhiteBalance(kelvin: Float?, tint: Float) {
        queue.async {
            guard let d = self.device else { return }
            do {
                try d.lockForConfiguration()
                if let k = kelvin, d.isWhiteBalanceModeSupported(.locked) {
                    let t = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(
                        temperature: min(max(k, WBPreset.minKelvin), WBPreset.maxKelvin),
                        tint: min(max(tint, -150), 150))
                    var g = d.deviceWhiteBalanceGains(for: t)
                    let m = d.maxWhiteBalanceGain
                    g.redGain = min(max(g.redGain, 1), m)
                    g.greenGain = min(max(g.greenGain, 1), m)
                    g.blueGain = min(max(g.blueGain, 1), m)
                    d.setWhiteBalanceModeLocked(with: g, completionHandler: nil)
                } else if d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                    d.whiteBalanceMode = .continuousAutoWhiteBalance
                }
                d.unlockForConfiguration()
            } catch {}
        }
    }

    var supportsManualFocus: Bool { device?.isLockingFocusWithCustomLensPositionSupported ?? false }

    /// `position` nil = enfoque automático continuo; 0 = cerca, 1 = lejos.
    func setLensPosition(_ position: Float?) {
        queue.async {
            guard let d = self.device else { return }
            do {
                try d.lockForConfiguration()
                if let p = position, d.isLockingFocusWithCustomLensPositionSupported {
                    d.setFocusModeLocked(lensPosition: min(max(p, 0), 1), completionHandler: nil)
                } else if d.isFocusModeSupported(.continuousAutoFocus) {
                    d.focusMode = .continuousAutoFocus
                }
                d.unlockForConfiguration()
            } catch {}
        }
    }

    /// El cambio automático a la lente gran angular al enfocar muy cerca (macro) depende del modelo.
    var macroSupported: Bool {
        guard let d = device else { return false }
        return d.isVirtualDevice && d.primaryConstituentDeviceSwitchingBehavior != .unsupported
    }

    func setMacroAuto(_ on: Bool) {
        queue.async {
            guard let d = self.device, d.isVirtualDevice,
                  d.primaryConstituentDeviceSwitchingBehavior != .unsupported else { return }
            do {
                try d.lockForConfiguration()
                if on {
                    d.setPrimaryConstituentDeviceSwitchingBehavior(.auto, restrictedSwitchingBehaviorConditions: [])
                } else {
                    d.setPrimaryConstituentDeviceSwitchingBehavior(.restricted, restrictedSwitchingBehaviorConditions: [.videoZoomChanged])
                }
                d.unlockForConfiguration()
            } catch {}
        }
    }

    func readout() -> DeviceReadout? {
        guard let d = device else { return nil }
        var r = DeviceReadout()
        r.lens = d.localizedName
        r.iso = d.iso
        r.shutter = CMTimeGetSeconds(d.exposureDuration)
        r.aperture = d.lensAperture
        let fov = Double(d.activeFormat.videoFieldOfView) * .pi / 180
        if fov > 0.1 {
            let base = max(Double(d.virtualDeviceSwitchOverVideoZoomFactors.first?.doubleValue ?? 1), 1)
            let hasUltra = d.constituentDevices.contains { $0.deviceType == .builtInUltraWideCamera }
            r.focalEquivalent = 17.3 / tan(fov / 2) * Double(d.videoZoomFactor) / (hasUltra ? base : 1)
        }
        r.lensPosition = d.lensPosition
        let g = d.deviceWhiteBalanceGains
        let m = d.maxWhiteBalanceGain
        if g.redGain >= 1, g.greenGain >= 1, g.blueGain >= 1, g.redGain <= m, g.greenGain <= m, g.blueGain <= m {
            r.kelvin = d.temperatureAndTintValues(for: g).temperature
        }
        r.ev = d.exposureTargetBias
        r.minFocusMM = Int(d.minimumFocusDistance)
        let dims = CMVideoFormatDescriptionGetDimensions(d.activeFormat.formatDescription)
        r.resolution = "\(dims.width)×\(dims.height)"
        r.macroSupported = d.isVirtualDevice && d.primaryConstituentDeviceSwitchingBehavior != .unsupported
        return r
    }

    // MARK: - Captura

    private static func bayerRawFormat(_ output: AVCapturePhotoOutput) -> OSType? {
        output.availableRawPhotoPixelFormatTypes.first { !AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) }
    }

    /// `processZero`: sin procesado computacional de Apple. Si el modelo tiene RAW normal se revela
    /// el RAW directamente; si no, se pide la captura más directa posible.
    func capture(flash: AVCaptureDevice.FlashMode, raw: Bool, processZero: Bool = false, ratio: CGFloat,
                 look: DevelopParams? = nil,
                 completion: @escaping (Result<EditRecord?, Error>) -> Void) {
        queue.async {
            if let connection = self.photoOutput.connection(with: .video),
               connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }

            let settings: AVCapturePhotoSettings
            if processZero, let bayer = Self.bayerRawFormat(self.photoOutput) {
                settings = AVCapturePhotoSettings(rawPixelFormatType: bayer,
                                                  processedFormat: [AVVideoCodecKey: AVVideoCodecType.jpeg])
                settings.photoQualityPrioritization = .speed
            } else if raw, let rawType = Self.pickRawFormat(self.photoOutput) {
                settings = AVCapturePhotoSettings(rawPixelFormatType: rawType,
                                                  processedFormat: [AVVideoCodecKey: AVVideoCodecType.jpeg])
                if !AVCapturePhotoOutput.isAppleProRAWPixelFormat(rawType) {
                    settings.photoQualityPrioritization = .speed
                }
            } else {
                settings = AVCapturePhotoSettings()
                settings.photoQualityPrioritization = processZero ? .speed : .balanced
                if self.photoOutput.supportedFlashModes.contains(flash) {
                    settings.flashMode = flash
                }
            }

            let processor = CaptureProcessor { [weak self] processor in
                guard let self else { return }
                self.queue.async { self.inFlight.removeValue(forKey: settings.uniqueID) }
                Task.detached {
                    await Self.finish(processor, ratio: ratio, processZero: processZero, look: look, completion: completion)
                }
            }
            self.inFlight[settings.uniqueID] = processor
            self.photoOutput.capturePhoto(with: settings, delegate: processor)
        }
    }

    private static func pickRawFormat(_ output: AVCapturePhotoOutput) -> OSType? {
        let types = output.availableRawPhotoPixelFormatTypes
        if let pro = types.first(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) }) { return pro }
        return types.first
    }

    private static func finish(_ processor: CaptureProcessor, ratio: CGFloat, processZero: Bool, look: DevelopParams?,
                               completion: @escaping (Result<EditRecord?, Error>) -> Void) async {
        if processor.error != nil && processor.processed == nil && processor.raw == nil {
            await MainActor.run { completion(.failure(CameraError.captureFailed)) }
            return
        }
        var processed = processor.processed
        // Process Zero: el JPEG sale directo del RAW, sin el procesado de Apple.
        if processZero, let raw = processor.raw, let developed = DevelopEngine.decodeRAW(raw, fileExtension: "dng") {
            processed = developed
        }
        if let data = processed, let cropped = ImageCropper.crop(data, toRatio: ratio) {
            processed = cropped
        }
        do {
            try await PhotoSaver.save(processed: processed, raw: processor.raw)
            let record = processed.flatMap { EditStore.create(original: $0, raw: processor.raw, params: look ?? DevelopParams()) }
            await MainActor.run { completion(.success(record)) }
        } catch {
            await MainActor.run { completion(.failure(error)) }
        }
    }
}

/// Delegado de una captura: junta la foto procesada y el RAW.
final class CaptureProcessor: NSObject, AVCapturePhotoCaptureDelegate {
    var processed: Data?
    var raw: Data?
    var error: Error?
    private let onFinish: (CaptureProcessor) -> Void

    init(onFinish: @escaping (CaptureProcessor) -> Void) {
        self.onFinish = onFinish
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error {
            self.error = error
            return
        }
        guard let data = photo.fileDataRepresentation() else { return }
        if photo.isRawPhoto { raw = data } else { processed = data }
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
                     error: Error?) {
        if let error, self.error == nil { self.error = error }
        onFinish(self)
    }
}
