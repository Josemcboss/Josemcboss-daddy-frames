import SwiftUI

enum SettingsKey {
    static let proMode = "proMode"
    static let showTips = "showTips"
    static let helpBadges = "helpBadges"
    static let seenTips = "seenTips"
}

/// Avisos de primer uso: explican una función la primera vez que aparece.
@MainActor
final class TipCenter: ObservableObject {
    static let shared = TipCenter()
    @Published var current: String?

    private var seen: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: SettingsKey.seenTips) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: SettingsKey.seenTips) }
    }

    func request(_ key: String) {
        let enabled = UserDefaults.standard.object(forKey: SettingsKey.showTips) as? Bool ?? true
        guard enabled, current == nil, !seen.contains(key) else { return }
        seen.insert(key)
        current = key
        Task {
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            if current == key { current = nil }
        }
    }

    func resetSeen() {
        UserDefaults.standard.removeObject(forKey: SettingsKey.seenTips)
    }
}
