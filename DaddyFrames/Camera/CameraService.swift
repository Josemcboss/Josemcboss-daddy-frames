import AVFoundation
import UIKit

/// Envuelve AVCaptureSession. Toda la configuración corre en `queue`.
final class CameraService: NSObject {
    let session = AVCaptureSession()
    weak var previewLayer: AVCaptureVideoPreviewLayer?

    private let queue = DispatchQueue(label: "com.josemcboss.daddyframes.camera")
    private let photoOutput = AVCapturePhotoOutput()
    private var device: AVCaptureDevice?
    private var input: AVCaptureDeviceInput?
    private var manualExposure = false
    private var inFlight: [Int64: CaptureProcessor] = [:]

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
            self.session.commitConfiguration()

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

    private static func capabilities(for dev: AVCaptureDevice, output: AVCapturePhotoOutput) -> CameraCapabilities {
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

    // MARK: - Captura

    func capture(flash: AVCaptureDevice.FlashMode, raw: Bool, ratio: CGFloat,
                 completion: @escaping (Result<EditRecord?, Error>) -> Void) {
        queue.async {
            if let connection = self.photoOutput.connection(with: .video),
               connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }

            let settings: AVCapturePhotoSettings
            if raw, let rawType = Self.pickRawFormat(self.photoOutput) {
                settings = AVCapturePhotoSettings(rawPixelFormatType: rawType,
                                                  processedFormat: [AVVideoCodecKey: AVVideoCodecType.jpeg])
                if !AVCapturePhotoOutput.isAppleProRAWPixelFormat(rawType) {
                    settings.photoQualityPrioritization = .speed
                }
            } else {
                settings = AVCapturePhotoSettings()
                settings.photoQualityPrioritization = .balanced
                if self.photoOutput.supportedFlashModes.contains(flash) {
                    settings.flashMode = flash
                }
            }

            let processor = CaptureProcessor { [weak self] processor in
                guard let self else { return }
                self.queue.async { self.inFlight.removeValue(forKey: settings.uniqueID) }
                Task.detached {
                    await Self.finish(processor, ratio: ratio, completion: completion)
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

    private static func finish(_ processor: CaptureProcessor, ratio: CGFloat,
                               completion: @escaping (Result<EditRecord?, Error>) -> Void) async {
        if processor.error != nil && processor.processed == nil && processor.raw == nil {
            await MainActor.run { completion(.failure(CameraError.captureFailed)) }
            return
        }
        var processed = processor.processed
        if let data = processed, let cropped = ImageCropper.crop(data, toRatio: ratio) {
            processed = cropped
        }
        do {
            try await PhotoSaver.save(processed: processed, raw: processor.raw)
            let record = processed.flatMap { EditStore.create(original: $0, raw: processor.raw) }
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
