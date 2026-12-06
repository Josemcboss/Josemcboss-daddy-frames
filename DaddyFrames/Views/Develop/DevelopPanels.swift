import SwiftUI

enum DevTab: String, CaseIterable, Identifiable {
    case auto = "AUTO", looks = "LOOKS", presets = "PRESETS", light = "LUZ", color = "COLOR", curves = "CURVAS",
         crop = "RECORTE", effects = "EFECTOS", finish = "MARCO", masks = "MÁSCARAS", retouch = "BORRAR", history = "HIST"
    var id: String { rawValue }
    var helpTopic: String {
        switch self {
        case .auto: return "auto"
        case .crop: return "crop"
        case .masks: return "masks"
        case .retouch: return "retouch"
        case .history: return "history"
        case .looks: return "looks"
        case .presets: return "presets"
        case .light: return "exposure"
        case .color: return "hsl"
        case .curves: return "curves"
        case .effects: return "grain"
        case .finish: return "frames"
        }
    }
}

struct LooksPanel: View {
    @ObservedObject var session: DevelopSession

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(FilmLooks.all) { look in
                    let selected = (session.params.lookID ?? "none") == look.id
                    Button { session.apply(look) } label: {
                        VStack(spacing: 6) {
                            ZStack {
                                Theme.panel
                                if let img = session.lookThumbs[look.id] {
                                    Image(uiImage: img).resizable().scaledToFill()
                                }
                            }
                            .frame(width: 78, height: 98)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(selected ? Theme.amber : Color.clear, lineWidth: 2))
                            Text(look.name)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(selected ? Theme.amber : Color.white)
                                .lineLimit(1)
                                .frame(width: 78)
                        }
                    }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
        }
    }
}

struct LightPanel: View {
    @ObservedObject var session: DevelopSession
    @AppStorage(SettingsKey.proMode) private var pro = false

    var body: some View {
        ScrollView {
            VStack(spacing: 2) {
                ParamSlider(title: "EXPOSICIÓN", help: "exposure", value: session.binding(P.exposure), range: -2...2)
                ParamSlider(title: "TONE FUSION", help: "toneFusion", value: session.binding(P.toneFusion), range: 0...1, format: "%.2f")
                ParamSlider(title: "CONTRASTE", help: "contrast", value: session.binding(P.contrast))
                if pro {
                    ParamSlider(title: "ALTAS LUCES", help: "highlights", value: session.binding(P.highlights))
                    ParamSlider(title: "SOMBRAS", help: "shadows", value: session.binding(P.shadows))
                    ParamSlider(title: "BLANCOS", help: "whites", value: session.binding(P.whites))
                    ParamSlider(title: "NEGROS", help: "blacks", value: session.binding(P.blacks))
                    ParamSlider(title: "TEXTURA", help: "texture", value: session.binding(P.texture))
                    ParamSlider(title: "CLARIDAD", help: "clarity", value: session.binding(P.clarity))
                    ParamSlider(title: "DEHAZE", help: "dehaze", value: session.binding(P.dehaze))
                }
                ParamSlider(title: "FADE", help: "fade", value: session.binding(P.fade), range: 0...1)
                ParamSlider(title: "TEMPERATURA", help: "temp", value: session.binding(P.temp))
                ParamSlider(title: "TINTE", help: "tint", value: session.binding(P.tint))
                if !pro { Text(L("easy.moreInPro")).font(.system(size: 10)).foregroundStyle(Theme.dim).padding(.top, 4) }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
        }
    }
}

enum ColorMode: String, CaseIterable, Identifiable {
    case mixer = "Mezclador", grading = "Grading", calibration = "Calibración"
    var id: String { rawValue }
}

struct ColorPanel: View {
    @ObservedObject var session: DevelopSession
    @AppStorage(SettingsKey.proMode) private var pro = false
    @State private var mode: ColorMode = .mixer
    @State private var band = 0
    @State private var zone = 0

    private let bandColors: [Color] = [
        .red, .orange, .yellow, .green, .cyan, .blue, .purple, .pink
    ]
    private let zones = [("s", "Sombras"), ("m", "Medios"), ("h", "Altas")]

    var body: some View {
        VStack(spacing: 4) {
            if pro {
                Picker("", selection: $mode) {
                    ForEach(ColorMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 14).padding(.top, 8)
            }

            ScrollView {
                VStack(spacing: 2) {
                    if !pro {
                        ParamSlider(title: "SATURACIÓN", help: "saturation", value: session.binding(P.saturation))
                        ParamSlider(title: "VIBRANCE", help: "vibrance", value: session.binding(P.vibrance))
                        Text(L("easy.moreInPro")).font(.system(size: 10)).foregroundStyle(Theme.dim).padding(.top, 4)
                    } else {
                    switch mode {
                    case .mixer: mixer
                    case .grading: grading
                    case .calibration: calibration
                    }
                    }
                }
                .padding(.horizontal, 14).padding(.bottom, 8)
            }
        }
    }

    @ViewBuilder private var mixer: some View {
        ParamSlider(title: "SATURACIÓN", help: "saturation", value: session.binding(P.saturation))
        ParamSlider(title: "VIBRANCE", help: "vibrance", value: session.binding(P.vibrance))
        HStack(spacing: 12) {
            ForEach(0..<8, id: \.self) { i in
                Button { band = i } label: {
                    Circle().fill(bandColors[i])
                        .frame(width: 26, height: 26)
                        .overlay(Circle().stroke(Color.white, lineWidth: band == i ? 2.5 : 0))
                        .opacity(band == i ? 1 : 0.55)
                }
            }
        }
        .padding(.vertical, 6)
        let key = P.bands[band]
        ParamSlider(title: "TONO", help: "hsl", value: session.binding(P.hsl(key, "h")))
        ParamSlider(title: "SATURACIÓN", help: "saturation", value: session.binding(P.hsl(key, "s")))
        ParamSlider(title: "LUMINANCIA", value: session.binding(P.hsl(key, "l")))
    }

    @ViewBuilder private var grading: some View {
        Picker("", selection: $zone) {
            ForEach(0..<3, id: \.self) { Text(zones[$0].1).tag($0) }
        }
        .pickerStyle(.segmented)
        .padding(.vertical, 4)
        let z = zones[zone].0
        HStack {
            Circle()
                .fill(Color(hue: session.params[P.grade(z, "hue")], saturation: max(session.params[P.grade(z, "sat")], 0.05), brightness: 1))
                .frame(width: 18, height: 18)
            ParamSlider(title: "TONO", help: "grading", value: session.binding(P.grade(z, "hue")), range: 0...1, format: "%.2f")
        }
        ParamSlider(title: "SATURACIÓN", help: "saturation", value: session.binding(P.grade(z, "sat")), range: 0...1, format: "%.2f")
        ParamSlider(title: "LUMINANCIA", value: session.binding(P.grade(z, "lum")))
    }

    @ViewBuilder private var calibration: some View {
        ParamSlider(title: "TINTE SOMBRAS", help: "calibration", value: session.binding(P.calShadowTint))
        ParamSlider(title: "ROJO · TONO", value: session.binding(P.cal("r", "hue")))
        ParamSlider(title: "ROJO · SAT", value: session.binding(P.cal("r", "sat")))
        ParamSlider(title: "VERDE · TONO", value: session.binding(P.cal("g", "hue")))
        ParamSlider(title: "VERDE · SAT", value: session.binding(P.cal("g", "sat")))
        ParamSlider(title: "AZUL · TONO", value: session.binding(P.cal("b", "hue")))
        ParamSlider(title: "AZUL · SAT", value: session.binding(P.cal("b", "sat")))
    }
}

struct CurvesPanel: View {
    @ObservedObject var session: DevelopSession
    @State private var channel = 0
    private let channels = [("rgb", "RGB", Color.white), ("r", "R", Color.red), ("g", "G", Color.green), ("b", "B", Color.blue)]

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            CurveEditor(points: session.curveBinding(channels[channel].0), color: channels[channel].2)
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            VStack(spacing: 8) {
                Picker("", selection: $channel) {
                    ForEach(0..<4, id: \.self) { Text(channels[$0].1).tag($0) }
                }
                .pickerStyle(.segmented)
                Text("Toca para añadir un punto, arrastra para mover. Saca un punto fuera del cuadro para quitarlo.")
                    .font(.system(size: 10)).foregroundStyle(Theme.dim)
                Button("Reiniciar curva") { session.params.curves[channels[channel].0] = nil }
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.amber)
                Spacer(minLength: 0)
            }
        }
        .padding(14)
    }
}

struct EffectsPanel: View {
    @ObservedObject var session: DevelopSession
    @AppStorage(SettingsKey.proMode) private var pro = false

    var body: some View {
        ScrollView {
            VStack(spacing: 2) {
                ParamSlider(title: "GRANO", help: "grain", value: session.binding(P.grainAmount), range: 0...1, format: "%.2f")
                if pro { ParamSlider(title: "NITIDEZ", help: "sharpness", value: session.binding(P.sharpness), range: 0...1, format: "%.2f") }
                if pro { ParamSlider(title: "REDUCC. RUIDO", help: "noise", value: session.binding(P.noiseReduction), range: 0...1, format: "%.2f") }
                if pro { ParamSlider(title: "TAMAÑO GRANO", help: "grainSize", value: session.binding(P.grainSize), range: 0...1, format: "%.2f") }
                ParamSlider(title: "HALACIÓN", help: "halation", value: session.binding(P.halation), range: 0...1, format: "%.2f")
                ParamSlider(title: "GLOW", help: "glow", value: session.binding(P.glow), range: 0...1, format: "%.2f")
                ParamSlider(title: "LIGHT LEAK", help: "leak", value: session.binding(P.leakAmount), range: 0...1, format: "%.2f")
                if pro {
                ParamSlider(title: "LEAK · TIPO", help: "leakType", value: session.binding(P.leakVariant), range: 0...3, step: 1, format: "%.0f")
                ParamSlider(title: "RAYONES", help: "scratches", value: session.binding(P.scratches), range: 0...1, format: "%.2f")
                ParamSlider(title: "POLVO", help: "dust", value: session.binding(P.dust), range: 0...1, format: "%.2f")
                ParamSlider(title: "MOTION BLUR", help: "motion", value: session.binding(P.motion), range: 0...1, format: "%.2f")
                }
                ParamSlider(title: "VIÑETA", help: "vignette", value: session.binding(P.vignette), range: 0...1, format: "%.2f")
                ParamSlider(title: L("bokeh.title"), help: "bokeh",
                            value: Binding(get: { session.params[P.bokehAmount] }, set: { session.setBokeh($0) }),
                            range: 0...1, format: "%.2f")
                if !pro { Text(L("easy.moreInPro")).font(.system(size: 10)).foregroundStyle(Theme.dim).padding(.top, 4) }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
        }
    }
}
