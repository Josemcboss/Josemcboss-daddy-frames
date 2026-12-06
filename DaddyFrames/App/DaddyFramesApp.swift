import SwiftUI

@main
struct DaddyFramesApp: App {
    @StateObject private var library = PresetLibrary.shared

    init() { LibraryStore.migrateExisting() }

    var body: some Scene {
        WindowGroup {
            ShootView()
                .modelContainer(LibraryStore.container)
                .preferredColorScheme(.dark)
                .statusBarHidden(true)
                .overlay(alignment: .top) {
                    if let toast = library.toast {
                        Text(toast)
                            .font(.system(size: 13, weight: .medium, design: .monospaced))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 12))
                            .padding(.top, 56).padding(.horizontal, 20)
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: library.toast)
                // Presets recibidos por AirDrop, Archivos o "Abrir con…"
                .onOpenURL { url in
                    Task { await library.importURLs([url]) }
                }
        }
    }
}
