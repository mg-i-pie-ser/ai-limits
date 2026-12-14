import Foundation

/// The services whose limits can be shown.
enum Provider: String, CaseIterable, Identifiable {
    case claude, codex, gemini, cursor, copilot

    var id: String { rawValue }

    var name: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "Codex"
        case .gemini: return "Gemini"
        case .cursor: return "Cursor"
        case .copilot: return "GitHub Copilot"
        }
    }

    /// Short name for the tab chips.
    var tabName: String { self == .copilot ? "Copilot" : name }

    /// Two letters shown next to the icon in the menu bar when several providers are active.
    var code: String {
        switch self {
        case .claude: return "CL"
        case .codex: return "CX"
        case .gemini: return "GM"
        case .cursor: return "CR"
        case .copilot: return "CP"
        }
    }

    var signedOutText: String {
        switch self {
        case .claude:
            return L("Non hai effettuato l'accesso a Claude.", "You are not signed in to Claude.")
        case .codex:
            return L("Accesso a Codex non trovato. Accedi con la CLI di Codex.",
                     "Codex sign-in not found. Sign in with the Codex CLI.")
        case .gemini:
            return L("Accesso a Gemini non trovato. Accedi con la CLI di Gemini.",
                     "Gemini sign-in not found. Sign in with the Gemini CLI.")
        case .cursor:
            return L("Cursor non è connesso: apri l'app Cursor e accedi.",
                     "Cursor is not signed in: open the Cursor app and sign in.")
        case .copilot:
            return L("Accesso GitHub non trovato. Accedi con gh auth login.",
                     "GitHub sign-in not found. Sign in with gh auth login.")
        }
    }

    var signInButton: String {
        self == .cursor ? L("Apri Cursor", "Open Cursor") : L("Accedi…", "Sign in…")
    }

    var expiredText: String {
        L("Accesso scaduto: usa \(name) per rinnovarlo, oppure accedi di nuovo.",
          "Sign-in expired: use \(name) to renew it, or sign in again.")
    }

    /// Command run in Terminal to sign in (nil for apps that are opened instead).
    var signInCommand: String? {
        switch self {
        case .claude: return "claude auth login"
        case .codex: return "codex login"
        case .gemini: return "gemini"
        case .copilot: return "gh auth login"
        case .cursor: return nil
        }
    }
}

struct ProviderData {
    var state: UsageState = .loading
    var limits: [Limit] = []
    var updatedAt: Date?
}
