import SwiftUI

/// Capa sobre la foto para dibujar máscaras (pincel, lineal, radial) y zonas de retoque.
struct SmartOverlay: View {
    @ObservedObject var session: DevelopSession
    let tab: DevTab
    let rect: CGRect

    @State private var live: [CGPoint] = []
    @State private var handle: Int?

    private enum Mode { case none, paint, linear, radial }

    private var mode: Mode {
        if tab == .retouch { return .paint }
        guard tab == .masks, let m = session.selectedMask else { return .none }
        switch m.kind {
        case .brush: return .paint
        case .linear: return .linear
        case .radial: return .radial
        default: return .none
        }
    }

    var body: some View {
        ZStack {
            if tab == .masks, session.showMaskOverlay, let ov = session.maskOverlay {
                Image(uiImage: ov).resizable()
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                    .allowsHitTesting(false)
            }
            if tab == .masks, let m = session.selectedMask { handles(m).allowsHitTesting(false) }
            if mode == .paint, !live.isEmpty { livePath.allowsHitTesting(false) }
            if mode != .none {
                Color.clear.contentShape(Rectangle()).gesture(drag)
            }
        }
    }

    // MARK: Coordenadas

    private func screen(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: rect.minX + CGFloat(x) * rect.width, y: rect.minY + CGFloat(y) * rect.height)
    }

    private func norm(_ p: CGPoint) -> CGPoint {
        guard rect.width > 0, rect.height > 0 else { return .zero }
        return CGPoint(x: min(max((p.x - rect.minX) / rect.width, 0), 1),
                       y: min(max((p.y - rect.minY) / rect.height, 0), 1))
    }

    // MARK: Gesto

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                let n = norm(v.location)
                switch mode {
                case .paint: live.append(n)
                case .linear, .radial: moveHandle(at: v.startLocation, to: n)
                case .none: break
                }
            }
            .onEnded { _ in
                if mode == .paint {
                    if tab == .retouch { session.addRetouch(live) } else { session.commitBrush(live) }
                }
                live = []
                handle = nil
            }
    }

    private func moveHandle(at start: CGPoint, to n: CGPoint) {
        guard let m = session.selectedMask, m.geo.count >= 4 else { return }
        if handle == nil {
            var pts: [CGPoint]
            if m.kind == .linear {
                pts = [screen(m.geo[0], m.geo[1]), screen(m.geo[2], m.geo[3])]
            } else {
                pts = [screen(m.geo[0], m.geo[1]), screen(m.geo[0] + m.geo[2], m.geo[1] + m.geo[3])]
            }
            let d0 = hypot(pts[0].x - start.x, pts[0].y - start.y)
            let d1 = hypot(pts[1].x - start.x, pts[1].y - start.y)
            handle = d0 <= d1 ? 0 : 1
        }
        let h = handle ?? 0
        session.updateMask(m.id) { mask in
            if mask.kind == .linear {
                if h == 0 { mask.geo[0] = Double(n.x); mask.geo[1] = Double(n.y) }
                else { mask.geo[2] = Double(n.x); mask.geo[3] = Double(n.y) }
            } else if mask.geo.count >= 5 {
                if h == 0 { mask.geo[0] = Double(n.x); mask.geo[1] = Double(n.y) }
                else {
                    mask.geo[2] = max(abs(Double(n.x) - mask.geo[0]), 0.02)
                    mask.geo[3] = max(abs(Double(n.y) - mask.geo[1]), 0.02)
                }
            }
        }
    }

    // MARK: Dibujo

    private var livePath: some View {
        let color: Color = tab == .retouch ? .cyan : Theme.amber
        let width = CGFloat(session.brushSize) * 2 * min(rect.width, rect.height)
        return Path { p in
            guard let first = live.first else { return }
            p.move(to: screen(Double(first.x), Double(first.y)))
            for pt in live.dropFirst() { p.addLine(to: screen(Double(pt.x), Double(pt.y))) }
            if live.count == 1 { p.addLine(to: screen(Double(first.x) + 0.0001, Double(first.y))) }
        }
        .stroke(color.opacity(0.55), style: StrokeStyle(lineWidth: max(width, 2), lineCap: .round, lineJoin: .round))
    }

    @ViewBuilder private func handles(_ m: LocalMask) -> some View {
        if m.kind == .linear, m.geo.count >= 4 {
            let a = screen(m.geo[0], m.geo[1]), b = screen(m.geo[2], m.geo[3])
            Path { p in p.move(to: a); p.addLine(to: b) }
                .stroke(Theme.amber, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            dot(a, filled: true)
            dot(b, filled: false)
        } else if m.kind == .radial, m.geo.count >= 5 {
            let c = screen(m.geo[0], m.geo[1])
            Ellipse()
                .stroke(Theme.amber, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .frame(width: CGFloat(m.geo[2]) * 2 * rect.width, height: CGFloat(m.geo[3]) * 2 * rect.height)
                .rotationEffect(.radians(-m.geo[4]))
                .position(c)
            dot(c, filled: true)
            dot(screen(m.geo[0] + m.geo[2], m.geo[1] + m.geo[3]), filled: false)
        }
    }

    private func dot(_ p: CGPoint, filled: Bool) -> some View {
        Circle()
            .fill(filled ? Theme.amber : Color.black.opacity(0.4))
            .overlay(Circle().stroke(Theme.amber, lineWidth: 2))
            .frame(width: 22, height: 22)
            .position(p)
    }
}
