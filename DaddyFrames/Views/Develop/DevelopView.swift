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
        .onChange(of: tab) { _, t in session.editingSpace = (t == .masks || t == .retouch) }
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
        HStack(spacing: 8) {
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
            if session.hasRaw {
                Button { session.fromRaw ? session.useCameraBase() : session.useRawBase() } label: {
                    Text("RAW")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(session.fromRaw ? Color.black : Color.white)
                        .padding(.horizontal, 8).frame(height: 28)
                        .background(session.fromRaw ? Theme.amber : Theme.panel, in: Capsule())
                }
                .helpBadge("rawBase")
            }
            Button { session.undo() } label: {
                Image(systemName: "arrow.uturn.backward").font(.system(size: 15))
                    .frame(width: 30, height: 40)
            }
            .disabled(!session.canUndo).opacity(session.canUndo ? 1 : 0.35)
            Button { session.redo() } label: {
                Image(systemName: "arrow.uturn.forward").font(.system(size: 15))
                    .frame(width: 30, height: 40)
            }
            .disabled(!session.canRedo).opacity(session.canRedo ? 1 : 0.35)
            Button { session.resetAll() } label: {
                Image(systemName: "arrow.counterclockwise").font(.system(size: 16))
                    .frame(width: 32, height: 40)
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
        GeometryReader { geo in
            let shown = session.showOriginal ? session.originalImage : session.preview
            ZStack {
                if let img = shown {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(width: geo.size.width, height: geo.size.height)
                } else {
                    ProgressView().tint(.white)
                }
                if let img = shown, session.editingSpace {
                    SmartOverlay(session: session, tab: tab, rect: Self.fitted(img.size, in: geo.size))
                }
                if session.analyzing {
                    ProgressView().tint(.white)
                        .padding(14)
                        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 6)
    }

    private static func fitted(_ size: CGSize, in box: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0 else { return .zero }
        let s = min(box.width / size.width, box.height / size.height)
        let w = size.width * s, h = size.height * s
        return CGRect(x: (box.width - w) / 2, y: (box.height - h) / 2, width: w, height: h)
    }

    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(DevTab.allCases.filter { pro || $0 != .curves }) { t in
                    Button { tab = t } label: {
                        Text(t.rawValue)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(tab == t ? Theme.amber : Theme.dim)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 38)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(tab == t ? Theme.amber : Color.clear).frame(height: 2)
                            }
                    }
                    .helpBadge(t.helpTopic)
                }
            }
        }
        .background(Theme.panel)
    }

    @ViewBuilder private var panel: some View {
        switch tab {
        case .auto: AutoPanel(session: session)
        case .crop: CropPanel(session: session)
        case .masks: MasksPanel(session: session)
        case .retouch: RetouchPanel(session: session)
        case .history: HistoryPanel(session: session)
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
