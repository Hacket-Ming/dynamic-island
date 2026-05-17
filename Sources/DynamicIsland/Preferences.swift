import Foundation
import Combine

// User-tunable knobs that persist across launches. Single source of truth
// is UserDefaults; the @Published mirror lets the AppDelegate and status
// menu react via Combine.

@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()

    @Published var alwaysVisible: Bool {
        didSet { UserDefaults.standard.set(alwaysVisible, forKey: Keys.alwaysVisible) }
    }

    private enum Keys {
        static let alwaysVisible = "alwaysVisible"
    }

    private init() {
        // Default is auto-hide (false). The island only appears when there's
        // a non-idle event source.
        self.alwaysVisible = UserDefaults.standard.bool(forKey: Keys.alwaysVisible)
    }
}
