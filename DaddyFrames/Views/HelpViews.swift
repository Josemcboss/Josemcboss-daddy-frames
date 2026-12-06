import SwiftUI

struct HelpTopic: Identifiable { let id: String }

private struct ShowHelpKey: EnvironmentKey {
    static let defaultValue: (String) -> Void = { _ in }
}

extension EnvironmentValues {
    var showHelp: (String) -> Void {
        get { self[ShowHelpKey.self] }
        set { self[ShowHelpKey.self] = newValue }
    }
}

/// Botón "?" pequeño en la esquina de un control; abre su tarjeta de ayuda.
struct HelpBadge: ViewModifier {
    let topic: String
    @AppStorage(SettingsKey.helpBadges) private var on = true
    @Environment(\.showHelp) private var showHelp

    func body(content: Content) -> some View {
        content.overlay(alignment: .topTrailing) {
            if on {
                Button { showHelp(topic) } label: {
                    Text("?")
                        .font(.system(size: 8, weight: .heavy))
                        .foregroundStyle(Color.black)
                        .frame(width: 13, height: 13)
                        .background(Theme.amber, in: Circle())
                        .padding(4)
                        .contentShape(Rectangle())
                }
                .offset(x: 5, y: -5)
            }
        }
    }
}

extension View {
    func helpBadge(_ topic: String) -> some View { modifier(HelpBadge(topic: topic)) }

    /// Aviso de primer uso para esta función.
    func firstUseTip(_ topic: String) -> some View {
        onAppear { TipCenter.shared.request(topic) }
    }

    /// Presenta tarjetas de ayuda desde esta vista raíz.
    func helpHost() -> some View { modifier(HelpHost()) }
}

struct HelpHost: ViewModifier {
    @State private var topic: HelpTopic?

    func body(content: Content) -> some View {
        content
            .environment(\.showHelp, { topic = HelpTopic(id: $0) })
            .sheet(item: $topic) { t in
                HelpCard(topic: t.id)
                    .presentationDetents([.height(300)])
                    .presentationDragIndicator(.visible)
            }
            .overlay(alignment: .top) { TipBanner() }
    }
}

struct HelpCard: View {
    let topic: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("help.\(topic).title"))
                .font(.system(size: 20, weight: .bold))
            section(L("help.whatLabel"), L("help.\(topic).what"))
            section(L("help.whenLabel"), L("help.\(topic).when"))
            Spacer(minLength: 0)
            Button { dismiss() } label: {
                Text(L("help.close"))
                    .font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Theme.amber, in: RoundedRectangle(cornerRadius: 8))
                    .foregroundStyle(Color.black)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background)
        .preferredColorScheme(.dark)
    }

    private func section(_ label: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(Theme.amber)
            Text(text).font(.system(size: 15)).foregroundStyle(Color.white)
        }
    }
}

struct TipBanner: View {
    @ObservedObject private var tips = TipCenter.shared

    var body: some View {
        if let key = tips.current {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("help.\(key).title")).font(.system(size: 12, weight: .bold))
                Text(L("help.\(key).what")).font(.system(size: 12))
            }
            .padding(12)
            .frame(maxWidth: 320, alignment: .leading)
            .background(Color.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.amber.opacity(0.6), lineWidth: 1))
            .padding(.top, 60)
            .transition(.opacity)
            .onTapGesture { tips.current = nil }
            .animation(.easeInOut(duration: 0.2), value: key)
        }
    }
}

struct SettingsView: View {
    @AppStorage(SettingsKey.proMode) private var pro = false
    @AppStorage(SettingsKey.showTips) private var tips = true
    @AppStorage(SettingsKey.helpBadges) private var badges = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(L("settings.mode"), selection: $pro) {
                        Text(L("settings.easy")).tag(false)
                        Text(L("settings.pro")).tag(true)
                    }
                    .pickerStyle(.segmented)
                } footer: { Text(L("settings.modeFooter")) }
                Section {
                    Toggle(L("settings.tips"), isOn: $tips)
                    Toggle(L("settings.badges"), isOn: $badges)
                    Button(L("settings.resetTips")) { TipCenter.shared.resetSeen() }
                }
            }
            .navigationTitle(L("settings.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button(L("settings.close")) { dismiss() } }
            }
        }
        .tint(Theme.amber)
        .preferredColorScheme(.dark)
    }
}
