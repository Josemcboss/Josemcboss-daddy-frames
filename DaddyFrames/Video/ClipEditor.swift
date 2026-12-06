import AVFoundation
import AVKit
import SwiftUI
import UniformTypeIdentifiers

/// Edición no destructiva de un clip: se guardan parámetros y el recorte de tiempo, el archivo no cambia.
@MainActor
final class ClipSession: ObservableObject {
    @Published var record: ClipRecord
    @Published var params: DevelopParams {
        didSet { record.params = params; rebuildComposition(); scheduleSave() }
    }
    @Published var lutName: String? {
        didSet { record.lutName = lutName; lut = lutName.flatMap { LUTStore.load($0) }; rebuildComposition(); scheduleSave() }
    }
    @Published var lutAmount: Double {
        didSet { record.lutAmount = lutAmount; rebuildComposition(); scheduleSave() }
    }
    @Published var trimStart: Double {
        didSet { record.trimStart = trimStart; applyTrim(); scheduleSave() }
    }
    @Published var trimEnd: Double {
        didSet { record.trimEnd = trimEnd; applyTrim(); scheduleSave() }
    }
    @Published var isExporting = false
    @Published var message: String?
    @Published var isPlaying = false

    let player: AVPlayer
    private let item: AVPlayerItem
    private let asset: AVURLAsset
    private let engine: DevelopEngine
    private let ciContext = CIContext()
    private var lut: CubeLUT?
    private var saveToken = 0

    init(record: ClipRecord) {
        self.record = record
        self.params = record.params
        self.lutName = record.lutName
        self.lutAmount = record.lutAmount
        self.trimStart = record.trimStart
        self.trimEnd = record.trimEnd > 0 ? record.trimEnd : record.duration
        asset = AVURLAsset(url: ClipStore.videoURL(record.id))
        item = AVPlayerItem(asset: asset)
        player = AVPlayer(playerItem: item)
        engine = DevelopEngine(live: record.seed)
        lut = record.lutName.flatMap { LUTStore.load($0) }
        rebuildComposition()
        applyTrim()
    }

    func binding(_ key: String) -> Binding<Double> {
        Binding(get: { self.params[key] }, set: { self.params[key] = $0 })
    }

    func togglePlay() {
        if isPlaying {
            player.pause()
        } else {
            let end = trimEnd
            if player.currentTime().seconds >= end - 0.05 || player.currentTime().seconds < trimStart {
                player.seek(to: CMTime(seconds: trimStart, preferredTimescale: 600))
            }
            player.play()
        }
        isPlaying.toggle()
    }

    func applyPreset(_ r: PresetRecord) {
        var p = PresetMerge.apply(r, to: params, amount: 1)
        p.masks = []   // las máscaras no se aplican a video
        params = p
    }

    func applyLook(_ look: FilmLook) {
        params = look.params
    }

    // MARK: - Composición

    private func makeComposition() -> AVVideoComposition? {
        let p = params
        let lut = self.lut
        let amount = lutAmount
        if p.isNeutral && lut == nil { return nil }
        let engine = self.engine
        let ctx = ciContext
        return AVMutableVideoComposition(asset: asset, applyingCIFiltersWithHandler: { request in
            let src = request.sourceImage
            let ext = src.extent
            var out = engine.process(src, p, geometry: false).cropped(to: ext)
            if let lut { out = lut.apply(to: out, amount: amount) }
            request.finish(with: out.cropped(to: ext), context: ctx)
        })
    }

    private func rebuildComposition() {
        item.videoComposition = makeComposition()
    }

    private func applyTrim() {
        item.forwardPlaybackEndTime = CMTime(seconds: max(trimEnd, trimStart + 0.1), preferredTimescale: 600)
    }

    func seekToStart() {
        player.seek(to: CMTime(seconds: trimStart, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func scheduleSave() {
        saveToken += 1
        let token = saveToken
        Task {
            try? await Task.sleep(nanoseconds: 600_000_000)
            if token == saveToken { flush() }
        }
    }

    func flush() {
        record.trimEnd = trimEnd >= record.duration - 0.05 ? 0 : trimEnd
        ClipStore.save(record)
    }

    // MARK: - Exportar

    func export() {
        guard !isExporting else { return }
        player.pause()
        isPlaying = false
        isExporting = true
        let composition = makeComposition()
        let range = CMTimeRange(start: CMTime(seconds: trimStart, preferredTimescale: 600),
                                end: CMTime(seconds: max(trimEnd, trimStart + 0.1), preferredTimescale: 600))
        let asset = self.asset
        Task {
            var text = L("clip.exportFail")
            if let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) {
                let out = FileManager.default.temporaryDirectory.appendingPathComponent("DaddyFrames-\(UUID().uuidString.prefix(6)).mov")
                session.outputURL = out
                session.outputFileType = .mov
                session.timeRange = range
                session.videoComposition = composition
                await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                    session.exportAsynchronously { cont.resume() }
                }
                if session.status == .completed {
                    do {
                        try await PhotoSaver.saveVideo(at: out)
                        text = L("clip.exported")
                    } catch { text = error.localizedDescription }
                }
                try? FileManager.default.removeItem(at: out)
            }
            isExporting = false
            message = text
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if message == text { message = nil }
        }
    }
}

enum ClipTab: String, CaseIterable, Identifiable {
    case light = "LUZ", color = "COLOR", effects = "EFECTOS", presets = "PRESETS", looks = "LOOKS", lut = "LUT", trim = "RECORTAR"
    var id: String { rawValue }
}

struct ClipEditorView: View {
    @StateObject private var session: ClipSession
    @Environment(\.dismiss) private var dismiss
    @State private var tab: ClipTab = .light
    @State private var lutNames = LUTStore.names()
    @State private var showLUTImporter = false
    @ObservedObject private var library = PresetLibrary.shared

    init(record: ClipRecord) {
        _session = StateObject(wrappedValue: ClipSession(record: record))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button { session.flush(); session.player.pause(); dismiss() } label: {
                    Image(systemName: "chevron.down").font(.system(size: 17, weight: .semibold)).frame(width: 40, height: 40)
                }
                Text("CLIP").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(Theme.amber)
                Spacer()
                Button { session.params = DevelopParams(); session.lutName = nil } label: {
                    Image(systemName: "arrow.counterclockwise").font(.system(size: 16)).frame(width: 36, height: 40)
                }
                Button { session.export() } label: {
                    if session.isExporting { ProgressView().tint(.white).frame(width: 36, height: 40) }
                    else { Image(systemName: "square.and.arrow.down").font(.system(size: 18)).frame(width: 36, height: 40) }
                }
            }
            .foregroundStyle(Color.white)
            .padding(.horizontal, 10)
            .frame(height: 48)

            ZStack {
                VideoPlayer(player: session.player)
                    .disabled(true)
                Color.clear.contentShape(Rectangle()).onTapGesture { session.togglePlay() }
                if !session.isPlaying {
                    Image(systemName: "play.fill").font(.system(size: 34)).foregroundStyle(.white.opacity(0.8)).allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(ClipTab.allCases) { t in
                        Button { tab = t } label: {
                            Text(t.rawValue)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(tab == t ? Theme.amber : Theme.dim)
                                .padding(.horizontal, 12).frame(minHeight: 38)
                                .overlay(alignment: .bottom) { Rectangle().fill(tab == t ? Theme.amber : Color.clear).frame(height: 2) }
                        }
                    }
                }
            }
            .background(Theme.panel)

            panel.frame(height: 200).background(Theme.background)
        }
        .background(Theme.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .helpHost()
        .onAppear { TipCenter.shared.request("clipEdit") }
        .overlay(alignment: .top) {
            if let m = session.message {
                Text(m).font(.system(size: 13, weight: .medium, design: .monospaced))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.black.opacity(0.8), in: Capsule()).padding(.top, 56)
            }
        }
        .fileImporter(isPresented: $showLUTImporter, allowedContentTypes: [.data]) { result in
            guard case .success(let url) = result else { return }
            if let name = LUTStore.importFile(url) {
                lutNames = LUTStore.names()
                session.lutName = name
            } else {
                session.message = L("lut.invalid")
            }
        }
    }

    @ViewBuilder private var panel: some View {
        switch tab {
        case .light:
            sliders {
                ParamSlider(title: "EXPOSICIÓN", help: "exposure", value: session.binding(P.exposure), range: -2...2)
                ParamSlider(title: "CONTRASTE", help: "contrast", value: session.binding(P.contrast))
                ParamSlider(title: "ALTAS LUCES", help: "highlights", value: session.binding(P.highlights))
                ParamSlider(title: "SOMBRAS", help: "shadows", value: session.binding(P.shadows))
                ParamSlider(title: "TEMPERATURA", help: "temp", value: session.binding(P.temp))
                ParamSlider(title: "TINTE", help: "tint", value: session.binding(P.tint))
            }
        case .color:
            sliders {
                ParamSlider(title: "SATURACIÓN", help: "saturation", value: session.binding(P.saturation))
                ParamSlider(title: "VIBRANCE", help: "vibrance", value: session.binding(P.vibrance))
                ParamSlider(title: "FADE", help: "fade", value: session.binding(P.fade), range: 0...1, format: "%.2f")
            }
        case .effects:
            sliders {
                ParamSlider(title: "GRANO", help: "grain", value: session.binding(P.grainAmount), range: 0...1, format: "%.2f")
                ParamSlider(title: "VIÑETA", help: "vignette", value: session.binding(P.vignette), range: 0...1, format: "%.2f")
                ParamSlider(title: "HALACIÓN", help: "halation", value: session.binding(P.halation), range: 0...1, format: "%.2f")
                ParamSlider(title: "GLOW", help: "glow", value: session.binding(P.glow), range: 0...1, format: "%.2f")
            }
        case .presets:
            chips(library.presets.map { ($0.id, $0.name) }, selected: nil) { id in
                if let r = library.presets.first(where: { $0.id == id }) { session.applyPreset(r) }
            }
        case .looks:
            chips(FilmLooks.all.map { ($0.id, $0.name) }, selected: session.params.lookID ?? "none") { id in
                if let l = FilmLooks.all.first(where: { $0.id == id }) { session.applyLook(l) }
            }
        case .lut:
            VStack(alignment: .leading, spacing: 8) {
                Button { showLUTImporter = true } label: {
                    Label(L("lut.import"), systemImage: "square.and.arrow.down")
                        .font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(Color.black)
                        .padding(.horizontal, 10).frame(height: 28).background(Theme.amber, in: Capsule())
                }
                .helpBadge("lut")
                chips([("", L("look.none"))] + lutNames.map { ($0, $0) }, selected: session.lutName ?? "") { id in
                    session.lutName = id.isEmpty ? nil : id
                }
                if session.lutName != nil {
                    ParamSlider(title: L("presets.amount"), value: $session.lutAmount, range: 0...1, format: "%.2f")
                }
            }
            .padding(14)
        case .trim:
            sliders {
                ParamSlider(title: L("clip.start"), help: "trim", value: Binding(
                    get: { session.trimStart },
                    set: { session.trimStart = min($0, session.trimEnd - 0.2); session.seekToStart() }),
                            range: 0...max(session.record.duration, 0.3), format: "%.1f s")
                ParamSlider(title: L("clip.end"), help: "trim", value: Binding(
                    get: { session.trimEnd },
                    set: { session.trimEnd = max($0, session.trimStart + 0.2) }),
                            range: 0...max(session.record.duration, 0.3), format: "%.1f s")
                Text(String(format: L("clip.length"), session.trimEnd - session.trimStart))
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.dim)
            }
        }
    }

    private func sliders<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView { VStack(spacing: 2) { content() }.padding(.horizontal, 14).padding(.vertical, 8) }
    }

    private func chips(_ items: [(String, String)], selected: String?, pick: @escaping (String) -> Void) -> some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(items, id: \.0) { id, name in
                    Button { pick(id) } label: {
                        Text(name).font(.system(size: 11, weight: .medium, design: .monospaced)).lineLimit(1)
                            .foregroundStyle(selected == id ? Color.black : Color.white)
                            .padding(.horizontal, 10).frame(height: 28)
                            .background(selected == id ? Color.white : Theme.panel, in: Capsule())
                    }
                }
            }
            .padding(14)
        }
    }
}

// MARK: - Pestaña Media

struct MediaView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var clips = ClipStore.loadAll()
    @State private var editing: ClipRecord?
    @State private var deleting: ClipRecord?

    var body: some View {
        NavigationStack {
            ScrollView {
                if clips.isEmpty {
                    Text(L("media.empty")).font(.system(size: 14)).foregroundStyle(Theme.dim)
                        .multilineTextAlignment(.center).padding(40)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                    ForEach(clips) { clip in
                        Button { editing = clip } label: {
                            ZStack(alignment: .bottomTrailing) {
                                Theme.panel
                                if let t = ClipStore.thumbnail(clip) { Image(uiImage: t).resizable().scaledToFill() }
                                Text(VideoSettings.timecode(clip.trimmedDuration, fps: Int(clip.fps)).dropLast(3))
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .padding(4).background(.black.opacity(0.6)).padding(4)
                            }
                            .aspectRatio(0.8, contentMode: .fit)
                            .clipped()
                        }
                        .contextMenu {
                            Button(role: .destructive) { deleting = clip } label: { Label(L("library.delete"), systemImage: "trash") }
                        }
                    }
                }
                .padding(4)
            }
            .background(Theme.background)
            .navigationTitle(L("media.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button(L("library.close")) { dismiss() } } }
            .confirmationDialog(L("media.deleteConfirm"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button(L("library.delete"), role: .destructive) {
                    if let c = deleting { ClipStore.delete(c); clips = ClipStore.loadAll() }
                    deleting = nil
                }
            }
            .fullScreenCover(item: $editing, onDismiss: { clips = ClipStore.loadAll() }) { clip in
                ClipEditorView(record: clip)
            }
            .helpHost()
            .onAppear { TipCenter.shared.request("media") }
        }
        .preferredColorScheme(.dark)
    }
}
