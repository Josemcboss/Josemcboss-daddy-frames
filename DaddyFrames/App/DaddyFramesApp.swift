import SwiftUI

@main
struct DaddyFramesApp: App {
    var body: some Scene {
        WindowGroup {
            ShootView()
                .preferredColorScheme(.dark)
                .statusBarHidden(true)
        }
    }
}
