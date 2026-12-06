import SwiftUI
import UIKit

/// Estado de "Find the Shot" para la interfaz. Todo en coordenadas del visor (0...1, arriba-izquierda).
@MainActor
final class FindModel: ObservableObject {
    let engine = FindEngine()

    @Published var mode: FindMode = .off { didSet { modeChanged() } }
    @Published var target = CGRect(x: 0.3, y: 0.2, width: 0.4, height: 0.5)
    @Published var subject: CGRect?
    @Published var guidance: Guidance = .searching
    @Published var aligned = false
    @Published var horizonHint: Double?
    /// En modo Auto, el usuario movió el marco sugerido: ya no se recalcula solo.
    @Published var targetPinned = false

    private var frameAspect: CGFloat = 0.75
    private var viewRatio: CGFloat = 0.75
    private var choice: AutoTarget.Choice?
    private var frameSubject: CGRect?
    private let haptic = UIImpactFeedbackGenerator(style: .medium)
    private static let yoursKey = "findYourFrame"

    init() {
        if let a = UserDefaults.standard.array(forKey: Self.yoursKey) as? [Double], a.count == 4 {
            target = SubjectBox.clamp(CGRect(x: a[0], y: a[1], width: a[2], height: a[3]), minSize: 0.12)
        }
        engine.onOutput = { [weak self] out in
            Task { @MainActor in self?.ingest(out) }
        }
    }

    var isOn: Bool { mode != .off }

    /// El visor cambió de proporción (foto 3:4, 4:5, video 16:9...).
    func update(frameAspect f: CGFloat, viewRatio r: CGFloat) {
        frameAspect = f
        viewRatio = r
        if let fs = frameSubject { subject = FrameMap.rectToView(fs, frame: f, view: r) }
    }

    private func modeChanged() {
        engine.configure(enabled: isOn, horizon: mode == .auto)
        subject = nil; frameSubject = nil; aligned = false; horizonHint = nil
        guidance = .searching
        choice = nil
        targetPinned = false
        if mode == .yours { loadYours() }
    }

    private func loadYours() {
        if let a = UserDefaults.standard.array(forKey: Self.yoursKey) as? [Double], a.count == 4 {
            target = SubjectBox.clamp(CGRect(x: a[0], y: a[1], width: a[2], height: a[3]), minSize: 0.12)
        } else {
            target = CGRect(x: 0.3, y: 0.2, width: 0.4, height: 0.5)
        }
    }

    // MARK: - Datos del motor

    private func ingest(_ out: FindEngine.Output) {
        guard isOn else { return }
        if let h = out.horizon, abs(h) > 0.035 { horizonHint = h } else { horizonHint = nil }
        guard let fs = out.subject else {
            frameSubject = nil; subject = nil
            setGuidance(.searching)
            return
        }
        frameSubject = fs
        let viewSubject = FrameMap.rectToView(fs, frame: frameAspect, view: viewRatio)
        subject = viewSubject

        if mode == .auto, !targetPinned {
            let s = AutoTarget.suggest(subject: viewSubject, previous: choice)
            choice = s.choice
            target = s.rect
        }
        let slack: CGFloat = aligned ? 1.5 : 1
        setGuidance(Guidance.compute(subject: viewSubject, target: target, slack: slack))
    }

    private func setGuidance(_ g: Guidance) {
        guidance = g
        let nowAligned = g == .aligned
        if nowAligned && !aligned { haptic.impactOccurred() }
        aligned = nowAligned
    }

    // MARK: - Acciones del usuario

    /// El usuario movió o cambió el tamaño del marco objetivo.
    func setTarget(_ r: CGRect) {
        target = SubjectBox.clamp(r, minSize: 0.12)
        if mode == .auto { targetPinned = true }
        if mode == .yours {
            UserDefaults.standard.set([target.minX, target.minY, target.width, target.height].map { Double($0) }, forKey: Self.yoursKey)
        }
        if let s = subject { setGuidance(Guidance.compute(subject: s, target: target)) }
    }

    /// El usuario movió o cambió el tamaño del recuadro del sujeto: se sigue lo que quede dentro.
    func setSubject(_ r: CGRect, commit: Bool) {
        let v = SubjectBox.clamp(r)
        subject = v
        let f = SubjectBox.clamp(FrameMap.rectToFrame(v, frame: frameAspect, view: viewRatio))
        frameSubject = f
        if commit { engine.lockSubject(f) }
        setGuidance(Guidance.compute(subject: v, target: target))
    }

    func resuggest() {
        targetPinned = false
        engine.releaseSubject()
    }
}
