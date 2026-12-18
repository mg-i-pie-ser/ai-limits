import AppKit
import SwiftUI
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var items: [Provider: NSStatusItem] = [:]
    private let model = Model()
    private let updater = Updater()
    private let popover = NSPopover()
    private var timer: Timer?
    private var animationTimer: Timer?
    private var busy: Set<Provider> = []
    private var pausedUntil: [Provider: Date] = [:]
    private var openedFor: Provider?
    private var hovered: Provider?

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.refresh = { [weak self] in self?.refreshAll(manual: true) }
        model.signIn = { [weak self] provider in
            self?.popover.performClose(nil)
            self?.signIn(provider)
        }
        model.toggleLaunchAtLogin = { [weak self] in self?.toggleLaunchAtLogin() }
        model.quit = { NSApp.terminate(nil) }
        model.launchAtLogin = SMAppService.mainApp.status == .enabled
        model.settings.onIntervalChange = { [weak self] in self?.scheduleTimer() }
        model.settings.onProvidersChange = { [weak self] in self?.providersChanged() }
        model.settings.onDisplayChange = { [weak self] in self?.redrawAll() }

        let controller = NSHostingController(rootView: PanelView(model: model, settings: model.settings,
                                                                 updater: updater))
        controller.sizingOptions = [.preferredContentSize]
        popover.contentViewController = controller
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .darkAqua)

        syncItems()
        scheduleTimer()
        refreshAll(manual: false)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
    }

    @objc private func wake() { refreshAll(manual: false) }

    private func scheduleTimer() {
        timer?.invalidate()
        let seconds = TimeInterval(model.settings.interval * 60)
        let timer = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshAll(manual: false) }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func providersChanged() {
        if case .provider(let current) = model.tab, !model.settings.enabled.contains(current) {
            model.tab = .provider(model.settings.enabledList.first ?? .claude)
        }
        syncItems()
        refreshAll(manual: false)
    }

    /// One menu bar item per enabled provider.
    private func syncItems() {
        let enabled = model.settings.enabledList
        for (provider, item) in items where !enabled.contains(provider) {
            NSStatusBar.system.removeStatusItem(item)
            items[provider] = nil
        }
        // The newest item appears on the left, so create them in reverse order.
        for provider in enabled.reversed() where items[provider] == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.button?.identifier = NSUserInterfaceItemIdentifier(provider.rawValue)
            item.button?.target = self
            item.button?.action = #selector(click(_:))
            item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            if let button = item.button {
                button.addTrackingArea(NSTrackingArea(rect: button.bounds,
                                                      options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                                      owner: self, userInfo: ["provider": provider.rawValue]))
            }
            items[provider] = item
        }
        redrawAll()
    }

    // MARK: Refresh

    private func refreshAll(manual: Bool) {
        model.tick += 1
        if manual { startAnimation() }
        for provider in model.settings.enabledList {
            if busy.contains(provider) { continue }
            if let until = pausedUntil[provider], Date() < until { continue }
            busy.insert(provider)
            Task {
                let outcome = await fetch(provider)
                self.apply(outcome, to: provider)
            }
        }
        redrawAll()
        endAnimationWhenIdle()
    }

    private func apply(_ outcome: Outcome, to provider: Provider) {
        var data = model.data[provider] ?? ProviderData()
        var wasOK = false
        if case .ok = data.state { wasOK = true }
        switch outcome.state {
        case .ok:
            data.limits = outcome.limits
            data.updatedAt = Date()
        case .signedOut:
            data.limits = []
            if wasOK {
                notify("\(provider.name): " + L("accesso perso, clicca l'icona per accedere.",
                                                "signed out, click the icon to sign in."))
            }
        default:
            break
        }
        data.state = outcome.state
        model.data[provider] = data
        if outcome.pause > 0 { pausedUntil[provider] = Date().addingTimeInterval(outcome.pause) }
        busy.remove(provider)
        redrawAll()
        endAnimationWhenIdle()
    }

    private func notify(_ text: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", "display notification \"\(text)\" with title \"AI Limits\""]
        try? process.run()
    }

    // MARK: Border animation

    private func startAnimation() {
        if model.animationStart != nil { return }
        model.animationStart = Date()
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.redrawAll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
    }

    /// Stops the animation once every provider has answered and the light has made one full turn.
    private func endAnimationWhenIdle() {
        guard let start = model.animationStart, busy.isEmpty else { return }
        let remaining = max(0, start.addingTimeInterval(1.1).timeIntervalSinceNow)
        Task {
            try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
            if self.model.animationStart == start && self.busy.isEmpty {
                self.model.animationStart = nil
                self.animationTimer?.invalidate()
                self.animationTimer = nil
                self.redrawAll()
            }
        }
    }

    private func animationPhase() -> Double? {
        guard let start = model.animationStart else { return nil }
        return (Date().timeIntervalSince(start) / 1.1).truncatingRemainder(dividingBy: 1)
    }

    // MARK: Menu bar icons

    private func redrawAll() {
        let tagged = model.settings.enabledList.count > 1
        for (provider, item) in items {
            draw(provider, item, tag: tagged ? provider.code : nil)
        }
    }

    private func draw(_ provider: Provider, _ item: NSStatusItem, tag: String?) {
        guard let button = item.button else { return }
        let data = model.data[provider] ?? ProviderData()
        let sweep = animationPhase()
        var icon = barIcon(number: nil, text: "…", tint: .labelColor, tag: tag, sweep: sweep)
        var help = "\(provider.name): " + L("caricamento", "loading")

        switch data.state {
        case .signedOut:
            icon = signedOutIcon(tag: tag)
            help = "\(provider.name): " + L("disconnesso, clicca per accedere", "signed out, click to sign in")
        case .expired:
            icon = barIcon(number: nil, text: "–", tint: .labelColor, tag: tag, sweep: sweep)
            help = "\(provider.name): " + L("accesso scaduto", "sign-in expired")
        default:
            if let limit = data.limits.first {
                let remaining = model.settings.showRemaining
                let value = displayValue(limit, remaining: remaining)
                var text = "\(value)"
                if hovered == provider, let reset = hoverReset(limit) { text = reset }
                icon = barIcon(number: value, text: text, tint: tintColor(limit), tag: tag, sweep: sweep)
                help = "\(provider.name), \(limit.name): \(value)% "
                    + (remaining ? L("rimanente", "remaining") : L("usato", "used"))
                if let end = limit.reset, end > Date() {
                    help += " · " + L("reset tra ", "reset in ") + shortDuration(end)
                }
            } else if case .failure = data.state {
                icon = barIcon(number: nil, text: "!", tint: .labelColor, tag: tag, sweep: sweep)
                help = "\(provider.name): " + L("errore di lettura", "read error")
            }
        }

        button.image = icon
        button.imagePosition = .imageOnly
        button.toolTip = help
        button.setAccessibilityLabel(help)
    }

    // MARK: Hover

    @objc func mouseEntered(with event: NSEvent) {
        guard let raw = event.trackingArea?.userInfo?["provider"] as? String else { return }
        hovered = Provider(rawValue: raw)
        redrawAll()
    }

    @objc func mouseExited(with event: NSEvent) {
        hovered = nil
        redrawAll()
    }

    // MARK: Click

    @objc private func click(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue, let provider = Provider(rawValue: raw) else { return }
        let isRightClick = NSApp.currentEvent?.type == .rightMouseUp
        if case .signedOut = (model.data[provider] ?? ProviderData()).state, !isRightClick {
            signIn(provider)
            return
        }
        if popover.isShown {
            popover.performClose(nil)
            if openedFor == provider { return }
        }
        openedFor = provider
        model.tab = .provider(provider)
        model.tick += 1
        updater.dismissMessage()
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    /// Opens the provider's sign-in: Terminal for command line tools, the app itself for Cursor.
    private func signIn(_ provider: Provider) {
        guard let command = provider.signInCommand else {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Cursor.app"))
            return
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(provider.rawValue)-login.command")
        let script = """
        #!/bin/zsh -il
        export PATH="$PATH:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin"
        \(command)
        """
        do {
            try script.write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
            NSWorkspace.shared.open(file)
        } catch {
            var data = model.data[provider] ?? ProviderData()
            data.state = .failure(L("Non riesco ad aprire il login", "Cannot open the sign-in"))
            model.data[provider] = data
            redrawAll()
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
