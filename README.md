# AI Limits

A small macOS menu bar app that shows your Claude usage limits.

- **Menu bar:** the rounded border fills from 0 to 100% of the 5-hour window, with the value in the middle. Green on pace, orange when you are burning faster than average, red from 90%.
- **Panel:** 5-hour window, weekly limit and per-model weekly limits (e.g. Fable) when your plan has them, each with its time to reset.
- **Signed out:** the icon changes and a click starts `claude auth login`.
- Refreshes every minute and can open at login.

The interface follows the macOS language: Italian or English.

It checks GitHub for a new release once a day and can update itself from the panel (click the version number to check now).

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
