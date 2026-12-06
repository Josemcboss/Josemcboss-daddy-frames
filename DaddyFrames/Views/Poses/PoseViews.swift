import SwiftUI

/// Dibuja una pose escalada para caber en `size`, con borde ámbar y relleno blanco.
struct PoseCanvas: View {
    let pose: Pose
    var flipped = false

    var body: some View {
        let shape = PoseGeometry.shape(for: pose, flipped: flipped)
        Canvas { ctx, size in
            let b = shape.bounds
            guard b.width > 0, b.height > 0 else { return }
            let k = min(size.width / b.width, size.height / b.height)
            let ox = size.width / 2 - b.midX * k
            let oy = size.height / 2 - b.midY * k
            func pt(_ p: CGPoint) -> CGPoint { CGPoint(x: ox + p.x * k, y: oy + p.y * k) }
            for (color, extra) in [(Color(red: 0.96, green: 0.72, blue: 0.25), CGFloat(0.024)), (Color.white, CGFloat(0))] {
                for l in shape.lines {
                    var path = Path()
                    path.move(to: pt(l.a)); path.addLine(to: pt(l.b))
                    ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: (l.width + extra) * k, lineCap: .round, lineJoin: .round))
                }
                for d in shape.dots {
                    let c = pt(d.c), r = (d.r + extra / 2) * k
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(color))
                }
            }
        }
    }
}

/// La silueta sobre el visor: se mueve, se cambia de tamaño con la esquina y se voltea.
struct PoseOverlay: View {
    @ObservedObject var poses: PoseModel

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let pose = poses.current {
                    PoseCanvas(pose: pose, flipped: poses.flipped)
                        .opacity(poses.opacity)
                        .frame(width: poses.rect.width * geo.size.width, height: poses.rect.height * geo.size.height)
                        .position(x: poses.rect.midX * geo.size.width, y: poses.rect.midY * geo.size.height)
                        .allowsHitTesting(false)
                    AdjustableFrame(rect: poses.rect, size: geo.size, color: Color.white.opacity(0.4), dashed: true, corners: false) { r, _ in
                        poses.setRect(r)
                    }
                    VStack {
                        Spacer()
                        HStack(spacing: 10) {
                            Button { poses.flipped.toggle() } label: {
                                Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                                    .font(.system(size: 14)).frame(width: 32, height: 32)
                                    .background(Color.black.opacity(0.6), in: Circle())
                            }
                            Slider(value: $poses.opacity, in: 0.15...0.9).tint(Theme.amber).frame(width: 110)
                            Button { poses.select(nil) } label: {
                                Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).frame(width: 32, height: 32)
                                    .background(Color.black.opacity(0.6), in: Circle())
                            }
                        }
                        .foregroundStyle(Color.white)
                        .padding(.bottom, 30)
                    }
                }
            }
            .onChange(of: poses.current?.id) { _, id in
                if id != nil { poses.fit(viewSize: geo.size) }
            }
        }
    }
}

/// Lista de poses por categoría.
struct PoseSheet: View {
    @ObservedObject var poses: PoseModel
    @Environment(\.dismiss) private var dismiss
    @State private var category: String = PoseCatalog.shared.categories.first ?? ""

    private let columns = [GridItem(.adaptive(minimum: 96), spacing: 10)]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(PoseCatalog.shared.categories, id: \.self) { c in
                            Button { category = c } label: {
                                Text(L("poses.cat.\(c)"))
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .foregroundStyle(category == c ? Color.black : Color.white)
                                    .padding(.horizontal, 12).frame(height: 30)
                                    .background(category == c ? Theme.amber : Theme.panel, in: Capsule())
                            }
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                }
                Text(L("poses.hint")).font(.system(size: 12)).foregroundStyle(Theme.dim)
                    .padding(.horizontal, 14).frame(maxWidth: .infinity, alignment: .leading)
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(PoseCatalog.shared.poses(in: category)) { pose in
                            Button {
                                poses.select(pose)
                                dismiss()
                            } label: {
                                VStack(spacing: 4) {
                                    PoseCanvas(pose: pose)
                                        .frame(height: 110)
                                        .padding(6)
                                        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 8))
                                        .overlay(RoundedRectangle(cornerRadius: 8)
                                            .stroke(poses.current?.id == pose.id ? Theme.amber : Color.clear, lineWidth: 2))
                                    Text(pose.name).font(.system(size: 11)).foregroundStyle(Color.white)
                                        .lineLimit(2).multilineTextAlignment(.center)
                                }
                            }
                        }
                    }
                    .padding(14)
                }
            }
            .background(Theme.background)
            .navigationTitle(L("poses.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if poses.current != nil { Button(L("poses.none")) { poses.select(nil); dismiss() } }
                }
                ToolbarItem(placement: .topBarTrailing) { Button(L("settings.close")) { dismiss() } }
            }
            .helpHost()
            .onAppear { TipCenter.shared.request("poses") }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.amber)
    }
}
