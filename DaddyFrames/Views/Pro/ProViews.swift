import SwiftUI
import UniformTypeIdentifiers

// MARK: - Capas en vivo

/// Vista cuyo contenido es el fotograma procesado (look, zebras, peaking) o la lupa.
final class LiveLayerView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        layer.contentsGravity = .resizeAspectFill
        layer.masksToBounds = true
        isHidden = true
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    func show(_ image: CGImage?) {
        layer.contents = image
        isHidden = image == nil
    }
}

final class LiveSink {
    weak var main: LiveLayerView?
    weak var loupe: LiveLayerView?
}

struct LiveLayer: UIViewRepresentable {
    let sink: LiveSink
    var isLoupe = false

    func makeUIView(context: Context) -> LiveLayerView {
        let v = LiveLayerView()
        if isLoupe { sink.loupe = v } else { sink.main = v }
        return v
    }

    func updateUIView(_ uiView: LiveLayerView, context: Context) {}
}

// MARK: - Guías

struct GuidesOverlay: View {
    let guides: Set<GuideStyle>
    @ObservedObject var level: LevelMonitor

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Path { p in
                    for g in GuideStyle.allCases where g != .horizon && guides.contains(g) {
                        for (a, b) in GuideStyle.segments(g, in: geo.size) { p.move(to: a); p.addLine(to: b) }
                    }
                }
                .stroke(Color.white.opacity(0.4), lineWidth: 0.6)
                if guides.contains(.horizon) { horizon(geo.size) }
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private func horizon(_ size: CGSize) -> some View {
        if let a = level.angle {
            let flat = abs(a) < 1
            ZStack {
                Rectangle().fill(flat ? Color.green : Theme.amber)
                    .frame(width: size.width * 0.8, height: 1.5)
                    .rotationEffect(.degrees(-a))
                Text(String(format: "%+.0f°", a))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(flat ? Color.green : Theme.amber)
                    .offset(y: -14)
            }
            .position(x: size.width / 2, y: size.height / 2)
        }
    }
}

// MARK: - Histograma

struct HistogramView: View {
    let hist: Histogram

    var body: some View {
        Canvas { ctx, size in
            func path(_ bins: [Float]) -> Path {
                var p = Path()
                guard bins.count > 1 else { return p }
                p.move(to: CGPoint(x: 0, y: size.height))
                for (i, v) in bins.enumerated() {
                    let x = size.width * CGFloat(i) / CGFloat(bins.count - 1)
                    p.addLine(to: CGPoint(x: x, y: size.height * (1 - CGFloat(v))))
                }
                p.addLine(to: CGPoint(x: size.width, y: size.height))
                p.closeSubpath()
                return p
            }
            ctx.fill(path(hist.r), with: .color(.red.opacity(0.35)))
            ctx.fill(path(hist.g), with: .color(.green.opacity(0.35)))
            ctx.fill(path(hist.b), with: .color(.blue.opacity(0.35)))
            ctx.stroke(path(hist.luma), with: .color(.white.opacity(0.9)), lineWidth: 1)
        }
        .frame(width: 120, height: 50)
        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 4))
        .allowsHitTesting(false)
    }
}

// MARK: - Barra de herramientas

struct ProToolsRow: View {
    @ObservedObject var model: CameraModel
    @AppStorage(SettingsKey.proMode) private var pro = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(model.liveLookName ?? L("tools.look"), icon: "camera.filters", on: model.liveLookName != nil, help: "liveLook") {
                    model.showLooks = true
                }
                FindChip(find: model.find)
                chip(L("tools.poses"), icon: "figure.stand", on: model.poses.current != nil, help: "poses") { model.showPoses = true }
                Menu {
                    ForEach(GuideStyle.allCases) { g in
                        Button { model.toggleGuide(g) } label: {
                            Label(g.name, systemImage: model.guides.contains(g) ? "checkmark" : g.symbol)
                        }
                    }
                } label: {
                    chipLabel(L("tools.guides"), icon: "square.grid.3x3", on: model.guides.count > (model.guides.contains(.thirds) ? 1 : 0))
                }
                .helpBadge("guides")
                if !model.videoMode {
                chip(L("tools.natural"), icon: "leaf", on: model.processZero, help: "processZero") {
                    model.processZero.toggle()
                    model.notify(L(model.processZero ? "toast.naturalOn" : "toast.naturalOff"))
                }
                }
                if pro {
                    chip(L("tools.hist"), icon: "chart.bar.fill", on: model.showHistogram, help: "histogram") { model.showHistogram.toggle() }
                    chip(L("tools.zebras"), icon: "line.diagonal", on: model.zebras, help: "zebras") { model.zebras.toggle() }
                    chip(L("tools.peaking"), icon: "scope", on: model.peaking, help: "peaking") { model.peaking.toggle() }
                    chip(L("tools.loupe"), icon: "magnifyingglass", on: model.loupe, help: "loupe") { model.loupe.toggle() }
                    chip(L("tools.macro"), icon: "camera.macro", on: model.macroSupported && model.macroAuto, dim: !model.macroSupported, help: "macro") {
                        model.toggleMacro()
                    }
                }
            }
            .padding(.horizontal, 12)
        }
        .frame(height: 34)
    }

    private func chipLabel(_ title: String, icon: String, on: Bool, dim: Bool = false) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 11))
            Text(title).font(.system(size: 10, weight: .bold, design: .monospaced)).lineLimit(1)
        }
        .foregroundStyle(on ? Color.black : (dim ? Theme.dim : Color.white))
        .padding(.horizontal, 9).frame(height: 28)
        .background(on ? AnyShapeStyle(Theme.amber) : AnyShapeStyle(Theme.panel), in: Capsule())
    }

    private func chip(_ title: String, icon: String, on: Bool, dim: Bool = false, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { chipLabel(title, icon: icon, on: on, dim: dim) }
            .helpBadge(help)
    }
}

// MARK: - HUD interactivo (Pro)

struct ProHUD: View {
    @ObservedObject var model: CameraModel

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                pill("ISO", model.manualMode ? "\(Int(model.iso))" : (model.readout.iso > 0 ? "\(Int(model.readout.iso))" : "—"), active: model.manualMode) {
                    if !model.manualMode { model.toggleManual() }
                }
                pill("S", model.manualMode ? model.shutterLabel : model.readout.shutterLabel, active: model.manualMode) {
                    if !model.manualMode { model.toggleManual() }
                }
                pill("WB", model.wbKelvin.map { "\(Int($0))K" } ?? "AUTO", active: model.hud == .wb) { model.selectHUD(.wb) }
                pill("EV", String(format: "%+.1f", Double(model.ev)), active: model.hud == .ev) { model.selectHUD(.ev) }
                pill(model.manualFocus ? "MF" : "AF", model.manualFocus ? String(format: "%.2f", Double(model.lensPosition)) : "", active: model.hud == .focus) {
                    model.selectHUD(.focus)
                }
                pill("i", "", active: model.hud == .tech) { model.selectHUD(.tech) }
            }
            .helpBadge("hud")
        }
        .padding(.top, 6)
    }

    private func pill(_ label: String, _ value: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Text(label).font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(active ? Color.black : Theme.amber)
                if !value.isEmpty {
                    Text(value).font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(active ? Color.black : Color.white)
                }
            }
            .padding(.horizontal, 7).frame(height: 24)
            .background(active ? AnyShapeStyle(Theme.amber) : AnyShapeStyle(Color.black.opacity(0.55)), in: Capsule())
        }
    }
}

/// Franja de ajuste del elemento tocado en el HUD.
struct HUDStrip: View {
    @ObservedObject var model: CameraModel

    var body: some View {
        Group {
            switch model.hud {
            case .wb: wb
            case .ev:
                row(L("hud.ev")) {
                    Slider(value: Binding(get: { Double(model.ev) }, set: { model.setEV(Float($0)) }),
                           in: Double(model.caps.minEV)...Double(max(model.caps.maxEV, model.caps.minEV + 0.1)))
                        .tint(Theme.amber)
                }
            case .focus: focus
            case .tech: tech
            case .none: EmptyView()
            }
        }
        .padding(8)
        .background(Color.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
        .padding(.horizontal, 8)
    }

    private func row<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.dim).frame(width: 54, alignment: .leading)
            content()
        }
    }

    private var wb: some View {
        VStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(WBPreset.all) { p in
                        let on = model.wbKelvin == p.kelvin
                        Button { model.setWB(p.kelvin) } label: {
                            Text(p.name).font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(on ? Color.black : Color.white)
                                .padding(.horizontal, 8).frame(height: 24)
                                .background(on ? Color.white : Theme.panel, in: Capsule())
                        }
                    }
                }
            }
            if let k = model.wbKelvin {
                row("K") {
                    Slider(value: Binding(get: { Double(k) }, set: { model.setWB(Float($0)) }),
                           in: Double(WBPreset.minKelvin)...Double(WBPreset.maxKelvin)).tint(Theme.amber)
                    Text("\(Int(k))").font(.system(size: 11, design: .monospaced)).frame(width: 44, alignment: .trailing)
                }
                row(L("hud.tint")) {
                    Slider(value: Binding(get: { Double(model.wbTint) }, set: { model.setTint(Float($0)) }), in: -100...100).tint(Theme.amber)
                }
            }
        }
    }

    private var focus: some View {
        VStack(spacing: 6) {
            HStack {
                Button { model.toggleManualFocus() } label: {
                    Text(model.manualFocus ? L("hud.manual") : L("hud.auto"))
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(model.manualFocus ? Color.black : Color.white)
                        .padding(.horizontal, 8).frame(height: 24)
                        .background(model.manualFocus ? Theme.amber : Theme.panel, in: Capsule())
                }
                if !model.manualFocusSupported {
                    Text(L("hud.noManualFocus")).font(.system(size: 10)).foregroundStyle(Theme.dim)
                }
                Spacer()
            }
            if model.manualFocus {
                row(L("hud.focusDist")) {
                    Text("∞").font(.system(size: 10)).foregroundStyle(Theme.dim)
                    Slider(value: Binding(get: { 1 - Double(model.lensPosition) }, set: { model.setLensPosition(Float(1 - $0)) }), in: 0...1)
                        .tint(Theme.amber)
                    Image(systemName: "leaf").font(.system(size: 10)).foregroundStyle(Theme.dim)
                }
                Text(L("hud.peakingHint")).font(.system(size: 10)).foregroundStyle(Theme.dim)
            }
        }
    }

    private var tech: some View {
        let r = model.readout
        return VStack(alignment: .leading, spacing: 3) {
            line(L("tech.lens"), r.lens)
            line(L("tech.exposure"), "\(r.shutterLabel) · ISO \(Int(r.iso)) · f/\(String(format: "%.1f", Double(r.aperture)))")
            line(L("tech.focal"), r.focalEquivalent > 0 ? "≈ \(Int(r.focalEquivalent.rounded())) mm" : "—")
            line(L("tech.wb"), r.kelvin > 0 ? "\(Int(r.kelvin)) K" : "—")
            line(L("tech.focus"), String(format: "%.2f · %@", Double(r.lensPosition),
                                         r.minFocusMM > 0 ? String(format: L("tech.minFocus"), r.minFocusMM / 10) : "—"))
            line(L("tech.resolution"), r.resolution)
            line(L("tech.macro"), r.macroSupported ? L("tech.supported") : L("tech.unsupported"))
            line(L("tech.battery"), r.battery >= 0 ? "\(r.battery) %" : "—")
            line(L("tech.thermal"), r.thermal.isEmpty ? "—" : r.thermal)
        }
    }

    private func line(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.dim)
            Spacer()
            Text(v).font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.white)
        }
    }
}

// MARK: - Selector de looks en vivo

struct LookPickerSheet: View {
    @ObservedObject var model: CameraModel
    @ObservedObject private var library = PresetLibrary.shared
    @Environment(\.dismiss) private var dismiss
    @State private var lutNames = LUTStore.names()
    @State private var showLUTImporter = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button(L("look.none")) { pick(nil, nil) }
                }
                Section(L("lut.section")) {
                    Button(L("lut.import")) { showLUTImporter = true }
                    if model.liveLUTName != nil {
                        Button(L("lut.remove")) { model.setLUT(nil); dismiss() }
                        VStack(alignment: .leading) {
                            Text("\(L("presets.amount")) \(Int(model.lutAmount * 100))%").font(.system(size: 11, design: .monospaced))
                            Slider(value: $model.lutAmount, in: 0...1).tint(Theme.amber)
                        }
                    }
                    ForEach(lutNames, id: \.self) { n in
                        Button { model.setLUT(n); dismiss() } label: {
                            Label(n, systemImage: model.liveLUTName == n ? "checkmark" : "cube")
                        }
                    }
                }
                Section(L("look.films")) {
                    ForEach(FilmLooks.all.filter { $0.id != "none" }) { look in
                        Button(look.name) { pick(look.name, look.params) }
                    }
                }
                Section(L("look.presets")) {
                    ForEach(library.presets) { r in
                        Button(r.name) {
                            var p = PresetMerge.apply(r, to: DevelopParams(), amount: 1)
                            p.masks = []   // en vivo no hay máscaras; se aplican al revelar
                            pick(r.name, p)
                        }
                    }
                }
            }
            .navigationTitle(L("look.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(L("settings.close")) { dismiss() } } }
            .foregroundStyle(Color.white)
            .fileImporter(isPresented: $showLUTImporter, allowedContentTypes: [.data]) { result in
                if case .success(let url) = result { model.importLUT(url); lutNames = LUTStore.names(); dismiss() }
            }
        }
        .tint(Theme.amber)
        .preferredColorScheme(.dark)
    }

    private func pick(_ name: String?, _ params: DevelopParams?) {
        model.setLiveLook(name: name, params: params)
        dismiss()
    }
}
