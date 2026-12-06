import SwiftUI

private func chipStyle(_ selected: Bool) -> some View {
    Capsule().fill(selected ? Color.white : Theme.panel)
}

private func pillButton(_ title: String, icon: String? = nil, filled: Bool = false, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon).font(.system(size: 11)) }
            Text(title).font(.system(size: 11, weight: .bold, design: .monospaced))
        }
        .foregroundStyle(filled ? Color.black : Theme.amber)
        .padding(.horizontal, 10).frame(height: 28)
        .background(filled ? AnyShapeStyle(Theme.amber) : AnyShapeStyle(Color.clear), in: Capsule())
        .overlay(Capsule().stroke(Theme.amber, lineWidth: filled ? 0 : 1))
    }
}

// MARK: - AUTO

struct AutoPanel: View {
    @ObservedObject var session: DevelopSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("auto.intro")).font(.system(size: 11)).foregroundStyle(Theme.dim)
                if session.quickActions.isEmpty {
                    ProgressView().tint(.white).frame(maxWidth: .infinity)
                }
                ForEach(session.quickActions) { a in
                    Button { session.apply(a) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: a.id == "all" ? "wand.and.stars" : "wand.and.rays")
                                .font(.system(size: 16)).foregroundStyle(Theme.amber)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(a.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.white)
                                Text(a.detail).font(.system(size: 11)).foregroundStyle(Theme.dim)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
        }
        .firstUseTip("auto")
    }
}

// MARK: - MÁSCARAS

struct MasksPanel: View {
    @ObservedObject var session: DevelopSession
    @AppStorage(SettingsKey.proMode) private var pro = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                chips
                if let m = session.selectedMask { editor(m) } else {
                    Text(L("mask.empty")).font(.system(size: 12)).foregroundStyle(Theme.dim)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
        }
        .firstUseTip("masks")
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(MaskKind.allCases, id: \.self) { k in
                        Button(k.name) { session.addMask(k) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        if session.analyzing { ProgressView().tint(.black).scaleEffect(0.7) }
                        else { Image(systemName: "plus").font(.system(size: 11, weight: .bold)) }
                        Text(L("mask.add")).font(.system(size: 11, weight: .bold, design: .monospaced))
                    }
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, 10).frame(height: 28)
                    .background(Theme.amber, in: Capsule())
                }
                .disabled(session.analyzing)
                .helpBadge("masks")
                ForEach(Array(session.params.masks.enumerated()), id: \.element.id) { i, m in
                    let sel = session.selectedMaskID == m.id
                    Button { session.selectedMaskID = m.id } label: {
                        Text("\(i + 1) · \(m.name)")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(sel ? Color.black : Color.white)
                            .padding(.horizontal, 10).frame(height: 28)
                            .background(chipStyle(sel))
                    }
                }
            }
            .padding(.top, 4)
        }
    }

    @ViewBuilder private func editor(_ m: LocalMask) -> some View {
        HStack(spacing: 8) {
            toggleChip(L("mask.overlay"), icon: "eye", on: session.showMaskOverlay) { session.showMaskOverlay.toggle() }
            toggleChip(L("mask.invert"), icon: "circle.lefthalf.filled", on: m.invert) { session.updateMask(m.id) { $0.invert.toggle() } }
            Spacer()
            Button { session.removeMask(m.id) } label: {
                Image(systemName: "trash").font(.system(size: 14)).foregroundStyle(Theme.dim)
            }
        }
        if m.kind == .linear || m.kind == .radial {
            Text(L("mask.dragHint")).font(.system(size: 10)).foregroundStyle(Theme.dim)
        }
        if m.kind == .brush {
            HStack(spacing: 8) {
                toggleChip(L("mask.erase"), icon: "eraser", on: session.brushErase) { session.brushErase.toggle() }
                Button { session.updateMask(m.id) { $0.strokes = [] } } label: {
                    Text(L("mask.clear")).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.dim)
                }
            }
            ParamSlider(title: L("mask.brushSize"), help: "brush", value: $session.brushSize, range: 0.01...0.15, format: "%.2f")
        }
        let v = { (k: String) in session.maskValue(m.id, k) }
        ParamSlider(title: "EXPOSICIÓN", help: "exposure", value: v(P.exposure), range: -2...2)
        ParamSlider(title: "CONTRASTE", help: "contrast", value: v(P.contrast))
        ParamSlider(title: "TEMPERATURA", help: "temp", value: v(P.temp))
        ParamSlider(title: "SATURACIÓN", help: "saturation", value: v(P.saturation))
        if pro {
            ParamSlider(title: "ALTAS LUCES", help: "highlights", value: v(P.highlights))
            ParamSlider(title: "SOMBRAS", help: "shadows", value: v(P.shadows))
            ParamSlider(title: "TINTE", help: "tint", value: v(P.tint))
            ParamSlider(title: "CLARIDAD", help: "clarity", value: v(P.clarity))
            ParamSlider(title: "TEXTURA", help: "texture", value: v(P.texture))
            ParamSlider(title: "NITIDEZ", help: "sharpness", value: v(P.sharpness), range: 0...1, format: "%.2f")
            ParamSlider(title: "DEHAZE", help: "dehaze", value: v(P.dehaze))
            ParamSlider(title: L("mask.blur"), help: "maskBlur", value: v(P.localBlur), range: 0...1, format: "%.2f")
            ParamSlider(title: L("mask.density"), help: "maskDensity", value: session.maskDensity(m.id), range: 0...1, format: "%.2f")
        } else {
            Text(L("easy.moreInPro")).font(.system(size: 10)).foregroundStyle(Theme.dim)
        }
        if m.kind.isRaster || m.kind == .radial {
            ParamSlider(title: L("mask.feather"), help: "maskFeather", value: session.maskFeather(m.id), range: 0...1, format: "%.2f")
        }
    }

    private func toggleChip(_ title: String, icon: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 11))
                Text(title).font(.system(size: 10, weight: .medium, design: .monospaced))
            }
            .foregroundStyle(on ? Color.black : Color.white)
            .padding(.horizontal, 9).frame(height: 26)
            .background(chipStyle(on))
        }
    }
}

// MARK: - BORRAR

struct RetouchPanel: View {
    @ObservedObject var session: DevelopSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Picker("", selection: $session.retouchClone) {
                    Text(L("retouch.heal")).tag(false)
                    Text(L("retouch.clone")).tag(true)
                }
                .pickerStyle(.segmented)
                .helpBadge("retouch")
                Text(L(session.retouchClone ? "retouch.cloneHint" : "retouch.healHint"))
                    .font(.system(size: 10)).foregroundStyle(Theme.dim)
                ParamSlider(title: L("mask.brushSize"), help: "brush", value: $session.brushSize, range: 0.01...0.15, format: "%.2f")
                if session.retouchClone {
                    ParamSlider(title: L("retouch.srcX"), help: "cloneSource", value: $session.cloneDX, range: -0.5...0.5)
                    ParamSlider(title: L("retouch.srcY"), help: "cloneSource", value: $session.cloneDY, range: -0.5...0.5)
                }
                HStack(spacing: 10) {
                    Text(String(format: L("retouch.count"), session.params.retouch.count))
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.dim)
                    Spacer()
                    if !session.params.retouch.isEmpty {
                        pillButton(L("retouch.undoLast"), icon: "arrow.uturn.backward") {
                            session.params.retouch.removeLast()
                        }
                        pillButton(L("retouch.clear"), icon: "trash") { session.clearRetouch() }
                    }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
        }
        .firstUseTip("retouch")
    }
}

// MARK: - RECORTE

struct CropPanel: View {
    @ObservedObject var session: DevelopSession
    @AppStorage(SettingsKey.proMode) private var pro = false

    private var ratioIndex: Int { Int(session.params[Geo.ratio].rounded()) }
    private var resizeIndex: Int { Int(session.params[Geo.resize].rounded()) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                ratios
                HStack(spacing: 8) {
                    pillButton(L("crop.rotate"), icon: "rotate.right") {
                        session.params[Geo.rotate] = Double((Int(session.params[Geo.rotate].rounded()) + 1) % 4)
                    }
                    pillButton(L("crop.flip"), icon: "arrow.left.and.right.righttriangle.left.righttriangle.right") {
                        session.params[Geo.flip] = session.params[Geo.flip] > 0.5 ? 0 : 1
                    }
                    if ratioIndex != 0 {
                        pillButton(L("crop.swap"), icon: "arrow.triangle.2.circlepath") {
                            session.params[Geo.ratioSwap] = session.params[Geo.ratioSwap] > 0.5 ? 0 : 1
                        }
                    }
                }
                .padding(.vertical, 4)
                ParamSlider(title: L("crop.straighten"), help: "straighten", value: session.binding(Geo.angle), range: -45...45, format: "%+.1f°")
                ParamSlider(title: L("crop.zoom"), help: "cropZoom", value: session.binding(Geo.zoom), range: 0...3, format: "%.1f")
                if session.params[Geo.zoom] > 0 || ratioIndex != 0 {
                    ParamSlider(title: L("crop.panX"), help: "cropZoom", value: session.binding(Geo.panX))
                    ParamSlider(title: L("crop.panY"), help: "cropZoom", value: session.binding(Geo.panY))
                }
                if pro {
                    ParamSlider(title: L("crop.vert"), help: "perspective", value: session.binding(Geo.vert))
                    ParamSlider(title: L("crop.horiz"), help: "perspective", value: session.binding(Geo.horiz))
                }
                resize
                if !pro { Text(L("easy.moreInPro")).font(.system(size: 10)).foregroundStyle(Theme.dim) }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
        }
        .firstUseTip("crop")
    }

    private var ratios: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(Geo.ratios.enumerated()), id: \.offset) { i, r in
                    Button { session.params[Geo.ratio] = Double(i) } label: {
                        Text(i == 0 ? L("crop.original") : r.name)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(ratioIndex == i ? Color.black : Color.white)
                            .padding(.horizontal, 10).frame(height: 28)
                            .background(chipStyle(ratioIndex == i))
                    }
                }
            }
            .padding(.top, 4)
        }
        .helpBadge("cropRatio")
    }

    private var resize: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("crop.exportSize")).font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.dim)
                .helpBadge("resize")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(Geo.resizeSides.enumerated()), id: \.offset) { i, side in
                        Button { session.params[Geo.resize] = Double(i) } label: {
                            Text(side == 0 ? L("crop.fullSize") : "\(side)")
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(resizeIndex == i ? Color.black : Color.white)
                                .padding(.horizontal, 10).frame(height: 26)
                                .background(chipStyle(resizeIndex == i))
                        }
                    }
                }
            }
        }
        .padding(.top, 4)
    }
}

// MARK: - HIST

struct HistoryPanel: View {
    @ObservedObject var session: DevelopSession
    @AppStorage(SettingsKey.proMode) private var pro = false
    @State private var showPaste = false
    @State private var shareItem: ShareItem?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    pillButton(L("hist.undo"), icon: "arrow.uturn.backward") { session.undo() }
                        .disabled(!session.canUndo).opacity(session.canUndo ? 1 : 0.4)
                    pillButton(L("hist.redo"), icon: "arrow.uturn.forward") { session.redo() }
                        .disabled(!session.canRedo).opacity(session.canRedo ? 1 : 0.4)
                    pillButton(L("hist.saveVersion"), icon: "bookmark", filled: true) { session.saveVersion() }
                        .helpBadge("versions")
                }
                HStack(spacing: 8) {
                    pillButton(L("clip.copy"), icon: "doc.on.doc") { session.copySettings() }
                    pillButton(L("clip.paste"), icon: "doc.on.clipboard") { showPaste = true }
                        .disabled(!SettingsClipboard.hasCopy).opacity(SettingsClipboard.hasCopy ? 1 : 0.4)
                    if pro {
                        pillButton(L("hist.sharePreset"), icon: "square.and.arrow.up") {
                            let name = session.activePreset?.record.name ?? L("hist.myLook")
                            if let url = session.presetFileURL(name: name) { shareItem = ShareItem(url: url) }
                        }
                    }
                }
                .helpBadge("clipboard")
                if session.versions.isEmpty {
                    Text(L("hist.noVersions")).font(.system(size: 11)).foregroundStyle(Theme.dim)
                }
                ForEach(session.versions) { v in
                    HStack {
                        Button { session.restore(v) } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(v.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.white)
                                Text(v.date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.dim)
                            }
                        }
                        Spacer()
                        Button { session.deleteVersion(v) } label: {
                            Image(systemName: "trash").font(.system(size: 13)).foregroundStyle(Theme.dim)
                        }
                    }
                    .padding(8)
                    .background(Theme.panel, in: RoundedRectangle(cornerRadius: 6))
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
        }
        .firstUseTip("history")
        .sheet(isPresented: $showPaste) {
            if let src = SettingsClipboard.copied {
                PasteSettingsSheet(source: src) { groups in session.pasteSettings(groups: groups) }
                    .presentationDetents([.medium])
            }
        }
        .sheet(item: $shareItem) { item in ShareSheet(url: item.url) }
    }
}

/// Elige qué grupos de ajustes pegar (se usa en el revelado y en la librería).
struct PasteSettingsSheet: View {
    let source: DevelopParams
    var onConfirm: (Set<SettingsGroup>) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Set<SettingsGroup> = []

    private var available: [SettingsGroup] {
        let a = SettingsClipboard.available(in: source)
        return SettingsGroup.allCases.filter { a.contains($0) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(available) { g in
                        Toggle(g.name, isOn: Binding(
                            get: { chosen.contains(g) },
                            set: { on in if on { chosen.insert(g) } else { chosen.remove(g) } }))
                    }
                } footer: { Text(L("clip.footer")) }
            }
            .navigationTitle(L("clip.pickTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button(L("presets.cancel")) { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L("clip.paste")) { onConfirm(chosen); dismiss() }.disabled(chosen.isEmpty)
                }
            }
            .onAppear { chosen = SettingsGroup.defaults.intersection(Set(available)) }
        }
        .tint(Theme.amber)
        .preferredColorScheme(.dark)
    }
}
