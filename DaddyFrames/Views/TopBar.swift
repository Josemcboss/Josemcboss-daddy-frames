import SwiftUI
import PhotosUI

struct TopBar: View {
    @ObservedObject var model: CameraModel
    @State private var pickerItem: PhotosPickerItem?

    var body: some View {
        HStack(spacing: 6) {
            if model.caps.hasFlash {
                barButton(systemName: model.flash.symbol, active: model.flash != .off) { model.cycleFlash() }
            }
            barButton(systemName: "grid", active: model.showGrid) { model.showGrid.toggle() }

            Menu {
                Picker("Relación", selection: $model.ratio) {
                    ForEach(FrameRatio.allCases) { Text($0.rawValue).tag($0) }
                }
            } label: {
                Text(model.ratio.rawValue)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color.white)
                    .frame(minWidth: 44, minHeight: 36)
            }

            if model.caps.supportsRAW {
                Button {
                    model.rawEnabled.toggle()
                } label: {
                    Text(model.caps.supportsProRAW ? "ProRAW" : "RAW")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(model.rawEnabled ? Color.black : Color.white)
                        .padding(.horizontal, 8).frame(minHeight: 26)
                        .background(model.rawEnabled ? Theme.amber : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(model.rawEnabled ? Theme.amber : Theme.dim, lineWidth: 1))
                }
                .frame(minHeight: 36)
            }

            Spacer()

            PhotosPicker(selection: $pickerItem, matching: .images) {
                Image(systemName: "photo.badge.plus")
                    .font(.system(size: 16))
                    .foregroundStyle(Color.white)
                    .frame(width: 40, height: 36)
            }
            barButton(systemName: "square.grid.2x2", active: false) { model.showEdits = true }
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

    private func barButton(systemName: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16))
                .foregroundStyle(active ? Theme.amber : Color.white)
                .frame(width: 44, height: 36)
        }
    }
}
