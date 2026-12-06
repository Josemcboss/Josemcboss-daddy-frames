import SwiftUI
import PhotosUI

struct TopBar: View {
    @ObservedObject var model: CameraModel
    @State private var pickerItem: PhotosPickerItem?
    @AppStorage(SettingsKey.proMode) private var pro = false

    var body: some View {
        HStack(spacing: 6) {
            barButton(systemName: model.caps.hasFlash ? model.flash.symbol : "bolt.slash",
                      active: model.caps.hasFlash && model.flash != .off, disabled: !model.caps.hasFlash) {
                if model.caps.hasFlash { model.cycleFlash() } else { model.notify(L("toast.noFlash")) }
            }
            .helpBadge("flash")
            barButton(systemName: "grid", active: model.showGrid) { model.showGrid.toggle() }
                .helpBadge("grid")

            if model.videoMode {
                Text("16:9").font(.system(size: 13, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.dim)
                    .frame(minWidth: 40, minHeight: 36)
                    .onTapGesture { model.notify(L("video.ratioFixed")) }
            } else {
            Menu {
                Picker("Relación", selection: $model.ratio) {
                    ForEach(FrameRatio.allCases) { Text($0.rawValue).tag($0) }
                }
            } label: {
                Text(model.ratio.rawValue)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color.white)
                    .frame(minWidth: 40, minHeight: 36)
            }
            .helpBadge("ratio")
            }

            if pro && !model.videoMode {
                Button {
                    if model.caps.supportsRAW { model.rawEnabled.toggle() } else { model.notify(L("toast.noRaw")) }
                } label: {
                    Text(model.caps.supportsProRAW ? "ProRAW" : "RAW")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(model.rawEnabled ? Color.black : (model.caps.supportsRAW ? Color.white : Theme.dim))
                        .padding(.horizontal, 8).frame(minHeight: 26)
                        .background(model.rawEnabled ? Theme.amber : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(model.rawEnabled ? Theme.amber : Theme.dim, lineWidth: 1))
                }
                .frame(minHeight: 36)
                .helpBadge("raw")
            }

            Spacer()

            PhotosPicker(selection: $pickerItem, matching: .images) {
                Image(systemName: "photo.badge.plus")
                    .font(.system(size: 16))
                    .foregroundStyle(Color.white)
                    .frame(width: 36, height: 36)
            }
            .helpBadge("import")
            Menu {
                Button { model.showEdits = true } label: { Label(L("menu.edits"), systemImage: "square.grid.2x2") }
                Button { model.showMedia = true } label: { Label(L("menu.clips"), systemImage: "film.stack") }
                Button { model.showFileImporter = true } label: { Label(L("menu.importFile"), systemImage: "doc.badge.plus") }
                Button { model.showSettings = true } label: { Label(L("menu.settings"), systemImage: "gearshape") }
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 17)).foregroundStyle(Color.white)
                    .frame(width: 36, height: 36)
            }
            Button { model.openLast() } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 4).fill(Theme.panel)
                    if let thumb = model.lastThumb {
                        Image(uiImage: thumb).resizable().scaledToFill()
                    } else {
                        Image(systemName: "wand.and.stars").font(.system(size: 13)).foregroundStyle(Theme.amber)
                    }
                }
                .frame(width: 30, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.amber, lineWidth: 1))
            }
            .helpBadge("last")
        }
        .padding(.horizontal, 12)
        .frame(height: 48)
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    model.importPhoto(data)
                }
                pickerItem = nil
            }
        }
    }

    private func barButton(systemName: String, active: Bool, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16))
                .foregroundStyle(disabled ? Theme.dim : (active ? Theme.amber : Color.white))
                .frame(width: 38, height: 36)
        }
    }
}
