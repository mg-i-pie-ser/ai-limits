import Foundation

/// What a provider returned for one refresh.
struct Outcome {
    var state: UsageState
    var limits: [Limit] = []
    var pause: TimeInterval = 0
}

struct HTTPResult {
    let status: Int
    let json: Any?
    let retryAfter: Double
    let error: String?
}

private let session = URLSession(configuration: .ephemeral)
let monthLength: TimeInterval = 30 * 86400

func send(_ request: URLRequest) async -> HTTPResult {
    var request = request
    request.timeoutInterval = 15
    do {
        let (data, response) = try await session.data(for: request)
        let http = response as? HTTPURLResponse
        let json = try? JSONSerialization.jsonObject(with: data)
        let retry = Double(http?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 0
        return HTTPResult(status: http?.statusCode ?? 0, json: json, retryAfter: retry, error: nil)
    } catch {
        return HTTPResult(status: 0, json: nil, retryAfter: 0, error: error.localizedDescription)
    }
}

/// Maps a failed HTTP result to an outcome (nil when the call succeeded).
func problem(_ result: HTTPResult, unauthorized: UsageState = .signedOut) -> Outcome? {
    switch result.status {
    case 200:
        return nil
    case 0:
        return Outcome(state: .failure(result.error ?? L("Rete assente", "No network")))
    case 401, 403:
        return Outcome(state: unauthorized)
    case 429:
        return Outcome(state: .failure(L("Troppe richieste: riprovo tra qualche minuto",
                                         "Too many requests: retrying in a few minutes")),
                       pause: result.retryAfter > 0 ? result.retryAfter : 300)
    default:
        return Outcome(state: .failure(L("Errore HTTP", "HTTP error") + " \(result.status)"))
    }
}

private func num(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue }

private func readJSONFile(_ path: String) -> [String: Any]? {
    let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
    guard let data = try? Data(contentsOf: url) else { return nil }
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
}

func runTool(_ path: String, _ arguments: [String]) -> (status: Int32, output: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return (-1, "") }
    let killer = DispatchWorkItem { if process.isRunning { process.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + 10, execute: killer)
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    killer.cancel()
    return (process.terminationStatus, String(data: data, encoding: .utf8) ?? "")
}

private func jwtClaims(_ jwt: String) -> [String: Any]? {
    let parts = jwt.split(separator: ".")
    guard parts.count >= 2 else { return nil }
    var base64 = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    while base64.count % 4 != 0 { base64 += "=" }
    guard let data = Data(base64Encoded: base64) else { return nil }
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
}

private func jsonPost(_ url: String, token: String, body: [String: Any]) -> URLRequest {
    var request = URLRequest(url: URL(string: url)!)
    request.httpMethod = "POST"
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("AILimits/\(appVersion)", forHTTPHeaderField: "User-Agent")
    request.httpBody = try? JSONSerialization.data(withJSONObject: body)
    return request
}

func fetch(_ provider: Provider) async -> Outcome {
    switch provider {
    case .claude: return await fetchClaude()
    case .codex: return await fetchCodex()
    case .gemini: return await fetchGemini()
    case .cursor: return await fetchCursor()
    case .copilot: return await fetchCopilot()
    }
}

// MARK: - Claude

private func fetchClaude() async -> Outcome {
    switch readCredentials() {
    case .missing:
        return Outcome(state: .signedOut)
    case .failure(let text):
        return Outcome(state: .failure(text))
    case .found(let credentials):
        if let expiry = credentials.expiry, expiry < Date() { return Outcome(state: .expired) }
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        request.setValue("Bearer \(credentials.token)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("AILimits/\(appVersion)", forHTTPHeaderField: "User-Agent")
        let result = await send(request)
        if let failed = problem(result) { return failed }
        guard let root = result.json as? [String: Any] else {
            return Outcome(state: .failure(L("Risposta non valida", "Invalid response")))
        }
        let limits = parseLimits(root)
        if limits.isEmpty {
            return Outcome(state: .failure(L("Formato dei limiti cambiato", "The usage format has changed")))
        }
        return Outcome(state: .ok, limits: limits)
    }
}

// MARK: - Codex (ChatGPT sign-in used by the Codex CLI)

private func fetchCodex() async -> Outcome {
    let home = ProcessInfo.processInfo.environment["CODEX_HOME"] ?? "~/.codex"
    guard let auth = readJSONFile(home + "/auth.json") else { return Outcome(state: .signedOut) }
    guard let tokens = auth["tokens"] as? [String: Any],
          let token = tokens["access_token"] as? String, !token.isEmpty else {
        return Outcome(state: .failure(L("Codex usa una chiave API: i limiti richiedono l'accesso con ChatGPT",
                                         "Codex uses an API key: limits need a ChatGPT sign-in")))
    }
    var request = URLRequest(url: URL(string: "https://chatgpt.com/backend-api/wham/usage")!)
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    if let account = tokens["account_id"] as? String, !account.isEmpty {
        request.setValue(account, forHTTPHeaderField: "ChatGPT-Account-Id")
    }
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.setValue("AILimits/\(appVersion)", forHTTPHeaderField: "User-Agent")
    let result = await send(request)
    if let failed = problem(result, unauthorized: .expired) { return failed }
    guard let root = result.json as? [String: Any] else {
        return Outcome(state: .failure(L("Risposta non valida", "Invalid response")))
    }
    let limits = parseCodex(root)
    if limits.isEmpty {
        return Outcome(state: .failure(L("Nessun limite Codex nella risposta", "No Codex limit in the response")))
    }
    return Outcome(state: .ok, limits: limits)
}

private func parseCodex(_ root: [String: Any]) -> [Limit] {
    guard let rateLimit = root["rate_limit"] as? [String: Any] else { return [] }
    var list: [Limit] = []
    for key in ["primary_window", "secondary_window"] {
        guard let window = rateLimit[key] as? [String: Any], let used = num(window["used_percent"]) else { continue }
        let seconds = num(window["limit_window_seconds"]) ?? (key == "primary_window" ? fiveHours : sevenDays)
        var reset: Date?
        if let at = num(window["reset_at"]), at > 0 {
            reset = Date(timeIntervalSince1970: at)
        } else if let after = num(window["reset_after_seconds"]) {
            reset = Date().addingTimeInterval(after)
        }
        list.append(Limit(name: windowName(seconds), percent: used, reset: reset, duration: seconds))
    }
    return list
}

// MARK: - Gemini (Gemini CLI sign-in)

private func fetchGemini() async -> Outcome {
    guard let creds = readJSONFile("~/.gemini/oauth_creds.json"),
          let token = creds["access_token"] as? String, !token.isEmpty else { return Outcome(state: .signedOut) }
    if let milliseconds = num(creds["expiry_date"]), Date(timeIntervalSince1970: milliseconds / 1000) < Date() {
        return Outcome(state: .expired)
    }
    let meta: [String: Any] = ["metadata": ["ideType": "GEMINI_CLI", "pluginType": "GEMINI"]]
    let loaded = await send(jsonPost("https://cloudcode-pa.googleapis.com/v1internal:loadCodeAssist",
                                     token: token, body: meta))
    if let failed = problem(loaded, unauthorized: .expired) { return failed }
    var project: String?
    if let root = loaded.json as? [String: Any] {
        if let text = root["cloudaicompanionProject"] as? String {
            project = text
        } else if let object = root["cloudaicompanionProject"] as? [String: Any] {
            project = object["id"] as? String
        }
    }
    var body: [String: Any] = [:]
    if let project = project { body["project"] = project }
    let quota = await send(jsonPost("https://cloudcode-pa.googleapis.com/v1internal:retrieveUserQuota",
                                    token: token, body: body))
    if let failed = problem(quota, unauthorized: .expired) { return failed }
    guard let root = quota.json as? [String: Any] else {
        return Outcome(state: .failure(L("Risposta non valida", "Invalid response")))
    }
    let limits = parseGemini(root)
    if limits.isEmpty {
        return Outcome(state: .failure(L("Nessuna quota Gemini nella risposta", "No Gemini quota in the response")))
    }
    return Outcome(state: .ok, limits: limits)
}

private func parseGemini(_ root: [String: Any]) -> [Limit] {
    var buckets = root["buckets"] as? [[String: Any]] ?? []
    if buckets.isEmpty {
        for value in root.values {
            if let list = value as? [[String: Any]], list.first?["remainingFraction"] != nil {
                buckets = list
                break
            }
        }
    }
    var families: [String: (used: Double, reset: Date?)] = [:]
    for bucket in buckets {
        guard let model = (bucket["modelId"] as? String)?.lowercased(),
              let remaining = num(bucket["remainingFraction"]) else { continue }
        let family: String? = model.contains("flash") ? "Flash" : (model.contains("pro") ? "Pro" : nil)
        guard let name = family else { continue }
        let used = (1 - remaining) * 100
        if families[name] == nil || used > families[name]!.used {
            families[name] = (used, parseDate(bucket["resetTime"]))
        }
    }
    return ["Pro", "Flash"].compactMap { name in
        families[name].map { Limit(name: name, percent: $0.used, reset: $0.reset, duration: 86400) }
    }
}

// MARK: - GitHub Copilot

private func copilotToken() -> String? {
    for file in ["~/.config/github-copilot/apps.json", "~/.config/github-copilot/hosts.json"] {
        guard let json = readJSONFile(file) else { continue }
        for value in json.values {
            if let entry = value as? [String: Any], let token = entry["oauth_token"] as? String, !token.isEmpty {
                return token
            }
        }
    }
    let result = runTool("/bin/zsh", ["-ilc", "gh auth token 2>/dev/null"])
    let line = result.output.split(separator: "\n").last.map { String($0).trimmingCharacters(in: .whitespaces) }
    if result.status == 0, let token = line, !token.isEmpty, !token.contains(" ") { return token }
    return nil
}

private func fetchCopilot() async -> Outcome {
    guard let token = copilotToken() else { return Outcome(state: .signedOut) }
    var request = URLRequest(url: URL(string: "https://api.github.com/copilot_internal/user")!)
    request.setValue("token \(token)", forHTTPHeaderField: "Authorization")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.setValue("vscode/1.99.0", forHTTPHeaderField: "Editor-Version")
    request.setValue("copilot-chat/0.26.0", forHTTPHeaderField: "Editor-Plugin-Version")
    request.setValue("GitHubCopilotChat/0.26.0", forHTTPHeaderField: "User-Agent")
    let result = await send(request)
    if let failed = problem(result) { return failed }
    guard let root = result.json as? [String: Any],
          let snapshots = root["quota_snapshots"] as? [String: Any],
          let premium = snapshots["premium_interactions"] as? [String: Any] else {
        return Outcome(state: .failure(L("Quota Copilot non trovata nella risposta", "No Copilot quota in the response")))
    }
    let unlimited = (premium["unlimited"] as? Bool) == true
    let remaining = num(premium["percent_remaining"]) ?? 100
    let used = unlimited ? 0 : 100 - remaining
    let limit = Limit(name: L("Richieste premium", "Premium requests"), percent: used,
                      reset: parseDate(root["quota_reset_date"]), duration: monthLength)
    return Outcome(state: .ok, limits: [limit])
}

// MARK: - Cursor (session stored by the Cursor app)

private func fetchCursor() async -> Outcome {
    let database = NSHomeDirectory() + "/Library/Application Support/Cursor/User/globalStorage/state.vscdb"
    guard FileManager.default.fileExists(atPath: database) else { return Outcome(state: .signedOut) }
    let stored = runTool("/usr/bin/sqlite3", ["-readonly", database,
                                              "SELECT value FROM ItemTable WHERE key='cursorAuth/accessToken';"])
    let jwt = stored.output.trimmingCharacters(in: .whitespacesAndNewlines)
    guard stored.status == 0, !jwt.isEmpty else { return Outcome(state: .signedOut) }
    guard let claims = jwtClaims(jwt), let subject = claims["sub"] as? String,
          let user = subject.split(separator: "|").last.map(String.init) else {
        return Outcome(state: .failure(L("Sessione Cursor non leggibile", "Cannot read the Cursor session")))
    }
    if let exp = num(claims["exp"]), Date(timeIntervalSince1970: exp) < Date() { return Outcome(state: .expired) }
    var request = URLRequest(url: URL(string: "https://cursor.com/api/usage-summary")!)
    request.setValue("WorkosCursorSessionToken=\(user)%3A%3A\(jwt)", forHTTPHeaderField: "Cookie")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.setValue("https://cursor.com/dashboard", forHTTPHeaderField: "Referer")
    request.setValue("AILimits/\(appVersion)", forHTTPHeaderField: "User-Agent")
    let result = await send(request)
    if let failed = problem(result) { return failed }
    guard let root = result.json as? [String: Any] else {
        return Outcome(state: .failure(L("Risposta non valida", "Invalid response")))
    }
    let limits = parseCursor(root)
    if limits.isEmpty {
        return Outcome(state: .failure(L("Nessun limite Cursor nella risposta", "No Cursor limit in the response")))
    }
    return Outcome(state: .ok, limits: limits)
}

private func cursorPercent(_ part: [String: Any]) -> Double? {
    if let used = num(part["used"]), let limit = num(part["limit"]), limit > 0 { return used / limit * 100 }
    return num(part["totalPercentUsed"]) ?? num(part["percentUsed"])
}

private func parseCursor(_ root: [String: Any]) -> [Limit] {
    let reset = parseDate(root["billingCycleEnd"])
    let usage = root["individualUsage"] as? [String: Any]
    var list: [Limit] = []
    if let plan = usage?["plan"] as? [String: Any], let percent = cursorPercent(plan) {
        list.append(Limit(name: L("Piano", "Plan"), percent: percent, reset: reset, duration: monthLength))
    }
    if let onDemand = usage?["onDemand"] as? [String: Any], let limit = num(onDemand["limit"]), limit > 0,
       let used = num(onDemand["used"]) {
        list.append(Limit(name: "On-demand", percent: used / limit * 100, reset: reset, duration: monthLength))
    }
    return list
}
