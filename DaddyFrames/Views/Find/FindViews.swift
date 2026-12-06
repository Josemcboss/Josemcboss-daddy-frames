import SwiftUI

/// Marco movible y con una esquina para cambiar el tamaño. Trabaja en coordenadas 0...1 del visor.
struct AdjustableFrame: View {
    let rect: CGRect
    let size: CGSize
    let color: Color
    var dashed = false
    var glow = false
    var corners = true
    let onChange: (CGRect, Bool) -> Void      // (nuevo rectángulo, ¿terminó el gesto?)

    @State private var base: CGRect?

    var body: some View {
        let px = CGRect(x: rect.minX * size.width, y: rect.minY * size.height,
                        width: rect.width * size.width, height: rect.height * size.height)
        ZStack {
            Rectangle()
                .stroke(color, style: StrokeStyle(lineWidth: dashed ? 1.2 : 1.6, dash: dashed ? [6, 4] : []))
                .shadow(color: glow ? color.opacity(0.9) : .clear, radius: glow ? 8 : 0)
                .frame(width: px.width, height: px.height)
            if corners { CornerMarks(color: color).frame(width: px.width, height: px.height) }
            Rectangle().fill(Color.white.opacity(0.001)).frame(width: px.width, height: px.height)
                .gesture(DragGesture(minimumDistance: 2)
                    .onChanged { v in
                        let b = base ?? rect
                        base = b
                        onChange(moved(b, v.translation), false)
                    }
                    .onEnded { v in
                        let b = base ?? rect
                        onChange(moved(b, v.translation), true)
                        base = nil
                    })
        }
        .frame(width: px.width, height: px.height)
        .position(x: px.midX, y: px.midY)
        .overlay(alignment: .topLeading) { handle(px) }
    }

    private func moved(_ b: CGRect, _ t: CGSize) -> CGRect {
        var r = b.offsetBy(dx: t.width / max(size.width, 1), dy: t.height / max(size.height, 1))
        r.origin.x = min(max(r.minX, 0), 1 - r.width)
        r.origin.y = min(max(r.minY, 0), 1 - r.height)
        return r
    }

    private func handle(_ px: CGRect) -> some View {
        Circle()
            .fill(color)
            .frame(width: 18, height: 18)
            .overlay(Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 8, weight: .bold)).foregroundStyle(Color.black))
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .position(x: px.maxX, y: px.maxY)
            .gesture(DragGesture(minimumDistance: 1)
                .onChanged { v in
                    let b = base ?? rect
                    base = b
                    onChange(resized(b, v.translation), false)
                }
                .onEnded { v in
                    let b = base ?? rect
                    onChange(resized(b, v.translation), true)
                    base = nil
                })
    }

    private func resized(_ b: CGRect, _ t: CGSize) -> CGRect {
        var r = b
        r.size.width = min(max(b.width + t.width / max(size.width, 1), 0.1), 1 - b.minX)
        r.size.height = min(max(b.height + t.height / max(size.height, 1), 0.1), 1 - b.minY)
        return r
    }
}

struct CornerMarks: View {
    let color: Color
    var body: some View {
        GeometryReader { g in
            let l: CGFloat = min(18, min(g.size.width, g.size.height) / 3)
            Path { p in
                for (x, y, dx, dy) in [(0.0, 0.0, 1.0, 1.0), (g.size.width, 0.0, -1.0, 1.0),
                                       (0.0, g.size.height, 1.0, -1.0), (g.size.width, g.size.height, -1.0, -1.0)] {
                    p.move(to: CGPoint(x: x + dx * l, y: y)); p.addLine(to: CGPoint(x: x, y: y))
                    p.addLine(to: CGPoint(x: x, y: y + dy * l))
                }
            }
            .stroke(color, lineWidth: 3)
        }
    }
}

/// Marco ideal (verde cuando el sujeto encaja), recuadro del sujeto y flechas de ayuda.
struct FindOverlay: View {
    @ObservedObject var find: FindModel

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if find.isOn {
                    AdjustableFrame(rect: find.target, size: geo.size,
                                    color: find.aligned ? Color.green : Theme.amber,
                                    glow: find.aligned) { r, _ in find.setTarget(r) }
                    if let s = find.subject {
                        AdjustableFrame(rect: s, size: geo.size, color: Color.white.opacity(0.85), dashed: true, corners: false) { r, done in
                            find.setSubject(r, commit: done)
                        }
                    }
                    VStack {
                        GuidanceChip(find: find)
                        Spacer()
                    }
                    .padding(.top, 44)
                    .allowsHitTesting(find.mode == .auto && find.targetPinned)
                }
            }
        }
    }
}

struct GuidanceChip: View {
    @ObservedObject var find: FindModel

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: find.guidance.symbol)
                Text(L(find.guidance.key))
            }
            .font(.system(size: 13, weight: .bold, design: .monospaced))
            .foregroundStyle(find.aligned ? Color.black : Color.white)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(find.aligned ? Color.green : Color.black.opacity(0.7), in: Capsule())
            if let h = find.horizonHint {
                Text(String(format: L("find.horizon"), abs(h) * 180 / .pi))
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.amber)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(.black.opacity(0.6), in: Capsule())
            }
            if find.mode == .auto && find.targetPinned {
                Button { find.resuggest() } label: {
                    Label(L("find.resuggest"), systemImage: "arrow.triangle.2.circlepath")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.black).padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Theme.amber, in: Capsule())
                }
            }
        }
        .allowsHitTesting(find.mode == .auto && find.targetPinned)
    }
}

/// Aro del obturador: se ilumina en verde cuando el sujeto está en su marco.
struct ShutterRing: View {
    @ObservedObject var find: FindModel

    var body: some View {
        Circle()
            .stroke(find.aligned ? Color.green : Color.white, lineWidth: find.aligned ? 5 : 3)
            .frame(width: 74, height: 74)
            .shadow(color: find.aligned ? Color.green.opacity(0.9) : .clear, radius: find.aligned ? 10 : 0)
            .animation(.easeInOut(duration: 0.15), value: find.aligned)
    }
}

/// Elige el modo: apagado, Auto Frame o Your Frame.
struct FindChip: View {
    @ObservedObject var find: FindModel

    var body: some View {
        Menu {
            Button { find.mode = .off } label: { Label(L("find.off"), systemImage: find.mode == .off ? "checkmark" : "viewfinder.slash") }
            Button { find.mode = .auto } label: { Label(L("find.auto"), systemImage: find.mode == .auto ? "checkmark" : "sparkles.rectangle.stack") }
            Button { find.mode = .yours } label: { Label(L("find.yours"), systemImage: find.mode == .yours ? "checkmark" : "rectangle.dashed") }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "viewfinder").font(.system(size: 10))
                Text(find.mode == .off ? L("tools.find") : (find.mode == .auto ? L("find.auto") : L("find.yours")))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
            }
            .foregroundStyle(find.isOn ? Color.black : Color.white)
            .padding(.horizontal, 9).frame(height: 28)
            .background(find.isOn ? Theme.amber : Theme.panel, in: Capsule())
        }
        .helpBadge("find")
    }
}
