# AI Limits

A small macOS menu bar app that shows your Claude usage limits.

- **Menu bar:** the rounded border fills from 0 to 100% of the 5-hour window, with the value in the middle. Green on pace, orange when you are burning faster than average, red from 90%.
- **Panel:** 5-hour window, weekly limit and per-model weekly limits (e.g. Fable) when your plan has them, each with its time to reset.
- **Signed out:** the icon changes and a click starts `claude auth login`.
- Refreshes every minute and can open at login.

The interface follows the macOS language: Italian or English.

It checks GitHub for a new release once a day and can update itself from the panel (click the version number to check now).

## Screenshots

<p align="center">
  <img src="docs/panel-claude.png" width="330" alt="Claude panel with the 5-hour window, weekly and per-model limits">
  <img src="docs/panel-codex.png" width="330" alt="Codex panel, with one menu bar icon per provider">
</p>
<p align="center">
  <img src="docs/panel-advanced.png" width="330" alt="Advanced tab: refresh interval, open at login and providers">
</p>

## Providers

Claude is on by default. In the **Advanced** tab (gear icon) you can also turn on Codex, Gemini, Cursor and GitHub Copilot, set the refresh interval (1 minute by default), choose whether the values show the used share (0% → 100%, the default) or the remaining one (100% → 0%), and choose whether the app opens at login. With more than one provider active you get one menu bar icon each, tagged with a two-letter code (CL, CX, GM, CR, CP).

Each provider reads the sign-in that its own tool already stored on your Mac, and only talks to that provider's servers:

| Provider | Where the sign-in comes from | Limits shown |
| --- | --- | --- |
| Claude | Claude Code (Keychain) | 5-hour, weekly, per-model weekly |
| Codex | `~/.codex/auth.json` | 5-hour and weekly windows |
| Gemini | `~/.gemini/oauth_creds.json` (Gemini CLI) | Pro and Flash daily quota |
| Cursor | The Cursor app's local session | Plan and on-demand usage |
| GitHub Copilot | Copilot sign-in or `gh auth token` | Premium requests this month |

None of these services documents these endpoints, so a provider can stop working when its service changes; the app then shows a message instead of numbers. Gemini and Cursor sign-ins expire quickly: opening the tool once renews them.

## Requirements

- macOS 13 or later, Apple Silicon
- [Claude Code](https://code.claude.com), signed in with a Claude subscription

## Install

1. Download `AILimits-arm64.zip` from the [latest release](https://github.com/mg-i-roc-maz/ai-limits/releases/latest) and unzip it.
2. Move **AI Limits** to Applications and open it.

> [!IMPORTANT]
> The app is not signed with an Apple Developer ID, so macOS will warn you about an unidentified developer the first time. Allow it in System Settings → Privacy & Security → Open Anyway, or run `xattr -dr com.apple.quarantine "/Applications/AI Limits.app"`.

### Build from source

Needs the Apple Command Line Tools (`xcode-select --install`). Clone the repository and run `bash install.command`.

## How it works, and what to know before using it

- It reads the access token that Claude Code stores in your Keychain (`Claude Code-credentials`). It never changes it, and sends it only to `api.anthropic.com`.
- It calls `https://api.anthropic.com/api/oauth/usage`, which is **not a documented API**: it can change or stop working at any time.
- Anthropic states that subscription sign-in is intended for Claude Code and its own apps ([details](https://code.claude.com/docs/en/legal-and-compliance)). Using it from this app is at your own risk.

This is a personal project, not affiliated with or endorsed by Anthropic.
