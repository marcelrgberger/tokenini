# Tokenini

Native macOS menu bar app that shows your AI **subscription plan usage** at a glance: plan tier, used, remaining, and the exact reset countdown for Codex (ChatGPT), Claude, Grok, GitHub Copilot and Gemini.

## How it works

- Reads usage from the AI CLIs you already have installed and logged in (Codex CLI, Claude Code, Grok CLI, GitHub CLI / Copilot CLI, Gemini CLI). **No API keys needed.**
- For every subscription: plan / tier name, used % and remaining % per window (e.g. 5 hours, 7 days, monthly), and the exact reset time.
- First-run onboarding detects installed CLIs, asks which subscriptions you use, and offers 1-click installation of missing CLIs via Homebrew (with a guided Homebrew install if needed, only on your click).
- Native Swift / SwiftUI, macOS 14 Sonoma or later, menu bar only.

## Planned Installation

\`\`\`bash
brew install --cask marcelrgberger/tap/tokenini
\`\`\`

## Status

Planning complete. Implementation starts in a dedicated build session.
