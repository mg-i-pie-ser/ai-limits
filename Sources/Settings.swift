import Foundation

/// User options, saved in UserDefaults.
final class Settings: ObservableObject {
    static let intervals = [1, 2, 5, 10, 15, 30]

    /// Minutes between two refreshes (default 1).
    @Published var interval: Int {
        didSet {
            UserDefaults.standard.set(interval, forKey: "intervalMinutes")
            onIntervalChange()
        }
    }

    /// Providers shown in the menu bar (Claude by default).
    @Published var enabled: Set<Provider> {
        didSet {
            UserDefaults.standard.set(enabled.map { $0.rawValue }, forKey: "providers")
            onProvidersChange()
        }
    }

    /// Show the remaining share (100% down to 0%) instead of the used share (default: used).
    @Published var showRemaining: Bool {
        didSet {
            UserDefaults.standard.set(showRemaining, forKey: "showRemaining")
            onDisplayChange()
        }
    }

    var onIntervalChange: () -> Void = {}
    var onProvidersChange: () -> Void = {}
    var onDisplayChange: () -> Void = {}

    init() {
        let stored = UserDefaults.standard.integer(forKey: "intervalMinutes")
        interval = Settings.intervals.contains(stored) ? stored : 1
        let raw = UserDefaults.standard.stringArray(forKey: "providers") ?? ["claude"]
        let set = Set(raw.compactMap { Provider(rawValue: $0) })
        enabled = set.isEmpty ? [.claude] : set
        showRemaining = UserDefaults.standard.bool(forKey: "showRemaining")
    }

    /// The enabled providers, always in the same order.
    var enabledList: [Provider] { Provider.allCases.filter { enabled.contains($0) } }
}
