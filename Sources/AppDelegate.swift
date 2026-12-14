import AppKit
import SwiftUI
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var state: UsageState = .loading { didSet { model.state = state } }
    private var limits: [Limit] = [] { didSet { model.limits = limits } }
    private var pausedUntil = Date.distantPast
    private var busy = false
    private var timer: Timer?
    private let session = URLSession(configuration: .ephemeral)
    private let model = Model()
    private let updater = Updater()
    private let popover = NSPopover()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(click)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        model.refresh = { [weak self] in self?.refresh() }
        model.signIn = { [weak self] in self?.popover.performClose(nil); self?.signIn() }
        model.toggleLaunchAtLogin = { [weak self] in self?.toggleLaunchAtLogin() }
        model.quit = { NSApp.terminate(nil) }
        model.launchAtLogin = SMAppService.mainApp.status == .enabled

        let controller = NSHostingController(rootView: PanelView(model: model, updater: updater))
        controller.sizingOptions = [.preferredContentSize]
        popover.contentViewController = controller
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .darkAqua)

        draw()
        refresh()
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(refresh), name: NSWorkspace.didWakeNotification, object: nil)
    }

    @objc private func refresh() {
        model.tick += 1
        draw()
        if busy || Date() < pausedUntil { return }
        busy = true
        DispatchQueue.global().async {
            let reading = readCredentials()
            DispatchQueue.main.async { self.request(reading) }
        }
    }

    private func request(_ reading: Reading) {
        switch reading {
        case .missing: finish(.signedOut)
        case .failure(let text): finish(.failure(text))
        case .found(let credentials):
            if let expiry = credentials.expiry, expiry < Date() { finish(.expired); return }
            var request = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
            request.timeoutInterval = 15
            request.setValue("Bearer \(credentials.token)", forHTTPHeaderField: "Authorization")
            request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
            request.setValue("AILimits/\(updater.current)", forHTTPHeaderField: "User-Agent")
            session.dataTask(with: request) { data, response, error in
                DispatchQueue.main.async { self.receive(data, response as? HTTPURLResponse, error) }
            }.resume()
        }
    }

    private func receive(_ data: Data?, _ response: HTTPURLResponse?, _ error: Error?) {
        guard let response else {
            finish(.failure(error?.localizedDescription ?? L("Rete assente", "No network")))
            return
        }
        switch response.statusCode {
        case 200:
            guard let data, let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                finish(.failure(L("Risposta non valida", "Invalid response")))
                return
            }
            let newLimits = parseLimits(root)
            if newLimits.isEmpty {
                finish(.failure(L("Formato dei limiti cambiato", "The usage format has changed")))
                return
            }
            limits = newLimits
            model.updatedAt = Date()
            finish(.ok)
        case 401:
            finish(.signedOut)
        case 429:
            let wait = Double(response.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 0
            pausedUntil = Date().addingTimeInterval(wait > 0 ? wait : 300)
            finish(.failure(L("Troppe richieste: riprovo tra qualche minuto",
                              "Too many requests: retrying in a few minutes")))
        default:
            finish(.failure(L("Errore HTTP", "HTTP error") + " \(response.statusCode)"))
        }
    }

    private func finish(_ newState: UsageState) {
        var wasSignedOut = false
        if case .signedOut = state { wasSignedOut = true }
        if case .signedOut = newState {
            limits = []
            if !wasSignedOut {
                notify(L("Claude si è disconnesso: clicca l'icona per accedere.",
                         "Claude signed out: click the icon to sign in."))
            }
        }
        state = newState
        busy = false
        draw()
    }

    private func notify(_ text: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", "display notification \"\(text)\" with title \"AI Limits\""]
        try? process.run()
    }

    // MARK: - Menu bar icon

    private func draw() {
        guard let button = statusItem?.button else { return }
        var icon = barIcon(number: nil, text: "…", tint: .labelColor)
        var help = "AI Limits: " + L("caricamento", "loading")

        switch state {
        case .signedOut:
            icon = signedOutIcon()
            help = L("Claude disconnesso: clicca per accedere", "Claude signed out: click to sign in")
        case .expired:
            icon = barIcon(number: nil, text: "–", tint: .labelColor)
            help = L("Claude: token scaduto", "Claude: token expired")
        default:
            if let limit = limits.first(where: { $0.duration == fiveHours }) {
                let value = shownValue(limit)
                let tint: NSColor = value >= 90 ? .systemRed : (isAboveAverage(limit) ? .systemOrange : .systemGreen)
                icon = barIcon(number: value, text: "\(value)", tint: tint)
                help = "Claude, \(limit.name): \(value)% \(L("usato", "used"))"
            } else if case .failure = state {
                icon = barIcon(number: nil, text: "!", tint: .labelColor)
                help = L("Claude: errore di lettura", "Claude: read error")
            }
        }

        button.image = icon
        button.imagePosition = .imageOnly
        button.toolTip = help
        button.setAccessibilityLabel(help)
    }

    // MARK: - Click

    @objc private func click() {
        let isRightClick = NSApp.currentEvent?.type == .rightMouseUp
        if case .signedOut = state, !isRightClick { signIn(); return }
        guard let button = statusItem.button else { return }
        if popover.isShown { popover.performClose(nil); return }
        model.tick += 1
        updater.dismissMessage()
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    /// Opens Terminal with the official Claude Code sign-in (which opens the browser).
    private func signIn() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("claude-login.command")
        let script = """
        #!/bin/zsh -il
        export PATH="$PATH:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin"
        claude auth login
        """
        do {
            try script.write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
            NSWorkspace.shared.open(file)
        } catch {
            state = .failure(L("Non riesco ad aprire il login", "Cannot open the sign-in"))
            draw()
        }
    }

    private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            notify(L("Non riesco a cambiare l'avvio automatico.", "Cannot change the open at login setting."))
        }
        model.launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
