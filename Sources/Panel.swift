import AppKit
import SwiftUI

enum PanelTab: Equatable {
    case provider(Provider)
    case advanced
}

final class Model: ObservableObject {
    let settings = Settings()
    @Published var data: [Provider: ProviderData] = [:]
    @Published var tab: PanelTab = .provider(.claude)
    @Published var launchAtLogin = false
    @Published var tick = 0                  // bumped every refresh to redraw the countdowns
    @Published var animationStart: Date?     // non-nil while the border animation runs

    var refresh: () -> Void = {}
    var signIn: (Provider) -> Void = { _ in }
    var toggleLaunchAtLogin: () -> Void = {}
    var quit: () -> Void = {}
}

private let secondaryText = Color(red: 0.71, green: 0.71, blue: 0.74)
private let okGreen = Color(red: 0.20, green: 0.84, blue: 0.29)
private let warnOrange = Color(red: 1.0, green: 0.62, blue: 0.04)

private struct Card<Content: View>: View {
    let content: Content
    init(@ViewBuilder _ builder: () -> Content) { content = builder() }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.09)))
    }
}

/// Rounded rectangle whose outline starts at top centre and goes clockwise, like the menu bar icon.
private struct TopRoundedRect: Shape {
    let radius: CGFloat
    func path(in r: CGRect) -> Path {
        var path = Path()
        let corners = [CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY),
                       CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.minY)]
        path.move(to: CGPoint(x: r.midX, y: r.minY))
        for index in corners.indices {
            let next = index + 1 < corners.count ? corners[index + 1] : CGPoint(x: r.midX, y: r.minY)
            path.addArc(tangent1End: corners[index], tangent2End: next, radius: radius)
        }
        path.closeSubpath()
        return path
    }
}

/// The same style as the menu bar icon: the border is the 0-100 bar, the value sits in the middle.
/// While `sweepStart` is set, a light runs along the border.
private struct BorderGauge: View {
    let limit: Limit
    let remaining: Bool
    let size: CGSize
    let radius: CGFloat
    let line: CGFloat
    let fontSize: CGFloat
    let sweepStart: Date?

    var body: some View {
        if let start = sweepStart {
            TimelineView(.animation) { context in
                content(phase: (context.date.timeIntervalSince(start) / 1.1).truncatingRemainder(dividingBy: 1))
            }
        } else {
            content(phase: nil)
        }
    }

    private func content(phase: Double?) -> some View {
        let value = displayValue(limit, remaining: remaining)
        let style = StrokeStyle(lineWidth: line, lineCap: .round)
        return ZStack {
            TopRoundedRect(radius: radius).stroke(Color.white.opacity(0.18), lineWidth: line)
            if value > 0 {
                TopRoundedRect(radius: radius)
                    .trim(from: 0, to: CGFloat(min(100, value)) / 100)
                    .stroke(Color(nsColor: tintColor(limit)), style: style)
            }
            if let phase = phase {
                TopRoundedRect(radius: radius)
                    .trim(from: CGFloat(phase), to: CGFloat(min(1, phase + 0.16)))
                    .stroke(Color.white.opacity(0.85), style: style)
                if phase + 0.16 > 1 {
                    TopRoundedRect(radius: radius)
                        .trim(from: 0, to: CGFloat(phase + 0.16 - 1))
                        .stroke(Color.white.opacity(0.85), style: style)
                }
            }
            Text("\(value)%").font(.system(size: fontSize, weight: .bold)).monospacedDigit()
        }
        .frame(width: size.width - line, height: size.height - line)
        .padding(line / 2)
    }
}

struct PanelView: View {
    @ObservedObject var model: Model
    @ObservedObject var settings: Settings
    @ObservedObject var updater: Updater

    var body: some View {
        VStack(spacing: 12) {
            header
            updateNotice
            tabBar
            switch model.tab {
            case .advanced:
                advanced
            case .provider(let provider):
                content(for: provider)
            }
            footer
        }
        .padding(14)
        .frame(width: 340)
        .foregroundColor(.white)
    }

    // MARK: Header and tabs

    private var subtitle: String {
        switch model.tab {
        case .advanced:
            return L("Opzioni avanzate", "Advanced options")
        case .provider(let provider):
            if let at = model.data[provider]?.updatedAt {
                return "\(provider.name) · \(L("aggiornato alle", "updated at")) \(clockTime(at))"
            }
            return provider.name
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text("AI Limits").font(.system(size: 16, weight: .bold))
                Text(subtitle).font(.system(size: 11.5)).foregroundColor(secondaryText)
            }
            Spacer()
            Button(action: { updater.check(manual: true) }) {
                Text("v" + updater.current)
                    .font(.system(size: 11, weight: .semibold)).foregroundColor(secondaryText)
                    .padding(.horizontal, 9).padding(.vertical, 3)
                    .overlay(Capsule().stroke(Color.white.opacity(0.22)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(L("Controlla aggiornamenti", "Check for updates"))
        }
    }

    private var tabBar: some View {
        HStack(spacing: 6) {
            if settings.enabledList.count > 1 {
                ForEach(settings.enabledList) { provider in
                    chip(provider.tabName, selected: model.tab == .provider(provider)) {
                        model.tab = .provider(provider)
                    }
                }
            }
            Spacer()
            Button(action: { model.tab = .advanced }) {
                Image(systemName: "gearshape")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(model.tab == .advanced ? .black : .white)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(Color.white.opacity(model.tab == .advanced ? 0.92 : 0.08)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(L("Avanzate", "Advanced"))
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(selected ? .black : .white)
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(selected ? 0.92 : 0.08)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var updateNotice: some View {
        if updater.status == .installing {
            message(L("Installazione dell'aggiornamento…", "Installing the update…"))
        } else if case .failed(let text) = updater.status {
            message(text)
        } else if let release = updater.available {
            Card {
                Text(L("È disponibile la versione \(release.version)", "Version \(release.version) is available"))
                    .font(.system(size: 12, weight: .semibold))
                Button(L("Aggiorna e riavvia", "Update and restart"), action: updater.install)
            }
        } else if updater.status == .checking {
            message(L("Controllo aggiornamenti…", "Checking for updates…"))
        } else if updater.status == .upToDate {
            message(L("Hai l'ultima versione.", "You have the latest version."))
        }
    }

    // MARK: Provider tab

    @ViewBuilder private func content(for provider: Provider) -> some View {
        let data = model.data[provider] ?? ProviderData()
        notice(for: provider, data.state)
        if let first = data.limits.first { mainCard(first) }
        let others = Array(data.limits.dropFirst())
        if !others.isEmpty {
            Card {
                ForEach(others.indices, id: \.self) { index in
                    row(others[index])
                }
            }
        }
    }

    @ViewBuilder private func notice(for provider: Provider, _ state: UsageState) -> some View {
        switch state {
        case .signedOut:
            message(provider.signedOutText, signIn: provider)
        case .expired:
            message(provider.expiredText, signIn: provider)
        case .failure(let text):
            message(text)
        case .loading:
            message(L("Lettura in corso…", "Loading…"))
        case .ok:
            EmptyView()
        }
    }

    private func message(_ text: String, signIn provider: Provider? = nil) -> some View {
        Card {
            Text(text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            if let provider = provider {
                Button(provider.signInButton) { model.signIn(provider) }
            }
        }
    }

    private func mainCard(_ limit: Limit) -> some View {
        Card {
            HStack(spacing: 16) {
                BorderGauge(limit: limit, remaining: settings.showRemaining, size: CGSize(width: 116, height: 80), radius: 20, line: 8,
                            fontSize: 26, sweepStart: model.animationStart)

                VStack(alignment: .leading, spacing: 4) {
                    Text(limit.name).font(.system(size: 13, weight: .semibold)).foregroundColor(secondaryText)
                    if let reset = limit.reset, reset > Date() {
                        Text(shortDuration(reset)).font(.system(size: 24, weight: .bold))
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text("\(L("al reset, alle", "until reset, at")) \(clockTime(reset))")
                            .font(.system(size: 12)).foregroundColor(secondaryText)
                    } else {
                        Text(L("Nessuna finestra attiva", "No active window")).font(.system(size: 12))
                    }
                    if let expected = expectedUsage(limit), !isPast(limit) {
                        let average = settings.showRemaining ? 100 - expected : expected
                        Text((isAboveAverage(limit) ? L("Sopra la media", "Above average")
                                                    : L("Sotto la media", "Below average"))
                             + " (\(Int(average.rounded()))%)")
                            .font(.system(size: 12, weight: isAboveAverage(limit) ? .bold : .regular))
                    }
                }
            }
        }
    }

    private func row(_ limit: Limit) -> some View {
        HStack(spacing: 14) {
            BorderGauge(limit: limit, remaining: settings.showRemaining, size: CGSize(width: 68, height: 47), radius: 12, line: 4.5,
                        fontSize: 16, sweepStart: model.animationStart)
            VStack(alignment: .leading, spacing: 3) {
                Text(limit.name).font(.system(size: 13, weight: .semibold))
                Text(resetText(limit)).font(.system(size: 11.5)).foregroundColor(secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Advanced tab

    private var advanced: some View {
        VStack(spacing: 12) {
            Card {
                Text(L("Aggiorna ogni (minuti)", "Refresh every (minutes)")).font(.system(size: 13, weight: .semibold))
                HStack(spacing: 6) {
                    ForEach(Settings.intervals, id: \.self) { minutes in
                        chip("\(minutes)", selected: settings.interval == minutes) { settings.interval = minutes }
                    }
                }
                Divider()
                Text(L("Mostra", "Show")).font(.system(size: 13, weight: .semibold))
                HStack(spacing: 6) {
                    chip(L("Usato", "Used"), selected: !settings.showRemaining) { settings.showRemaining = false }
                    chip(L("Rimanente", "Remaining"), selected: settings.showRemaining) { settings.showRemaining = true }
                }
                Divider()
                HStack {
                    Text(L("Apri all'avvio del Mac", "Open at login")).font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Toggle("", isOn: Binding(get: { model.launchAtLogin },
                                             set: { _ in model.toggleLaunchAtLogin() }))
                        .toggleStyle(.switch).labelsHidden()
                }
            }
            Card {
                Text(L("Provider da mostrare", "Providers to show"))
                    .font(.system(size: 12)).foregroundColor(secondaryText)
                ForEach(Provider.allCases) { provider in
                    providerRow(provider)
                }
            }
        }
    }

    private func providerRow(_ provider: Provider) -> some View {
        let on = settings.enabled.contains(provider)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(provider.name).font(.system(size: 13, weight: .semibold))
                Text(statusText(provider, on: on)).font(.system(size: 11.5))
                    .foregroundColor(statusColor(provider, on: on))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle("", isOn: Binding(get: { on }, set: { setEnabled(provider, $0) }))
                .toggleStyle(.switch).labelsHidden()
        }
    }

    private func setEnabled(_ provider: Provider, _ on: Bool) {
        if on {
            settings.enabled.insert(provider)
        } else if settings.enabled.count > 1 {
            settings.enabled.remove(provider)
        }
    }

    private func statusText(_ provider: Provider, on: Bool) -> String {
        if !on { return L("Non attivo", "Off") }
        switch (model.data[provider] ?? ProviderData()).state {
        case .ok: return L("Dati ricevuti", "Data received")
        case .signedOut: return L("Accesso non trovato", "Sign-in not found")
        case .expired: return L("Accesso scaduto", "Sign-in expired")
        case .failure(let text): return text
        case .loading: return L("Lettura in corso…", "Loading…")
        }
    }

    private func statusColor(_ provider: Provider, on: Bool) -> Color {
        if !on { return secondaryText }
        switch (model.data[provider] ?? ProviderData()).state {
        case .ok: return okGreen
        case .loading: return secondaryText
        default: return warnOrange
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 8) {
            Spacer()
            iconButton("arrow.clockwise", L("Aggiorna ora", "Refresh now"), model.refresh)
            Button(action: model.quit) {
                Text(L("Esci", "Quit")).font(.system(size: 12.5))
                    .padding(.horizontal, 14).frame(height: 34)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.08)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func iconButton(_ symbol: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(.white)
                .frame(width: 44, height: 34)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.08)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }
}
