import SwiftUI

struct BottomBar: View {
    @ObservedObject var model: CameraModel
    @AppStorage(SettingsKey.proMode) private var pro = false

    var body: some View {
        VStack(spacing: 10) {
            if model.caps.lensStops.count > 1 {
                HStack(spacing: 10) {
                    ForEach(model.caps.lensStops) { stop in
                        let selected = abs(model.displayZoom - stop.displayZoom) < 0.08
                        Button { model.selectLens(stop) } label: {
                            Text(stop.label + (selected ? "×" : ""))
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(selected ? Theme.amber : Color.white)
                                .frame(width: 36, height: 36)
                                .background(Color.black.opacity(0.5), in: Circle())
                        }
                    }
                }
                .helpBadge("lens")
            }

            if model.videoMode { VideoChips(model: model) }

            evRow

            if model.manualMode && pro { manualPanel }

            ModeSwitch(model: model)

            HStack {
                if pro {
                    Button { model.toggleManual() } label: {
                        Text("M")
                            .font(.system(size: 16, weight: .bold, design: .monospaced))
                            .foregroundStyle(model.manualMode ? Color.black : Color.white)
                            .frame(width: 44, height: 44)
                            .background(model.manualMode ? Theme.amber : Theme.panel, in: Circle())
                    }
                    .helpBadge("manual")
                    .frame(maxWidth: .infinity)
                } else {
                    Color.clear.frame(width: 44, height: 44).frame(maxWidth: .infinity)
                }

                Group {
                    if model.videoMode {
                        RecordButton(model: model)
                    } else {
                        Button { model.capture() } label: {
                            ZStack {
                                Circle().stroke(.white, lineWidth: 3).frame(width: 74, height: 74)
                                Circle().fill(.white).frame(width: 60, height: 60)
                                    .scaleEffect(model.isCapturing ? 0.85 : 1)
                            }
                        }
                        .disabled(model.isCapturing)
                    }
                }
                .frame(maxWidth: .infinity)

                Button { model.flipCamera() } label: {
                    Image(systemName: "arrow.triangle.2.circlepath.camera")
                        .font(.system(size: 18))
                        .foregroundStyle(model.videoMode ? Theme.dim : Color.white)
                        .frame(width: 44, height: 44)
                        .background(Theme.panel, in: Circle())
                }
                .helpBadge("flip")
                .frame(maxWidth: .infinity)
            }
            .padding(.bottom, 6)
        }
        .onChange(of: pro) { _, isPro in
            if !isPro && model.manualMode { model.toggleManual() }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var evRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "plusminus.circle").foregroundStyle(Theme.dim)
            Slider(
                value: Binding(get: { Double(model.ev) }, set: { model.setEV(Float($0)) }),
                in: Double(model.caps.minEV)...Double(max(model.caps.maxEV, model.caps.minEV + 0.1))
            )
            .tint(Theme.amber)
            .disabled(model.manualMode)
            Text(String(format: "%+.1f", Double(model.ev)))
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Color.white)
                .frame(width: 40, alignment: .trailing)
            Button { model.setEV(0) } label: {
                Text("0").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(Theme.dim)
            }
            .disabled(model.manualMode)
        }
        .opacity(model.manualMode ? 0.4 : 1)
        .helpBadge("ev")
    }

    private var isoRange: ClosedRange<Float> {
        let lo = model.videoMode ? model.videoCaps.minISO : model.caps.minISO
        let hi = model.videoMode ? model.videoCaps.maxISO : model.caps.maxISO
        return lo...max(hi, lo + 1)
    }

    private var manualPanel: some View {
        VStack(spacing: 6) {
            if model.videoMode {
                ShutterAngleRow(model: model)
            } else {
            HStack(spacing: 8) {
                Text("SHUTTER").font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.dim).frame(width: 56, alignment: .leading)
                    .helpBadge("shutter")
                Slider(value: Binding(get: { model.shutterSlider }, set: { model.shutterSlider = $0; model.manualChanged() }), in: 0...1)
                    .tint(Theme.amber)
                Text(model.shutterLabel).font(.system(size: 12, design: .monospaced)).frame(width: 64, alignment: .trailing)
            }
            }
            HStack(spacing: 8) {
                Text("ISO").font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.dim).frame(width: 56, alignment: .leading)
                    .helpBadge("iso")
                Slider(value: Binding(get: { Double(model.iso) }, set: { model.iso = Float($0); model.manualChanged() }),
                       in: Double(isoRange.lowerBound)...Double(isoRange.upperBound))
                    .tint(Theme.amber)
                Text("\(Int(model.iso))").font(.system(size: 12, design: .monospaced)).frame(width: 64, alignment: .trailing)
            }
        }
    }
}
