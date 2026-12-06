import Vision
import CoreImage
import QuartzCore

/// Busca y sigue al sujeto en los fotogramas del visor (Vision). Corre fuera del hilo principal.
final class FindEngine: @unchecked Sendable {
    struct Output {
        var subject: CGRect?          // en el fotograma completo, origen arriba a la izquierda
        var horizon: Double?          // radianes (0 = horizonte recto)
        var tracking: Bool
    }

    /// Se llama en el hilo principal, como mucho ~10 veces por segundo.
    var onOutput: ((Output) -> Void)?

    private let lock = NSLock()
    private var enabled = false
    private var wantsHorizon = false
    private var manualSeed: CGRect?          // sujeto elegido por el usuario (arriba-izquierda)
    private var pendingLock: CGRect?
    private var releaseManual = false
    private var resetRequested = false

    private var sequence = VNSequenceRequestHandler()
    private var tracked: VNDetectedObjectObservation?
    private var lastTrack = 0.0
    private var lastDetect = 0.0
    private var lastHorizon = 0.0
    private var lastEmit = 0.0
    private var smoothed: CGRect?
    private var horizon: Double?
    private var manualActive = false

    func configure(enabled: Bool, horizon: Bool) {
        lock.lock()
        self.enabled = enabled; wantsHorizon = horizon
        if !enabled { resetRequested = true }
        lock.unlock()
    }

    /// El usuario eligió qué seguir: se arranca el seguimiento desde ese recuadro.
    func lockSubject(_ rect: CGRect) {
        lock.lock(); pendingLock = rect; lock.unlock()
    }

    /// Vuelve a elegir el sujeto de forma automática.
    func releaseSubject() {
        lock.lock(); releaseManual = true; lock.unlock()
    }


    func handle(_ pb: CVPixelBuffer) {
        lock.lock()
        let on = enabled, wantHorizon = wantsHorizon
        let lockRect = pendingLock, release = releaseManual
        let reset = resetRequested
        pendingLock = nil; releaseManual = false; resetRequested = false
        lock.unlock()
        if reset {
            tracked = nil; smoothed = nil; manualActive = false; horizon = nil
            sequence = VNSequenceRequestHandler()
        }
        guard on else { return }

        let now = CACurrentMediaTime()
        if release { manualActive = false; tracked = nil }
        if let r = lockRect {
            manualActive = true
            sequence = VNSequenceRequestHandler()
            tracked = VNDetectedObjectObservation(boundingBox: Self.toVision(r))
            smoothed = r
        }

        // 1) Seguimiento (rápido)
        if let obs = tracked, now - lastTrack > 0.06 {
            lastTrack = now
            let req = VNTrackObjectRequest(detectedObjectObservation: obs)
            req.trackingLevel = .fast
            if (try? sequence.perform([req], on: pb, orientation: .up)) != nil,
               let result = req.results?.first as? VNDetectedObjectObservation, result.confidence > 0.3 {
                tracked = result
                smoothed = Self.smooth(smoothed, SubjectBox.flip(result.boundingBox))
            } else {
                tracked = nil
                if manualActive { manualActive = false }
            }
        }

        // 2) Detección automática: al empezar, al perder el sujeto y cada 3 s para corregir deriva.
        if !manualActive, tracked == nil || now - lastDetect > 3 {
            lastDetect = now
            if let found = detect(pb) {
                tracked = VNDetectedObjectObservation(boundingBox: Self.toVision(found))
                sequence = VNSequenceRequestHandler()
                smoothed = found
            } else if tracked == nil {
                smoothed = nil
            }
        }

        // 3) Horizonte
        if wantHorizon, now - lastHorizon > 0.8 {
            lastHorizon = now
            let req = VNDetectHorizonRequest()
            if (try? VNImageRequestHandler(cvPixelBuffer: pb, orientation: .up, options: [:]).perform([req])) != nil,
               let h = req.results?.first {
                horizon = Double(h.angle)
            }
        } else if !wantHorizon {
            horizon = nil
        }

        guard now - lastEmit > 0.1 else { return }
        lastEmit = now
        let out = Output(subject: smoothed, horizon: horizon, tracking: tracked != nil)
        DispatchQueue.main.async { [weak self] in self?.onOutput?(out) }
    }

    /// Caras primero (con cabeza y hombros); si no hay, el objeto más llamativo.
    private func detect(_ pb: CVPixelBuffer) -> CGRect? {
        let faces = VNDetectFaceRectanglesRequest()
        let sal = VNGenerateAttentionBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: pb, orientation: .up, options: [:])
        try? handler.perform([faces])
        if let face = (faces.results ?? []).max(by: { $0.boundingBox.width < $1.boundingBox.width }) {
            return SubjectBox.fromFace(SubjectBox.flip(face.boundingBox))
        }
        try? handler.perform([sal])
        if let obj = sal.results?.first?.salientObjects?.max(by: { $0.confidence < $1.confidence }) {
            return SubjectBox.clamp(SubjectBox.flip(obj.boundingBox))
        }
        return nil
    }

    private static func toVision(_ r: CGRect) -> CGRect { SubjectBox.flip(r) }

    private static func smooth(_ old: CGRect?, _ new: CGRect) -> CGRect {
        guard let o = old else { return new }
        let k: CGFloat = 0.55
        return CGRect(x: o.minX + (new.minX - o.minX) * k, y: o.minY + (new.minY - o.minY) * k,
                      width: o.width + (new.width - o.width) * k, height: o.height + (new.height - o.height) * k)
    }
}
