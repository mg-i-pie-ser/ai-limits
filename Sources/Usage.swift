import Foundation

struct Limit {
    let name: String
    let percent: Double
    let reset: Date?
    let duration: TimeInterval
}

enum UsageState {
    case loading
    case ok
    case signedOut
    case expired
    case failure(String)
}

struct Credentials {
    let token: String
    let expiry: Date?
}

enum Reading {
    case found(Credentials)
    case missing
    case failure(String)
}

let fiveHours: TimeInterval = 5 * 3600
let sevenDays: TimeInterval = 7 * 24 * 3600

/// Reads (never writes) the credentials stored by Claude Code.
func readCredentials() -> Reading {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
    process.arguments = ["find-generic-password", "-s", "Claude Code-credentials", "-w"]
    let output = Pipe()
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return .failure(L("Portachiavi non leggibile", "Cannot read the Keychain")) }
    let payload = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let status = process.terminationStatus

    if status == 0, let found = decode(payload) { return .found(found) }

    let file = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/.credentials.json")
    if let saved = try? Data(contentsOf: file), let found = decode(saved) { return .found(found) }

    // 44 = item not found in the Keychain
    if status == 44 || status == 0 { return .missing }
    return .failure(L("Accesso al Portachiavi negato", "Keychain access denied") + " (\(status))")
}

private func decode(_ payload: Data) -> Credentials? {
    guard let root = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any],
          let oauth = root["claudeAiOauth"] as? [String: Any],
          let token = oauth["accessToken"] as? String, !token.isEmpty else { return nil }
    let milliseconds = (oauth["expiresAt"] as? NSNumber)?.doubleValue
    return Credentials(token: token, expiry: milliseconds.map { Date(timeIntervalSince1970: $0 / 1000) })
}

func parseDate(_ raw: Any?) -> Date? {
    if let number = raw as? NSNumber { return Date(timeIntervalSince1970: number.doubleValue) }
    guard let text = raw as? String else { return nil }
    let cleaned = text.replacingOccurrences(of: "\\.[0-9]+", with: "", options: .regularExpression)
    if let date = ISO8601DateFormatter().date(from: cleaned) { return date }
    let day = DateFormatter()
    day.locale = Locale(identifier: "en_US_POSIX")
    day.timeZone = TimeZone(identifier: "UTC")
    day.dateFormat = "yyyy-MM-dd"
    return day.date(from: String(text.prefix(10)))
}

func windowName(_ seconds: TimeInterval) -> String {
    if abs(seconds - fiveHours) < 60 { return L("Finestra 5 ore", "5-hour window") }
    if abs(seconds - sevenDays) < 3600 { return L("Settimana", "Weekly") }
    if seconds >= 28 * 86400 { return L("Mese", "Monthly") }
    if seconds >= 86400 { return "\(Int(seconds / 86400)) " + L("giorni", "days") }
    return "\(Int(seconds / 3600)) h"
}

func parseLimits(_ root: [String: Any]) -> [Limit] {
    var list: [Limit] = []
    func window(_ key: String, _ name: String, _ duration: TimeInterval) {
        guard let object = root[key] as? [String: Any],
              let used = (object["utilization"] as? NSNumber)?.doubleValue else { return }
        list.append(Limit(name: name, percent: used, reset: parseDate(object["resets_at"]), duration: duration))
    }
    window("five_hour", windowName(fiveHours), fiveHours)
    window("seven_day", windowName(sevenDays), sevenDays)

    // Per-model weekly limits (e.g. Fable), only if present
    for entry in root["limits"] as? [[String: Any]] ?? [] {
        guard entry["kind"] as? String == "weekly_scoped",
              let scope = entry["scope"] as? [String: Any],
              let model = scope["model"] as? [String: Any],
              let name = model["display_name"] as? String else { continue }
        let used = (entry["percent"] as? NSNumber)?.doubleValue ?? 0
        list.append(Limit(name: "\(name) (\(L("settimana", "weekly")))", percent: used,
                          reset: parseDate(entry["resets_at"]), duration: sevenDays))
    }
    return list
}

// MARK: - Pace and texts

/// Usage you would have at this point if you consumed the window evenly.
func expectedUsage(_ limit: Limit) -> Double? {
    guard let reset = limit.reset else { return nil }
    let remaining = max(0, min(limit.duration, reset.timeIntervalSinceNow))
    return (limit.duration - remaining) / limit.duration * 100
}

func isPast(_ limit: Limit) -> Bool { limit.reset.map { $0 < Date() } ?? false }

/// The last reading is void once its reset time has passed.
func shownValue(_ limit: Limit) -> Int { isPast(limit) ? 0 : Int(limit.percent.rounded()) }

/// The value to display: the used share, or what is left of it when `remaining` is on.
/// Colours and pace always work on the used share.
func displayValue(_ limit: Limit, remaining: Bool) -> Int {
    let used = shownValue(limit)
    return remaining ? max(0, 100 - used) : used
}

func isAboveAverage(_ limit: Limit) -> Bool {
    guard !isPast(limit), let expected = expectedUsage(limit) else { return false }
    return limit.percent >= 90 || (limit.percent >= 20 && limit.percent > expected + 10)
}

func shortDuration(_ date: Date) -> String {
    let total = max(0, Int(ceil(date.timeIntervalSinceNow / 60)))
    let days = total / 1440, hours = (total % 1440) / 60, minutes = total % 60
    if days > 0 { return "\(days) \(L("g", "d")) \(hours) h" }
    if hours > 0 { return "\(hours) h \(minutes) min" }
    return "\(minutes) min"
}

func clockTime(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: isItalian ? "it_IT" : "en_GB")
    formatter.dateFormat = Calendar.current.isDateInToday(date) ? "HH:mm" : "EEE HH:mm"
    return formatter.string(from: date)
}

func resetText(_ limit: Limit) -> String {
    guard let reset = limit.reset else { return L("Nessuna finestra attiva", "No active window") }
    if reset < Date() { return L("Reset in corso", "Resetting") }
    return "\(L("Reset tra", "Resets in")) \(shortDuration(reset)) · \(clockTime(reset))"
}


/// Very short time to reset for the menu bar: "48m", "1h 33m", "13h", "29d".
func menuBarReset(_ limit: Limit) -> String? {
    guard let reset = limit.reset else { return nil }
    let seconds = reset.timeIntervalSinceNow
    if seconds <= 0 { return nil }
    let minutes = Int(seconds / 60)
    if minutes < 60 { return "\(max(minutes, 1))m" }
    if minutes < 360 { return "\(minutes / 60)h \(minutes % 60)m" }
    if minutes < 1440 { return "\(minutes / 60)h" }
    return "\(minutes / 1440)d"
}

/// Time to reset short enough to sit inside the menu bar square: "48m", "1h33", "13h", "29d".
func hoverReset(_ limit: Limit) -> String? {
    guard let reset = limit.reset else { return nil }
    let seconds = reset.timeIntervalSinceNow
    if seconds <= 0 { return nil }
    let minutes = Int(seconds / 60)
    if minutes < 60 { return "\(max(minutes, 1))m" }
    if minutes < 360 { return "\(minutes / 60)h" + String(format: "%02d", minutes % 60) }
    if minutes < 1440 { return "\(minutes / 60)h" }
    return "\(minutes / 1440)d"
}
