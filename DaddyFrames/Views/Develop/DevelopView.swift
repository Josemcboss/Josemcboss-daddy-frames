import SwiftUI

struct DevelopView: View {
    @StateObject private var session: DevelopSession
    @Environment(\.dismiss) private var dismiss
    @State private var tab: DevTab = .looks
    @AppStorage(SettingsKey.proMode) private var pro = false

    init(record: EditRecord) {
        _session = StateObject(wrappedValue: DevelopSession(record: record))
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            imageArea
            tabBar
            panel
                .frame(height: 236)
                .background(Theme.background)
        }
        .background(Theme.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .helpHost()
        .onChange(of: pro) { _, isPro in if !isPro && tab == .curves { tab = .looks } }
        .onAppear { TipCenter.shared.request("looks") }
        .overlay(alignment: .top) {
            if let message = session.message {
                Text(message)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.black.opacity(0.8), in: Capsule())
                    .padding(.top, 56)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: session.message)
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            Button {
                session.flush()
                dismiss()
            } label: {
                Image(systemName: "chevron.down").font(.system(size: 17, weight: .semibold))
                    .frame(width: 40, height: 40)
            }
            Text("DEVELOP")
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(Theme.amber)
            Spacer()
            Text("ANTES")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(session.showOriginal ? Color.black : Color.white)
                .padding(.horizontal, 10).frame(height: 28)
                .background(session.showOriginal ? Theme.amber : Theme.panel, in: Capsule())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in session.showOriginal = true }
                        .onEnded { _ in session.showOriginal = false }
                )
            Button { session.resetAll() } label: {
                Image(systemName: "arrow.counterclockwise").font(.system(size: 16))
                    .frame(width: 36, height: 40)
            }
            Button { session.exportToPhotos() } label: {
                if session.isExporting {
                    ProgressView().tint(.white).frame(width: 36, height: 40)
                } else {
                    Image(systemName: "square.and.arrow.down").font(.system(size: 18))
                        .frame(width: 36, height: 40)
                }
            }
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 10)
        .frame(height: 48)
    }

    private var imageArea: some View {
        ZStack {
            if let img = session.showOriginal ? session.originalImage : session.preview {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
            } else {
                ProgressView().tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 6)
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(DevTab.allCases.filter { pro || $0 != .curves }) { t in
                Button { tab = t } label: {
                    Text(t.rawValue)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(tab == t ? Theme.amber : Theme.dim)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(tab == t ? Theme.amber : Color.clear).frame(height: 2)
                        }
                }
                .helpBadge(t.helpTopic)
            }
        }
        .background(Theme.panel)
    }

    @ViewBuilder private var panel: some View {
        switch tab {
        case .looks: LooksPanel(session: session)
        case .presets: PresetsPanel(session: session)
        case .light: LightPanel(session: session)
        case .color: ColorPanel(session: session)
        case .curves: CurvesPanel(session: session)
        case .effects: EffectsPanel(session: session)
        case .finish: FinishPanel(session: session)
        }
    }
}

/// Lista de ediciones guardadas (la librería completa llega en la Fase 4).
struct EditsListView: View {
    var onOpen: (EditRecord) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var records = EditStore.loadAll()

    var body: some View {
        NavigationStack {
            ScrollView {
                if records.isEmpty {
                    Text("Aún no hay ediciones. Toma una foto o importa una desde Fotos.")
                        .font(.system(size: 14)).foregroundStyle(Theme.dim)
                        .multilineTextAlignment(.center).padding(40)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                    ForEach(records) { r in
                        Button {
                            dismiss()
                            onOpen(r)
                        } label: {
                            ZStack {
                                Theme.panel
                                if let t = EditStore.thumbnail(r) {
                                    Image(uiImage: t).resizable().scaledToFill()
                                }
                            }
                            .aspectRatio(0.8, contentMode: .fit)
                            .clipped()
                        }
                        .contextMenu {
                            Button(role: .destructive) {
                                EditStore.delete(r)
                                records = EditStore.loadAll()
                            } label: { Label("Borrar edición", systemImage: "trash") }
                        }
                    }
                }
                .padding(4)
            }
            .background(Theme.background)
            .navigationTitle("Ediciones")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Cerrar") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
    }
}
