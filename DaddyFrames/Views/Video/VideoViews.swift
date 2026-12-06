import SwiftUI

/// Interruptor FOTO | VIDEO.
struct ModeSwitch: View {
    @ObservedObject var model: CameraModel

    var body: some View {
        HStack(spacing: 0) {
            seg(L("mode.photo"), on: !model.videoMode) { model.setVideoMode(false) }
            seg(L("mode.video"), on: model.videoMode) { model.setVideoMode(true) }
        }
        .padding(2)
        .background(Theme.panel, in: Capsule())
        .helpBadge("videoMode")
        .opacity(model.isRecording ? 0.4 : 1)
        .disabled(model.isRecording)
    }

    private func seg(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(on ? Color.black : Color.white)
                .padding(.horizontal, 14).frame(height: 26)
                .background(on ? Theme.amber : Color.clear, in: Capsule())
        }
    }
}

/// Resolución, fps, códec, audio y micrófono.
struct VideoChips: View {
    @ObservedObject var model: CameraModel
    @AppStorage(SettingsKey.proMode) private var pro = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                // Resolución
                ForEach(VideoSettings.heights, id: \.self) { h in
                    let ok = model.videoCaps.heights.contains(h)
                    chip(h == 2160 ? "4K" : "1080p", on: model.videoSettings.height == h, dim: !ok) {
                        if ok { model.changeVideo { $0.height = h } } else { model.notify(L("video.noRes")) }
                    }
                }
                // Fotogramas por segundo
                ForEach(VideoSettings.fpsOptions, id: \.self) { f in
                    let ok = model.videoCaps.fps(for: model.videoSettings.height).contains(f)
                    chip("\(f)", on: model.videoSettings.fps == f, dim: !ok) {
                        if ok { model.changeVideo { $0.fps = f } } else { model.notify(L("video.noFps")) }
                    }
                }
                if pro {
                    ForEach(VideoCodec.allCases) { c in
                        let ok = model.videoCaps.codecs.contains(c)
                        chip(c.label, on: model.videoSettings.codec == c, dim: !ok) {
                            if ok { model.changeVideo { $0.codec = c } } else { model.notify(L("video.noCodec")) }
                        }
                    }
                    chip(model.videoSettings.pcmAudio ? "PCM" : "AAC", on: model.videoSettings.pcmAudio, dim: !model.videoCaps.hasAudio) {
                        if model.videoCaps.hasAudio { model.changeVideo { $0.pcmAudio.toggle() } } else { model.notify(L("video.noMic")) }
                    }
                    if model.videoCaps.mics.count > 1 {
                        Menu {
                            ForEach(model.videoCaps.mics) { m in
                                Button { model.selectMic(m.id) } label: {
                                    Label(m.name, systemImage: model.videoCaps.selectedMic == m.id ? "checkmark" : "mic")
                                }
                            }
                        } label: { chipLabel("MIC", on: false, dim: false) }
                    }
                    chip(model.videoSettings.landscape ? "16:9" : "9:16", on: false, dim: false) {
                        model.changeVideo { $0.landscape.toggle() }
                    }
                }
            }
            .padding(.horizontal, 2)
        }
        .frame(height: 30)
        .helpBadge("videoSettings")
    }

    private func chip(_ title: String, on: Bool, dim: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { chipLabel(title, on: on, dim: dim) }
    }

    private func chipLabel(_ title: String, on: Bool, dim: Bool) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .bold, design: .monospaced))
            .foregroundStyle(on ? Color.black : (dim ? Theme.dim.opacity(0.6) : Color.white))
            .padding(.horizontal, 9).frame(height: 26)
            .background(on ? Theme.amber : Theme.panel, in: Capsule())
    }
}

/// Botón de grabar.
struct RecordButton: View {
    @ObservedObject var model: CameraModel

    var body: some View {
        Button { model.toggleRecord() } label: {
            ZStack {
                Circle().stroke(.white, lineWidth: 3).frame(width: 74, height: 74)
                RoundedRectangle(cornerRadius: model.isRecording ? 6 : 30)
                    .fill(Color.red)
                    .frame(width: model.isRecording ? 30 : 60, height: model.isRecording ? 30 : 60)
            }
            .animation(.easeInOut(duration: 0.15), value: model.isRecording)
        }
    }
}

/// Timecode, medidor de audio, batería y espacio. Se oculta deslizando.
struct VideoHUD: View {
    @ObservedObject var model: CameraModel

    var body: some View {
        let s = model.recStatus
        VStack {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Circle().fill(model.isRecording ? Color.red : Theme.dim).frame(width: 9, height: 9)
                        Text(VideoSettings.timecode(s.seconds, fps: model.videoSettings.fps))
                            .font(.system(size: 17, weight: .bold, design: .monospaced))
                    }
                    Text("\(model.videoSettings.height == 2160 ? "4K" : "1080p") · \(model.videoSettings.fps) · \(model.videoSettings.codec.label)")
                        .font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.dim)
                    if model.manualMode {
                        Text(String(format: L("video.shutterAngle"), Int(model.videoSettings.shutterAngle)))
                            .font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.amber)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(s.battery >= 0 ? "\(s.battery)%" : "—")
                    Text(String(format: "%.1f GB", s.freeGB))
                }
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
            }
            .padding(10)
            Spacer()
            VUMeter(level: s.level, active: model.videoCaps.hasAudio)
                .padding(.horizontal, 12).padding(.bottom, 26)
        }
        .foregroundStyle(Color.white)
        .shadow(color: .black.opacity(0.7), radius: 2)
        .allowsHitTesting(false)
    }
}

struct VUMeter: View {
    let level: Float
    let active: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: active ? "mic.fill" : "mic.slash.fill").font(.system(size: 10))
                .foregroundStyle(active ? Color.white : Theme.dim)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.18))
                    Capsule()
                        .fill(level > 0.92 ? Color.red : (level > 0.75 ? Theme.amber : Color.green))
                        .frame(width: max(geo.size.width * CGFloat(level), 3))
                }
            }
            .frame(height: 5)
        }
        .frame(maxWidth: 200, alignment: .leading)
    }
}

/// Ángulo de obturador en lugar del tiempo de exposición (modo manual en video).
struct ShutterAngleRow: View {
    @ObservedObject var model: CameraModel

    var body: some View {
        HStack(spacing: 8) {
            Text("ÁNGULO").font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.dim).frame(width: 56, alignment: .leading)
                .helpBadge("shutterAngle")
            Slider(value: Binding(get: { model.videoSettings.shutterAngle },
                                  set: { model.videoSettings.shutterAngle = $0; model.manualChanged() }),
                   in: 45...360, step: 5)
                .tint(Theme.amber)
            Text("\(Int(model.videoSettings.shutterAngle))° · 1/\(Int((1 / model.videoSettings.shutterSeconds).rounded()))")
                .font(.system(size: 12, design: .monospaced)).frame(width: 82, alignment: .trailing)
        }
    }
}
