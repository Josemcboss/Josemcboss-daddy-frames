import SwiftUI

struct ShootView: View {
    @StateObject private var model = CameraModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            switch model.authorization {
            case .authorized:
                content
            case .notDetermined:
                ProgressView().tint(.white)
            default:
                PermissionDeniedView()
            }
        }
        .task { await model.start() }
        .task { model.loadLastThumb() }
        .fullScreenCover(item: $model.developRecord) { record in
            DevelopView(record: record)
        }
        .sheet(isPresented: $model.showEdits) {
            EditsListView { record in
                Task {
                    try? await Task.sleep(nanoseconds: 450_000_000)
                    model.developRecord = record
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in model.scenePhaseChanged(phase) }
    }

    private var content: some View {
        VStack(spacing: 0) {
            TopBar(model: model)
            viewfinder
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            BottomBar(model: model)
        }
        .overlay(alignment: .top) {
            if let toast = model.toast {
                Text(toast)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.black.opacity(0.75), in: Capsule())
                    .padding(.top, 64)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.toast)
    }

    private var viewfinder: some View {
        ZStack {
            CameraPreview(service: model.service)
            if model.showGrid { GridOverlay() }
            if let p = model.focusPoint {
                FocusSquare().position(p).id("\(p.x)-\(p.y)")
            }
            VStack {
                Spacer()
                Text(String(format: "%.1f×", Double(model.displayZoom)).replacingOccurrences(of: ".", with: ","))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.amber)
                    .padding(.bottom, 8)
                    .allowsHitTesting(false)
            }
        }
        .aspectRatio(model.ratio.value, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .contentShape(Rectangle())
        .gesture(SpatialTapGesture().onEnded { model.focus(at: $0.location) })
        .simultaneousGesture(
            MagnifyGesture()
                .onChanged { model.pinchChanged($0.magnification) }
                .onEnded { _ in model.pinchEnded() }
        )
        .animation(.easeInOut(duration: 0.2), value: model.ratio)
    }
}

struct PermissionDeniedView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill").font(.system(size: 40)).foregroundStyle(Theme.dim)
            Text("Sin acceso a la cámara")
                .font(.system(size: 17, weight: .semibold))
            Text("Activa el permiso de cámara para Daddy Frames en Ajustes.")
                .font(.system(size: 14)).foregroundStyle(Theme.dim)
                .multilineTextAlignment(.center)
            Button("Abrir Ajustes") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .buttonStyle(.borderedProminent).tint(Theme.amber).foregroundStyle(.black)
        }
        .padding(32)
    }
}
