import SwiftUI

/// Pestaña MARCO: marcos y sello de fecha. Solo escribe parámetros en la edición.
struct FinishPanel: View {
    @ObservedObject var session: DevelopSession
    @AppStorage(SettingsKey.proMode) private var pro = false

    private var style: FrameStyle { FrameStyle(rawValue: Int(session.params[P.frameStyle].rounded())) ?? .none }

    private func intBinding(_ key: String) -> Binding<Int> {
        Binding(get: { Int(session.params[key].rounded()) }, set: { session.params[key] = Double($0) })
    }

    private func boolBinding(_ key: String) -> Binding<Bool> {
        Binding(get: { session.params[key] > 0.5 }, set: { session.params[key] = $0 ? 1 : 0 })
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                styles
                if style != .none {
                    ParamSlider(title: L("finish.size"), help: "frameSize", value: session.binding(P.frameSize))
                }
                if style == .specs {
                    Text(session.engine?.info.specsLines.joined(separator: "\n") ?? "")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.dim)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if pro {
                        Toggle(L("finish.dark"), isOn: boolBinding(P.frameDark))
                            .font(.system(size: 11, design: .monospaced))
                            .tint(Theme.amber)
                    }
                }
                Divider().overlay(Theme.panel)
                stamp
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
        }
        .firstUseTip("frames")
    }

    private var styles: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(FrameStyle.allCases) { s in
                    Button { session.params[P.frameStyle] = Double(s.rawValue) } label: {
                        VStack(spacing: 5) {
                            FrameChip(style: s, selected: s == style)
                            Text(s.name)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(s == style ? Theme.amber : Color.white)
                                .lineLimit(1)
                        }
                        .frame(width: 58)
                    }
                }
            }
            .padding(.top, 8).padding(.bottom, 2)
        }
        .helpBadge("frames")
    }

    @ViewBuilder private var stamp: some View {
        Toggle(L("finish.stamp"), isOn: boolBinding(P.stampOn))
            .font(.system(size: 11, weight: .bold, design: .monospaced))
            .tint(Theme.amber)
            .helpBadge("stamp")
        if session.params[P.stampOn] > 0.5 {
            if let date = session.engine?.info.date {
                Text(FrameRenderer.stampText(date, format: Int(session.params[P.stampFormat].rounded())))
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(FrameRenderer.stampColors[min(max(Int(session.params[P.stampColor].rounded()), 0), 3)].swiftUI)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Picker("", selection: intBinding(P.stampFormat)) {
                Text("'24 12 06").tag(0)
                Text("06 12 '24").tag(1)
                Text("2024.12.06").tag(2)
            }
            .pickerStyle(.segmented)
            HStack(spacing: 14) {
                ForEach(0..<4, id: \.self) { i in
                    Button { session.params[P.stampColor] = Double(i) } label: {
                        Circle().fill(FrameRenderer.stampColors[i].swiftUI)
                            .frame(width: 24, height: 24)
                            .overlay(Circle().stroke(Color.white, lineWidth: intBinding(P.stampColor).wrappedValue == i ? 2.5 : 0))
                            .opacity(intBinding(P.stampColor).wrappedValue == i ? 1 : 0.55)
                    }
                }
                Spacer()
            }
            if pro {
                Picker("", selection: intBinding(P.stampPos)) {
                    Text(L("finish.pos.br")).tag(0)
                    Text(L("finish.pos.bl")).tag(1)
                    Text(L("finish.pos.tr")).tag(2)
                    Text(L("finish.pos.tl")).tag(3)
                }
                .pickerStyle(.segmented)
                ParamSlider(title: L("finish.stampSize"), value: session.binding(P.stampSize))
            } else {
                Text(L("easy.moreInPro")).font(.system(size: 10)).foregroundStyle(Theme.dim)
            }
        }
    }
}

private extension UIColor {
    var swiftUI: Color { Color(self) }
}

/// Dibujo esquemático de un marco (borde + foto) para elegirlo.
struct FrameChip: View {
    let style: FrameStyle
    let selected: Bool

    var body: some View {
        let ins = FrameRenderer.insets(style, short: 60, size: 0)
        let fill: Color = {
            switch style {
            case .none: return Theme.panel
            case .plain, .white, .specs: return Color(white: 0.95)
            case .paper: return Color(red: 0.93, green: 0.89, blue: 0.8)
            case .black: return Color(white: 0.03)
            case .negative: return Color(red: 0.12, green: 0.09, blue: 0.07)
            }
        }()
        ZStack {
            Rectangle().fill(fill)
            Rectangle().fill(Color(white: 0.35))
                .padding(EdgeInsets(top: ins.top, leading: ins.left, bottom: ins.bottom, trailing: ins.right))
        }
        .frame(width: 52, height: 66)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(selected ? Theme.amber : Theme.dim.opacity(0.4), lineWidth: selected ? 2 : 1))
    }
}
