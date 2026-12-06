import SwiftUI

struct CurveEditor: View {
    @Binding var points: [CurvePoint]
    var color: Color
    @State private var active: Int?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                Rectangle().fill(Theme.panel)
                Path { path in
                    for i in 1..<4 {
                        let f = CGFloat(i) / 4
                        path.move(to: CGPoint(x: f * w, y: 0)); path.addLine(to: CGPoint(x: f * w, y: h))
                        path.move(to: CGPoint(x: 0, y: f * h)); path.addLine(to: CGPoint(x: w, y: f * h))
                    }
                }
                .stroke(Color.white.opacity(0.08), lineWidth: 1)

                Path { path in
                    let t = CurveMath.table(points)
                    for k in 0..<256 {
                        let pt = CGPoint(x: CGFloat(k) / 255 * w, y: (1 - CGFloat(t[k])) * h)
                        if k == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                    }
                }
                .stroke(color, lineWidth: 2)

                ForEach(points.indices, id: \.self) { i in
                    Circle()
                        .strokeBorder(color, lineWidth: 2)
                        .background(Circle().fill(active == i ? color : Theme.background))
                        .frame(width: 14, height: 14)
                        .position(x: CGFloat(points[i].x) * w, y: (1 - CGFloat(points[i].y)) * h)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if active == nil { active = pick(at: v.startLocation, w: w, h: h) }
                        if let a = active { move(a, to: v.location, w: w, h: h) }
                    }
                    .onEnded { v in
                        if let a = active, a > 0, a < points.count - 1 {
                            let outside = v.location.x < -20 || v.location.x > w + 20 || v.location.y < -20 || v.location.y > h + 20
                            if outside { points.remove(at: a) }
                        }
                        active = nil
                    }
            )
        }
    }

    private func pick(at loc: CGPoint, w: CGFloat, h: CGFloat) -> Int {
        var best = -1
        var bestDist = CGFloat.greatestFiniteMagnitude
        for (i, p) in points.enumerated() {
            let d = hypot(CGFloat(p.x) * w - loc.x, (1 - CGFloat(p.y)) * h - loc.y)
            if d < bestDist { bestDist = d; best = i }
        }
        if best >= 0 && bestDist < 28 { return best }
        let nx = min(max(Double(loc.x / w), 0.02), 0.98)
        let ny = min(max(Double(1 - loc.y / h), 0), 1)
        var pts = points
        let at = (pts.firstIndex { $0.x > nx }) ?? pts.count
        let insertAt = min(max(at, 1), max(pts.count - 1, 1))
        pts.insert(CurvePoint(x: nx, y: ny), at: insertAt)
        points = pts
        return insertAt
    }

    private func move(_ i: Int, to loc: CGPoint, w: CGFloat, h: CGFloat) {
        guard i < points.count else { return }
        var pts = points
        let y = min(max(Double(1 - loc.y / h), 0), 1)
        if i == 0 || i == pts.count - 1 {
            pts[i].y = y
        } else {
            let lo = pts[i - 1].x + 0.02
            let hi = pts[i + 1].x - 0.02
            pts[i].x = min(max(Double(loc.x / w), lo), max(lo, hi))
            pts[i].y = y
        }
        points = pts
    }
}
