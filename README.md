# Tokenini

Tokenini is a native macOS 14+ menu bar app for checking subscription usage across five developer tools. It has no Dock icon. Open the menu bar item to see usage, remaining capacity and the next reset in local time.

<p>
  <img src="docs/screenshots/light.png" width="370" alt="Five usage cards with reset dates in light mode">
  <img src="docs/screenshots/dark.png" width="370" alt="Five usage cards with reset dates in dark mode">
</p>

The screenshots show the SwiftUI popover with illustrative account data. [Sponsor Tokenini on GitHub](https://github.com/sponsors/marcelrgberger).

## Start here

Build from source with Xcode 27 and XcodeGen 2.42 or later. Use an Apple Development signing identity for local runs with the Hardened Runtime and the embedded Sparkle framework. Select your own development team in Xcode if necessary.

```sh
brew install xcodegen
xcodegen generate
open Tokenini.xcodeproj
```

Run the Tokenini scheme. Choose **Scan Installed Tools** to check existing sign-ins, select subscriptions and finish setup. A **Sign in** button appears only when a CLI reports that authentication is required. An account saved by the older Gemini CLI is distinct from an active Antigravity sign-in.

- The indicator rotates through enabled providers in their configured order every five seconds. **Settings → General → Menu bar** also offers highest usage and a fixed provider. Choose **Icon + %** for a compact reading or **Icon + name + %** for the provider name as well. Both styles also work with highest usage and a pinned provider. A dash means no percentage was reported.
- Every row shows the provider logo and login status. Click a row to inspect the data source, CLI path, measurement time, exact local reset timestamp and reported counts. Expand or collapse all rows from the footer.
- Settings include provider ordering, automatic refresh every 5–15 minutes or manual refresh, warning thresholds, Launch at Login and an option to run setup again.
- Use **Settings → About → Check for Updates** to check for a new version. Release builds with a verification key use Sparkle. A local build without that key checks the latest public GitHub release on request and offers a link to the releases page. It cannot install updates automatically.
- The initial scan is read-only. Installation uses the selected Homebrew package only after a click. If Homebrew is absent, setup links to its official installer. Setup uses the Antigravity and Grok Build casks. When an older Grok command is already installed, setup keeps it and installs Grok Build with `--no-binaries`. The Sign in button targets the detected executable.

## Data sources and limits

| Provider | What Tokenini can verify |
| --- | --- |
| Codex | The CLI login command and app-server account and rate-limit responses. Each returned window is shown, even if a plan has only one. A recent local rollout event can serve as a fallback. |
| Claude | Claude Code reports the plan. To see official windows, expand Claude and choose **Enable Claude limits**. The optional status line is also available in Settings. It preserves the previous command and requires system jq. Quotas appear when Claude Code next supplies them. The fallback counts tokens in the most recently updated local session, including cache tokens, and is labelled **Local Estimate**. |
| Grok | Homebrew Grok Build uses `grok login` and reports plan usage via `grok usage --json` when supported by its background service. Tokenini recognizes Grok and Cursor sign-ins. Older versions can have a separate login. When `grok usage --json` directs you to `/usage`, Tokenini checks the most recent local session using `grok sessions list --all --limit 1` and `grok usage <session-id>`. It keeps the token total and observation time. No session identifier or title is saved. The session total does not reveal the plan, percentage or reset. Open `/usage` inside Grok for the allowance. |
| GitHub Copilot | GitHub CLI uses its existing sign-in for an undocumented GitHub endpoint. Plans may report credits or premium requests. The displayed percentage comes from the remaining allowance. Actual usage can exceed the included amount. A missing reset defaults to the first of the next month at midnight UTC, labelled **Derived**. |
| Gemini | [Antigravity CLI](https://antigravity.google/docs/cli/commands/usage/) uses `agy login --status` and `agy usage --json`. Only Gemini 5-hour and weekly windows reported by Google are displayed. On older Gemini CLI installations, Tokenini checks account metadata, probes for a dedicated usage command and can estimate a retry time from a local quota error. |

A reset stops the old percentage from being displayed. Countdown updates are local. Sleeping, being offline, or Low Power Mode pauses automatic requests. If a CLI changes its output, rescan after updating it.

### Homebrew setup for subscription limits

Install the tools you use. On a new machine the commands are `brew install --cask antigravity-cli` and `brew install --cask grok-build`. For existing Homebrew installations use `brew upgrade --cask` with the corresponding cask name. If another package already owns `grok`, use Tokenini setup for a side-by-side installation.

If prompted, run `agy login` or `grok login` in Terminal, or select **Sign in** on the provider card. With two Grok versions installed, use the button to target the Homebrew version. Refresh the card after signing in. Google and xAI project API keys have separate billing and are not used to obtain personal subscription limits.

## Credentials Policy

Tokenini uses existing CLI logins and local usage records. It never requests an API key, sends a model prompt to check usage, reads CLI credential stores, copies OAuth tokens or refreshes tokens on a CLI's behalf. Authentication is handled by the installed tools. No model API is used by the app. External CLIs can contact their services to obtain status.

Only non-secret preferences and usage snapshots are saved. The optional Claude command filters the payload down to numeric quota fields. Turn it off before uninstalling to remove the command from `~/.claude/settings.json`. Uninstalling the app does not edit CLI configuration. The app does not record raw CLI output or prompts.

```mermaid
flowchart LR
  A[Menu bar and setup] --> B[Refresh coordinator]
  B --> C[Provider actors]
  C --> D[Verified CLI binaries]
  C --> E[Local usage events]
  C --> F[Quota snapshots]
  F --> G[Local cache]
  G --> A
  F --> A
```

## Homebrew distribution

The following commands apply once a signed release and its matching tap entry have been published.

```sh
brew install --cask marcelrgberger/tap/tokenini
brew upgrade --cask tokenini
brew uninstall --zap --cask tokenini
```

## Development and release

```sh
xcodegen generate
xcodebuild -project Tokenini.xcodeproj -scheme Tokenini -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test
```

The test target uses redacted CLI excerpts and temporary test directories. See [fixture provenance](TokeniniTests/Fixtures/README.md) and the [release checklist](docs/RELEASE.md).

## Publisher and contacts

Open **Settings → About → Imprint** for the full offline notice in all 15 app languages. **Privacy & terms** covers data use, licence terms, support and security contacts. The same links are available before the first scan. See [the application profile and document versions](docs/LEGAL.md).

[GitHub Sponsors](https://github.com/sponsors/marcelrgberger) is optional. Every feature is free.

## License

[MIT](LICENSE) © 2026 DigitalFreedom Global LLC. [Sparkle 2.9.0 and bundled component notices](Tokenini/Licenses/Sparkle.txt) and the [GitHub Octicons licence](Tokenini/Licenses/Octicons.txt) are available offline under **Settings → About → Open Source Licenses**.

Provider marks identify compatible tools. They belong to their respective owners and are separate from the code licence. Codex and Claude use their macOS icons. The other sources are [Grok](https://grok.com/images/favicon.svg), [GitHub Copilot from Octicons](https://github.com/primer/octicons/blob/main/icons/copilot-24.svg) and [Gemini](https://www.gstatic.com/lamda/images/gemini_sparkle_4g_512_lt_f94943af3be039176192d.png). Tokenini is independent of these providers.
