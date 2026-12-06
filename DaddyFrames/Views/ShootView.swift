import SwiftUI
import UniformTypeIdentifiers

struct ShootView: View {
    @StateObject private var model = CameraModel()
    @AppStorage(SettingsKey.proMode) private var pro = false
    @Environment(\.scenePhase) private var scenePhase

    private static let importTypes: [UTType] = {
        var types: [UTType] = [.image, .rawImage]
        for ext in DevelopEngine.rawExtensions {
            if let t = UTType(filenameExtension: ext) { types.append(t) }
        }
        return types
    }()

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
        .helpHost()
        .onAppear { TipCenter.shared.request("last") }
        .sheet(isPresented: $model.showSettings) { SettingsView() }
        .sheet(isPresented: $model.showMedia) { MediaView() }
        .sheet(isPresented: $model.showLooks) {
            LookPickerSheet(model: model).presentationDetents([.medium, .large])
        }
        .fileImporter(isPresented: $model.showFileImporter, allowedContentTypes: Self.importTypes) { result in
            if case .success(let url) = result { model.importFile(url) }
        }
        .task { model.loadLastThumb() }
        .fullScreenCover(item: $model.developRecord) { record in
            DevelopView(record: record)
        }
        .sheet(isPresented: $model.showEdits) {
            LibraryView { record in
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
            ProToolsRow(model: model)
            viewfinder
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            BottomBar(model: model)
        }
        .animation(.easeInOut(duration: 0.2), value: model.toast)
    }

    private var viewfinder: some View {
        ZStack {
            CameraPreview(service: model.service)
            LiveLayer(sink: model.sink).allowsHitTesting(false)
            GuidesOverlay(guides: model.guides, level: model.level)
            FindOverlay(find: model.find)
            if model.videoMode && model.hudVisible { VideoHUD(model: model) }
            if pro { VStack { ProHUD(model: model); Spacer() }.frame(maxWidth: .infinity) }
            if model.showHistogram && pro {
                VStack { Spacer(); HStack { HistogramView(hist: model.histogram); Spacer() }.padding(8).padding(.bottom, 22) }
            }
            if pro && model.hud != nil {
                VStack { Spacer(); HUDStrip(model: model).padding(.bottom, 26) }
            }
            if model.loupe && pro {
                VStack {
                    HStack {
                        Spacer()
                        LiveLayer(sink: model.sink, isLoupe: true)
                            .frame(width: 110, height: 110)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(Theme.amber, lineWidth: 1.5))
                            .padding(8)
                            .padding(.top, 36)
                    }
                    Spacer()
                }
                .allowsHitTesting(false)
            }
            if let toast = model.toast {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 14))
                        .padding(.horizontal, 16).padding(.bottom, 34)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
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
        .aspectRatio(model.viewRatio, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .contentShape(Rectangle())
        .gesture(SpatialTapGesture().onEnded { model.focus(at: $0.location) })
        .simultaneousGesture(
            MagnifyGesture()
                .onChanged { model.pinchChanged($0.magnification) }
                .onEnded { _ in model.pinchEnded() }
        )
        .animation(.easeInOut(duration: 0.2), value: model.viewRatio)
        .simultaneousGesture(
            DragGesture(minimumDistance: 40).onEnded { v in
                // Deslizar de lado oculta o muestra el HUD de video.
                guard model.videoMode, abs(v.translation.width) > abs(v.translation.height) else { return }
                model.hudVisible.toggle()
            }
        )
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
