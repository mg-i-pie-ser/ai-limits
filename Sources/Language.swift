import Foundation

/// Interface language: Italian if it is the preferred macOS language, English otherwise.
/// A per-app language chosen in System Settings is respected too.
let isItalian = Locale.preferredLanguages.first?.hasPrefix("it") == true

func L(_ italian: String, _ english: String) -> String {
    isItalian ? italian : english
}

let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
