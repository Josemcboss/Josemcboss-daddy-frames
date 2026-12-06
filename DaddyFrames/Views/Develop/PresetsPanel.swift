import SwiftUI
import UniformTypeIdentifiers

struct PresetsPanel: View {
    @ObservedObject var session: DevelopSession
    @ObservedObject private var library = PresetLibrary.shared
    @AppStorage(SettingsKey.proMode) private var pro = false

    @State private var filter = Self.all
    @State private var showImporter = false
    @State private var shareItem: ShareItem?
    @State private var showNameAlert = false
    @State private var presetName = ""
    @State private var moving: PresetRecord?
    @State private var newCollection = ""
    @State private var movingNew = false

    private static let all = "__all"
    private static let favorites = "__fav"

    private var filtered: [PresetRecord] {
        switch filter {
        case Self.all: return library.presets
        case Self.favorites: return library.presets.filter(\.favorite)
        default: return library.presets.filter { $0.collection == filter }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                chips
                if library.presets.isEmpty {
                    Text(L("presets.empty"))
                        .font(.system(size: 13)).foregroundStyle(Theme.dim)
                        .padding(.horizontal, 14)
                } else {
                    thumbnails
                }
                adaptiveRow
                if let a = session.activePreset { amountRow(a) }
                if pro { proActions }
            }
            .padding(.vertical, 10)
        }
        .onAppear { TipCenter.shared.request("presets") }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task {
                let text = await library.importURLs(urls)
                session.flash(text, seconds: 3.5)
            }
        }
        .sheet(item: $shareItem) { item in ShareSheet(url: item.url) }
        .alert(L("presets.saveTitle"), isPresented: $showNameAlert) {
            TextField(L("presets.namePlaceholder"), text: $presetName)
            Button(L("presets.save")) { session.saveCurrentAsPreset(name: presetName) }
            Button(L("presets.cancel"), role: .cancel) {}
        }
        .alert(L("presets.newCollection"), isPresented: $movingNew) {
            TextField(L("presets.collectionName"), text: $newCollection)
            Button(L("presets.save")) {
                if let m = moving, !newCollection.trimmingCharacters(in: .whitespaces).isEmpty {
                    library.move(m.id, to: newCollection.trimmingCharacters(in: .whitespaces))
                }
                moving = nil; newCollection = ""; movingNew = false
            }
            Button(L("presets.cancel"), role: .cancel) { moving = nil; newCollection = ""; movingNew = false }
        }
    }

    // MARK: Piezas

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button { showImporter = true } label: {
                    Label(L("presets.import"), systemImage: "square.and.arrow.down")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 10).frame(height: 28)
                        .background(Theme.amber, in: Capsule())
                }
                .helpBadge("presetImport")
                chip(L("presets.all"), Self.all)
                chip("♥", Self.favorites)
                if pro {
                    ForEach(library.collections, id: \.self) { chip($0, $0) }
                }
            }
            .padding(.horizontal, 14).padding(.top, 4)
        }
        .helpBadge(pro ? "presetCollections" : "presets")
    }

    private func chip(_ title: String, _ key: String) -> some View {
        Button { filter = key } label: {
            Text(title)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(filter == key ? Color.black : Color.white)
                .padding(.horizontal, 10).frame(height: 28)
                .background(filter == key ? Color.white : Theme.panel, in: Capsule())
        }
    }

    private var thumbnails: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 10) {
                ForEach(filtered) { r in
                    let selected = session.activePreset?.record.id == r.id
                    Button { session.applyPreset(r) } label: {
                        VStack(spacing: 6) {
                            ZStack(alignment: .topLeading) {
                                ZStack {
                                    Theme.panel
                                    if let img = session.presetThumbs[r.id] {
                                        Image(uiImage: img).resizable().scaledToFill()
                                    }
                                }
                                .frame(width: 78, height: 98)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(selected ? Theme.amber : Color.clear, lineWidth: 2))
                                if !r.warnings.isEmpty {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.system(size: 10)).foregroundStyle(Theme.amber)
                                        .padding(4)
                                }
                                if r.favorite {
                                    Image(systemName: "heart.fill")
                                        .font(.system(size: 10)).foregroundStyle(Color.white)
                                        .padding(4)
                                        .frame(width: 78, height: 98, alignment: .topTrailing)
                                }
                            }
                            Text(r.name)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(selected ? Theme.amber : Color.white)
                                .lineLimit(1)
                                .frame(width: 78)
                        }
                    }
                    .onAppear { session.ensurePresetThumb(r) }
                    .contextMenu { menu(for: r) }
                }
            }
            .padding(.horizontal, 14)
        }
    }

    @ViewBuilder private func menu(for r: PresetRecord) -> some View {
        Button { library.toggleFavorite(r.id) } label: {
            Label(r.favorite ? L("presets.unfav") : L("presets.fav"), systemImage: r.favorite ? "heart.slash" : "heart")
        }
        Button {
            if let url = PresetFile.write(r) { shareItem = ShareItem(url: url) }
        } label: { Label(L("presets.shareFile"), systemImage: "square.and.arrow.up.on.square") }
        if pro {
            Menu {
                ForEach(library.collections, id: \.self) { c in
                    Button(c) { library.move(r.id, to: c) }
                }
                Button(L("presets.newCollection")) { moving = r; newCollection = ""; movingNew = true }
            } label: { Label(L("presets.move"), systemImage: "folder") }
            Button {
                let p = PresetMerge.apply(r, to: DevelopParams(), amount: 1)
                if let url = session.exportXMP(name: r.name, params: p, includeExtras: true) { shareItem = ShareItem(url: url) }
            } label: { Label(L("presets.exportXMP"), systemImage: "square.and.arrow.up") }
        }
        if !BuiltInPresets.isBuiltIn(r.id) {
        Button(role: .destructive) {
            if session.activePreset?.record.id == r.id { session.removePreset() }
            library.delete(r.id)
        } label: { Label(L("presets.delete"), systemImage: "trash") }
        }
    }

    private var adaptiveRow: some View {
        Toggle(isOn: $session.adaptive) {
            Text(L("presets.adaptive")).font(.system(size: 11, weight: .medium, design: .monospaced))
        }
        .tint(Theme.amber)
        .padding(.horizontal, 14)
        .helpBadge("adaptive")
    }

    private func amountRow(_ a: DevelopSession.ActivePreset) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                ParamSlider(
                    title: L("presets.amount"), help: "presetAmount",
                    value: Binding(get: { a.amount * 100 }, set: { session.setPresetAmount($0 / 100) }),
                    range: 0...100, format: "%.0f%%")
                Button { session.removePreset() } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.dim)
                }
            }
            if let w = a.record.warnings.first {
                Text("⚠︎ " + w)
                    .font(.system(size: 10)).foregroundStyle(Theme.amber)
            }
        }
        .padding(.horizontal, 14)
    }

    private var proActions: some View {
        HStack(spacing: 10) {
            Button { presetName = ""; showNameAlert = true } label: {
                Text(L("presets.saveCurrent"))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.amber)
                    .padding(.horizontal, 10).frame(height: 28)
                    .overlay(Capsule().stroke(Theme.amber, lineWidth: 1))
            }
            Menu {
                Button(L("presets.exportLR")) { shareCurrent(extras: false) }
                Button(L("presets.exportDF")) { shareCurrent(extras: true) }
            } label: {
                Text(L("presets.exportCurrent"))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.amber)
                    .padding(.horizontal, 10).frame(height: 28)
                    .overlay(Capsule().stroke(Theme.amber, lineWidth: 1))
            }
            .helpBadge("presetExport")
        }
        .padding(.horizontal, 14)
    }

    private func shareCurrent(extras: Bool) {
        let name = session.activePreset?.record.name ?? "Mi look"
        if let url = session.exportXMP(name: name, params: session.params, includeExtras: extras) {
            shareItem = ShareItem(url: url)
        }
    }
}
