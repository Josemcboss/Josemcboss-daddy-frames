import AVFoundation
import UIKit

/// Delegado de grabación: avisa cuando el archivo está cerrado.
final class RecordingDelegate: NSObject, AVCaptureFileOutputRecordingDelegate {
    private let onFinish: (URL, Error?) -> Void
    init(onFinish: @escaping (URL, Error?) -> Void) { self.onFinish = onFinish }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
                    from connections: [AVCaptureConnection], error: Error?) {
        onFinish(outputFileURL, error)
    }
}

extension CameraService {
    // MARK: - Modo video

    /// Activa o desactiva el modo video. El resultado dice qué admite el iPhone (resoluciones, fps, códecs, micrófonos).
    func setVideoMode(_ on: Bool, settings: VideoSettings, completion: @escaping (VideoCaps) -> Void) {
        queue.async {
            guard self.device != nil else { return }
            self.session.beginConfiguration()
            if on {
                self.session.automaticallyConfiguresApplicationAudioSession = false
                Self.configureAudioSession()
                if self.session.outputs.contains(self.photoOutput) { self.session.removeOutput(self.photoOutput) }
                self.session.sessionPreset = .inputPriority
                if self.audioInput == nil, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
                   let mic = AVCaptureDevice.default(for: .audio),
                   let ai = try? AVCaptureDeviceInput(device: mic), self.session.canAddInput(ai) {
                    self.session.addInput(ai)
                    self.audioInput = ai
                }
                if !self.session.outputs.contains(self.movieOutput), self.session.canAddOutput(self.movieOutput) {
                    self.session.addOutput(self.movieOutput)
                }
            } else {
                if self.session.outputs.contains(self.movieOutput) { self.session.removeOutput(self.movieOutput) }
                if let a = self.audioInput { self.session.removeInput(a); self.audioInput = nil }
                self.session.automaticallyConfiguresApplicationAudioSession = true
            }
            self.session.commitConfiguration()
            if on {
                self.applyFormat(settings)
                self.applyRotation(landscape: settings.landscape)
                DispatchQueue.main.async { completion(self.videoCaps()) }
            } else {
                self.applyRotation(landscape: false)
                DispatchQueue.main.async { completion(VideoCaps()) }
            }
        }
    }

    /// Vuelve a aplicar resolución, fps y orientación (al cambiar un ajuste de video).
    func updateVideo(_ settings: VideoSettings, completion: @escaping (VideoCaps) -> Void) {
        queue.async {
            self.applyFormat(settings)
            self.applyRotation(landscape: settings.landscape)
            DispatchQueue.main.async { completion(self.videoCaps()) }
        }
    }

    private static func configureAudioSession() {
        let a = AVAudioSession.sharedInstance()
        try? a.setCategory(.playAndRecord, mode: .videoRecording, options: [.allowBluetooth, .defaultToSpeaker])
        try? a.setActive(true)
    }

    private func pickFormat(_ d: AVCaptureDevice, _ s: VideoSettings) -> AVCaptureDevice.Format? {
        let fps = Double(s.fps)
        let matches = d.formats.filter { f in
            let dims = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            guard Int(dims.width) == s.width, Int(dims.height) == s.height else { return false }
            return f.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= fps && fps <= $0.maxFrameRate }
        }
        // Prefiere el formato con más alcance de zoom y sin HDR forzado.
        return matches.max { a, b in
            if a.isVideoHDRSupported != b.isVideoHDRSupported { return a.isVideoHDRSupported && !b.isVideoHDRSupported }
            return a.videoMaxZoomFactor < b.videoMaxZoomFactor
        }
    }

    /// Resolución más cercana que sí existe, para no dejar el visor sin formato.
    private func applyFormat(_ s: VideoSettings) {
        guard let d = self.device else { return }
        var settings = s
        var format = pickFormat(d, settings)
        if format == nil {
            for fps in [30, 24, 25, 60] where fps != settings.fps {
                settings.fps = fps
                if let f = pickFormat(d, settings) { format = f; break }
            }
        }
        guard let f = format else { return }
        do {
            try d.lockForConfiguration()
            d.activeFormat = f
            let frame = CMTime(value: 1, timescale: CMTimeScale(settings.fps))
            d.activeVideoMinFrameDuration = frame
            d.activeVideoMaxFrameDuration = frame
            let base = Self.capabilities(for: d, output: self.photoOutput).baseFactor
            d.videoZoomFactor = min(max(base, d.minAvailableVideoZoomFactor), d.maxAvailableVideoZoomFactor)
            d.unlockForConfiguration()
        } catch {}
        if self.manualExposure { self.manualExposure = false }
        if let c = self.movieOutput.connection(with: .video), c.isVideoStabilizationSupported {
            c.preferredVideoStabilizationMode = .auto
        }
    }

    /// 16:9 horizontal con el teléfono en vertical: el visor y el archivo giran juntos.
    func applyRotation(landscape: Bool) {
        let angle: CGFloat = landscape ? 0 : 90
        for c in [videoOutput.connection(with: .video), movieOutput.connection(with: .video)] {
            if let c, c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
        }
        DispatchQueue.main.async {
            if let c = self.previewLayer?.connection, c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
        }
    }

    func videoCaps() -> VideoCaps {
        var caps = VideoCaps()
        guard let d = device else { return caps }
        var byHeight: [Int: [Int]] = [:]
        for h in VideoSettings.heights {
            let w = h == 2160 ? 3840 : 1920
            var ok: [Int] = []
            for fps in VideoSettings.fpsOptions {
                let hit = d.formats.contains { f in
                    let dims = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
                    return Int(dims.width) == w && Int(dims.height) == h &&
                        f.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= Double(fps) && Double(fps) <= $0.maxFrameRate }
                }
                if hit { ok.append(fps) }
            }
            if !ok.isEmpty { byHeight[h] = ok }
        }
        if !byHeight.isEmpty { caps.fpsByHeight = byHeight }
        let available = movieOutput.availableVideoCodecTypes
        var codecs = VideoCodec.allCases.filter { available.contains($0.avCodec) }
        if codecs.isEmpty { codecs = [.h264] }
        caps.codecs = codecs
        caps.hasAudio = audioInput != nil
        let f = d.activeFormat
        caps.minISO = f.minISO
        caps.maxISO = f.maxISO
        let a = AVAudioSession.sharedInstance()
        caps.mics = (a.availableInputs ?? []).map { MicOption(id: $0.uid, name: $0.portName) }
        caps.selectedMic = a.preferredInput?.uid ?? a.currentRoute.inputs.first?.uid
        return caps
    }

    func selectMic(_ uid: String) {
        queue.async {
            let a = AVAudioSession.sharedInstance()
            if let port = a.availableInputs?.first(where: { $0.uid == uid }) { try? a.setPreferredInput(port) }
        }
    }

    // MARK: - Grabación

    var isRecording: Bool { movieOutput.isRecording }
    var recordedSeconds: Double { movieOutput.isRecording ? CMTimeGetSeconds(movieOutput.recordedDuration) : 0 }

    /// Nivel de audio 0...1 (promedio de los canales del micrófono).
    var audioLevel: Float {
        guard let c = movieOutput.connection(with: .audio), !c.audioChannels.isEmpty else { return 0 }
        let db = c.audioChannels.map(\.averagePowerLevel).reduce(0, +) / Float(c.audioChannels.count)
        guard db.isFinite else { return 0 }
        return min(max((db + 60) / 60, 0), 1)
    }

    func startRecording(_ s: VideoSettings, onFinish: @escaping (URL, Error?) -> Void) {
        queue.async {
            guard self.session.outputs.contains(self.movieOutput), !self.movieOutput.isRecording else { return }
            if let c = self.movieOutput.connection(with: .video) {
                if self.movieOutput.availableVideoCodecTypes.contains(s.codec.avCodec) {
                    self.movieOutput.setOutputSettings([AVVideoCodecKey: s.codec.avCodec], for: c)
                }
            }
            if let a = self.movieOutput.connection(with: .audio) {
                let audio: [String: Any]
                if s.pcmAudio {
                    audio = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2,
                             AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
                             AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]
                } else {
                    audio = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000,
                             AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000]
                }
                self.movieOutput.setOutputSettings(audio, for: a)
            }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("rec-\(UUID().uuidString).mov")
            let delegate = RecordingDelegate { [weak self] url, error in
                self?.recordingDelegate = nil
                onFinish(url, error)
            }
            self.recordingDelegate = delegate
            self.movieOutput.startRecording(to: url, recordingDelegate: delegate)
        }
    }

    func stopRecording() {
        queue.async { if self.movieOutput.isRecording { self.movieOutput.stopRecording() } }
    }

    // MARK: - Obturador por ángulo

    /// Pone la exposición manual con el ángulo de obturador (ángulo/360 × 1/fps).
    func setShutterAngle(_ s: VideoSettings, iso: Float) {
        setManual(duration: s.shutterSeconds, iso: iso)
    }
}
