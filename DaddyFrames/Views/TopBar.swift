import SwiftUI

struct TopBar: View {
    @ObservedObject var model: CameraModel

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

            Text("POINT · SHOOT · DEVELOP")
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.dim)
        }
        .padding(.horizontal, 12)
        .frame(height: 48)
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
