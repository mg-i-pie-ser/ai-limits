import AppKit
import SwiftUI

final class Model: ObservableObject {
    @Published var state: UsageState = .loading
    @Published var limits: [Limit] = []
    @Published var updatedAt: Date?
    @Published var launchAtLogin = false
    @Published var tick = 0          // bumped every minute to redraw the countdowns

    var refresh: () -> Void = {}
    var signIn: () -> Void = {}
    var toggleLaunchAtLogin: () -> Void = {}
    var quit: () -> Void = {}
}

private let secondaryText = Color(red: 0.71, green: 0.71, blue: 0.74)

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

struct PanelView: View {
    @ObservedObject var model: Model
    @ObservedObject var updater: Updater

    var body: some View {
        VStack(spacing: 12) {
            header
            updateNotice
            notice
            if let limit = model.limits.first(where: { $0.duration == fiveHours }) { mainCard(limit) }
            let others = model.limits.filter { $0.duration != fiveHours }
            if !others.isEmpty {
                Card {
                    ForEach(others.indices, id: \.self) { index in
                        if index > 0 { Divider() }
                        row(others[index])
                    }
                }
            }
            footer
        }
        .padding(14)
        .frame(width: 320)
        .foregroundColor(.white)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text("AI Limits").font(.system(size: 16, weight: .bold))
                Text(model.updatedAt.map { "Claude · \(L("aggiornato alle", "updated at")) \(clockTime($0))" } ?? "Claude")
                    .font(.system(size: 11.5)).foregroundColor(secondaryText)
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

    @ViewBuilder private var notice: some View {
        switch model.state {
        case .signedOut:
            message(L("Non hai effettuato l'accesso a Claude.", "You are not signed in to Claude."), showSignIn: true)
        case .expired:
            message(L("Token scaduto: usa Claude Code per rinnovarlo, oppure accedi di nuovo.",
                      "Token expired: use Claude Code to renew it, or sign in again."), showSignIn: true)
        case .failure(let text): message(text)
        case .loading: message(L("Lettura in corso…", "Loading…"))
        case .ok: EmptyView()
        }
    }

    private func message(_ text: String, showSignIn: Bool = false) -> some View {
        Card {
            Text(text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            if showSignIn { Button(L("Accedi…", "Sign in…"), action: model.signIn) }
        }
    }

    private func mainCard(_ limit: Limit) -> some View {
        Card {
            HStack(spacing: 16) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.14), lineWidth: 10)
                    Circle().trim(from: 0, to: CGFloat(min(100, shownValue(limit))) / 100)
                        .stroke(Color.white, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(shownValue(limit))%").font(.system(size: 24, weight: .bold)).monospacedDigit()
                }
                .frame(width: 94, height: 94)
                .padding(5)

                VStack(alignment: .leading, spacing: 4) {
                    Text(limit.name).font(.system(size: 13, weight: .semibold)).foregroundColor(secondaryText)
                    if let reset = limit.reset, reset > Date() {
                        Text(shortDuration(reset)).font(.system(size: 24, weight: .bold))
                        Text("\(L("al reset, alle", "until reset, at")) \(clockTime(reset))")
                            .font(.system(size: 12)).foregroundColor(secondaryText)
                    } else {
                        Text(L("Nessuna finestra attiva", "No active window")).font(.system(size: 12))
                    }
                    if let expected = expectedUsage(limit), !isPast(limit) {
                        Text((isAboveAverage(limit) ? L("Sopra la media", "Above average")
                                                    : L("Sotto la media", "Below average"))
                             + " (\(Int(expected.rounded()))%)")
                            .font(.system(size: 12, weight: isAboveAverage(limit) ? .bold : .regular))
                    }
                }
            }
        }
    }

    private func row(_ limit: Limit) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(limit.name).font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("\(shownValue(limit))%").font(.system(size: 15, weight: .bold)).monospacedDigit()
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.14))
                    Capsule().fill(Color.white)
                        .frame(width: geometry.size.width * CGFloat(min(100, shownValue(limit))) / 100)
                }
            }
            .frame(height: 6)
            Text(resetText(limit)).font(.system(size: 11.5)).foregroundColor(secondaryText)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            iconButton("arrow.clockwise", L("Aggiorna ora", "Refresh now"), model.refresh)
            iconButton("power", L("Apri all'avvio del Mac", "Open at login"),
                       active: model.launchAtLogin, model.toggleLaunchAtLogin)
            Spacer()
            iconButton("rectangle.portrait.and.arrow.right", L("Esci", "Quit"), model.quit)
        }
    }

    private func iconButton(_ symbol: String, _ name: String, active: Bool = false,
                            _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(active ? .black : .white)
                .frame(width: 44, height: 34)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(active ? 0.9 : 0.08)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(active ? name + " (\(L("attivo", "on")))" : name)
        .accessibilityLabel(name)
    }
}
