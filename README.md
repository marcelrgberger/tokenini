# Tokenini

**See which subscription is closest to its limit and when it resets, right from the macOS menu bar.** Tokenini brings Codex, Claude, Grok, GitHub Copilot and Gemini into one view. It uses the command-line tools you already sign in to. The app is free, open source and runs on macOS Sonoma 14 or later.

[Install](#install) · [Provider setup](#provider-setup) · [Troubleshooting](#troubleshooting) · [Architecture](#architecture) · [Build and test](#build-and-test) · [Release checklist](docs/RELEASE.md) · [Sponsor](https://github.com/sponsors/marcelrgberger)

<p align="center">
  <img src="docs/screenshots/light.png" width="46%" alt="Light appearance with five subscription cards, usage percentages and local reset times">
  <img src="docs/screenshots/dark.png" width="46%" alt="Dark appearance with blue, amber and red usage bars and five signed-in providers">
</p>

The screenshots use the app's SwiftUI views with illustrative data. Your plan determines which limits appear.

## Install

### Homebrew

Install from the [publisher's tap](https://github.com/marcelrgberger/homebrew-tap) and open the app.

```sh
brew tap marcelrgberger/tap
brew install --cask marcelrgberger/tap/tokenini
open /Applications/Tokenini.app
```

If Homebrew requests trust, review the [cask](https://github.com/marcelrgberger/homebrew-tap/blob/main/Casks/tokenini.rb), then run `brew trust --cask marcelrgberger/tap/tokenini` and repeat the install command. This grants trust to the named cask only.

### Disk image

Download **Tokenini.dmg** from [GitHub Releases](https://github.com/marcelrgberger/tokenini/releases/latest), open it and drag Tokenini into Applications. Launch it there. Look for its icon in the menu bar. Tokenini has no Dock icon.

## First launch

1. Choose **Scan Installed Tools**. A scan checks installed tools and login status separately. It leaves existing sign-ins in place.
2. Select your subscriptions. **Install** runs Homebrew for the chosen CLI. If Homebrew itself is missing, setup links to its installer.
3. Choose **Sign in** if prompted. The selected tool handles authentication in Terminal. Return to Tokenini and rescan if the provider still needs attention.
4. Choose **Done**. Open the menu bar item to see all enabled providers. You can reopen setup under **Settings → Providers → Run setup again**.

<p align="center"><img src="docs/screenshots/setup.png" width="680" alt="Setup showing three existing logins, a Copilot sign-in action and the Antigravity installer for Gemini"></p>

## Provider setup

Install only the tools you use. Each row lists the Homebrew command for a new installation and the sign-in command for an unauthenticated account.

| Subscription | Install | Sign in | What to expect |
| --- | --- | --- | --- |
| Codex | `brew install --cask codex` | `codex login` | Plan and available windows from the app-server account and rate-limit responses |
| Claude | `brew install --cask claude-code` | `claude` | Plan from Claude Code and optional usage windows from its status line |
| Grok | `brew install --cask grok-build` | `grok login` | Plan, percentage and reset from Grok Build when its background service reports them |
| GitHub Copilot | `brew install gh` | `gh auth login` | Credits or premium requests, including unlimited plans where reported |
| Gemini | `brew install --cask antigravity-cli` | `agy login` | Gemini limits from [Antigravity CLI](https://antigravity.google/docs/cli/commands/usage/) |

**Claude limits.** Expand the Claude card and select **Enable Claude limits**. The optional hook needs `/usr/bin/jq`. It chains an existing command-based status line and stores only filtered numeric limit fields. The next status-line event from Claude Code supplies the reading. With no reported windows, Tokenini can show a **Local Estimate** from the latest session. A session token count cannot predict a subscription percentage.

**Grok versions.** Grok Build supports both Grok and Cursor sign-in messages. Some older installations expose plan usage only through the interactive `/usage` command. In that case Tokenini can display the latest session's token total and observation time. If an older CLI owns `grok`, setup can install the Homebrew cask alongside it using `--no-binaries`. Use the card's sign-in button to target the detected binary.

**Gemini accounts.** Tokenini checks `agy login --status`, then reads `agy usage --json`. It displays only the reported Gemini five-hour and weekly windows. Other model groups are excluded. An older Gemini CLI can expose saved account metadata even when Antigravity needs its own login. The legacy fallback checks for a dedicated usage command and can estimate a retry time from a local quota error.

**Copilot billing.** The GitHub CLI reads the undocumented `/copilot_internal/user` endpoint. A credit count can exceed the included allowance while the remaining percentage stays at zero. If the reset is missing, Tokenini marks the first day of the next month at 00:00 UTC as **Derived**.

## Reading the menu

Select a card to see its source, CLI path, measurement time, last refresh and exact reset timestamps where available. **Expand all** and **Collapse all** apply to every enabled provider.

<p align="center"><img src="docs/screenshots/details.png" width="410" alt="Expanded Codex card with separate five-hour and weekly limits, resets, source and CLI details"></p>

| Display | Meaning |
| --- | --- |
| **Used** and **Left** | The consumed and remaining share of one quota window. Each window has its own clock. |
| **Reset** | A local date and countdown. After expiry the old percentage disappears. Automatic mode schedules a fresh reading. |
| **Observed** and **Updated** | When the source measured usage and when Tokenini read it. Refreshing a saved reading can leave its observation time unchanged. |
| **Stale** | The observation is old or the latest fetch failed. Check the timestamps before relying on it. |
| **Estimated** or **Derived** | A local estimate or a calculated date. Neither is a confirmed reset supplied by the provider. |
| **∞** | The provider explicitly reported an unlimited allowance. |
| **–** or **Quota unavailable** | No current percentage is available. A genuine zero is shown as 0%. |

### Menu bar and settings

| General | Providers |
| --- | --- |
| <img src="docs/screenshots/settings.png" width="400" alt="General settings with refresh interval, rotation, compact style and warning thresholds"> | <img src="docs/screenshots/providers.png" width="400" alt="Provider switches, reorder controls, Claude status line and setup shortcut"> |

**Rotate every 5 seconds** cycles through enabled providers in the order you set. **Highest usage** selects the largest current percentage across all enabled windows. Pin one provider to see only its most-used current window. Rotation and local countdowns run independently of network refreshes.

Choose **Icon**, **Icon + %**, **Icon + name + %** or **Mini bar**. The default warning and critical thresholds are 80% and 95%. The default refresh interval is ten minutes. Choose 5–15 minutes or **Manual**. The refresh button at the top requests all enabled providers. Each expanded card also has a refresh button.

The menu supports light and dark appearance. Usage bars, percentage changes and disclosure controls follow the macOS Reduce Motion setting. **Launch at Login** uses the macOS login-item service.

## Troubleshooting

| Symptom | Next step |
| --- | --- |
| Installed, but no window opens | Look in the top menu bar. Use the gear button to open Settings. |
| A provider is missing | Enable it in **Settings → Providers**. Run setup again after changing a CLI installation. |
| Signed in but no quota | Expand the card. Check which executable is in use, its data source and the provider notes above. |
| Claude stays stale after refresh | Check the status-line switch and wait for a new Claude Code status-line event. |
| Grok shows session tokens only | Check `grok --version` and `grok usage --json`. Update the Homebrew cask with `brew upgrade --cask grok-build` if needed. |
| Gemini shows an account but no limit | Check `agy login --status`. If signed in, inspect `agy usage --json`. Accounts can have just one window. |
| Unsupported CLI version | Update the affected CLI, then rescan. A rescan clears cached detection and schema failures. |
| Refresh appears paused | Check network connectivity, Low Power Mode, manual refresh and any provider rate limit. |

When reporting a problem, include the app version, macOS version, CLI version and a redacted screenshot. In **Settings → About**, double-click the app icon to reveal build information. Keep account identifiers, session content, environment variables and raw CLI output out of public issues.

## Credentials Policy

Tokenini has no account server, analytics SDK or model API key field. It asks installed tools for status and never sends a model prompt to measure usage. Tokenini does not read OAuth token stores, copy credentials or perform token refresh on behalf of a CLI. The tools manage their own authentication and may contact their providers.

| Location | Data |
| --- | --- |
| macOS preferences for `za.co.digitalfreedom.Tokenini` | Provider selection, order, thresholds, display style and setup state |
| `~/Library/Application Support/Tokenini/snapshots.json` | Latest normalized readings for enabled providers |
| `~/Library/Application Support/Tokenini/Claude/limits.json` | Optional filtered status-line values |
| `~/.claude/settings.json` | Optional command hook. Disable it in Settings to restore the previous command. |

Local fallback readers can inspect Codex rollout records, Claude session files and Gemini settings, account metadata and logs. They do not save chat transcripts in the snapshot cache. Update checks use GitHub. Support, sponsorship and the provider tools use their own services.

## Updates and removal

Choose **Settings → About → Check for Updates** to use Sparkle in a signed release. A development build without the public verification key can check GitHub release metadata and open the releases page. It cannot install an update automatically.

For a Homebrew installation, quit Tokenini before upgrading and reopen it afterwards.

```sh
brew update
brew upgrade --cask tokenini
open /Applications/Tokenini.app
```

Before uninstalling, disable **Claude status line** and **Launch at Login**, then quit Tokenini. Use `brew uninstall --cask tokenini` to keep local settings or `brew uninstall --zap --cask tokenini` to remove the app's support directory, preferences and caches as well. The provider CLIs and their accounts remain separate.

## Architecture

[TokeniniApp](Tokenini/App/TokeniniApp.swift) creates a SwiftUI menu bar extra and a Settings scene. The app delegate owns one [Dashboard](Tokenini/App/Dashboard.swift) on the main actor. It restores the local cache, coordinates setup and schedules refreshes. Each [LocalProvider](Tokenini/Providers/LocalProvider.swift) actor isolates provider-specific state. The views consume the same [usage model](Tokenini/Models/Usage.swift) regardless of the data source.

### Classes and responsibilities

```mermaid
classDiagram
    direction TB
    class Dashboard {
        +Preferences preferences
        +Setup setup
        +start()
        +scan(onboarding)
        +refresh(reason, only)
        +select(ids)
    }
    class LocalProvider {
        <<actor>>
        +ProviderID id
        +detect()
        +loginState(binary)
        +fetch()
    }
    class UsageProvider {
        <<protocol>>
        +detect()
        +fetch()
    }
    class RefreshCoordinator {
        <<actor>>
        +refresh(provider, reason)
        +pause(reason, enabled)
        +reset()
    }
    class UsageSnapshot {
        +ProviderID providerId
        +AuthState authState
        +Source source
        +Date observedAt
        +Date fetchedAt
        +nextReset(after)
        +stale(at, interval)
    }
    class QuotaWindow {
        +String label
        +ResetPrecision resetPrecision
        +percent(at)
        +expired(at)
    }
    AppDelegate *-- Dashboard
    Popover --> Dashboard
    SetupView --> Dashboard
    SettingsView --> Dashboard
    Dashboard *-- Preferences
    Dashboard *-- RefreshCoordinator
    Dashboard *-- SnapshotStore
    Dashboard *-- FileMonitor
    Dashboard *-- "5" LocalProvider
    RefreshCoordinator ..> UsageProvider
    UsageProvider <|.. LocalProvider
    LocalProvider ..> BinaryResolver
    LocalProvider ..> CLIRunner
    LocalProvider ..> UsageSnapshot
    SnapshotStore ..> UsageSnapshot
    UsageSnapshot *-- "0..1" PlanInfo
    UsageSnapshot *-- "0..*" QuotaWindow
```

[Preferences](Tokenini/Models/Preferences.swift) selects a menu bar value from unexpired windows. A snapshot can have no plan and no windows. This lets a verified sign-in coexist with an unavailable allowance. The command runner uses a restricted environment, bounded output, a timeout and a child process group for cancellation.

### Setup flow

```mermaid
flowchart TD
    Start[First launch or repeat setup] --> Scan[Scan tools and desktop apps]
    Scan --> Check{Compatible CLI found?}
    Check -->|Yes| Login[Check existing sign-in]
    Check -->|No| Choice{Install selected?}
    Choice -->|No| Select[Choose enabled providers]
    Choice -->|Yes| Brew{Homebrew available?}
    Brew -->|Yes| Install[Run selected package install]
    Brew -->|No| Installer[Offer official Homebrew installer]
    Installer --> Scan
    Install --> Scan
    Login -->|Sign-in needed| Terminal[User opens CLI login in Terminal]
    Terminal --> Scan
    Login -->|Keep current state| Select
    Select --> Save[Save selection and refresh]
```

### Refresh flow

```mermaid
sequenceDiagram
    participant UI as Menu
    participant D as Dashboard
    participant R as RefreshCoordinator
    participant P as LocalProvider
    participant C as CLI or local records
    participant S as SnapshotStore
    D->>S: Load saved readings at startup
    S-->>D: Last snapshots
    UI->>D: Open menu or request refresh
    D-->>UI: Display available readings
    loop Each eligible provider
        D->>R: Request refresh
        alt Paused, blocked, too soon or backing off
            R-->>D: Cached snapshot if available
        else Request already running
            R-->>D: Await shared result
        else Ready
            R->>P: Fetch usage
            P->>C: Run status command or read records
            C-->>P: Provider data
            P-->>R: Normalized snapshot or typed error
            R-->>D: Snapshot, state change or failed refresh
        end
        opt Snapshot available
            D->>S: Save current enabled snapshots
            D-->>UI: Update cards and indicator
        end
    end
```

The [refresh coordinator](Tokenini/Services/RefreshCoordinator.swift) coalesces concurrent requests per provider. Menu and file events have a 60-second freshness guard. Background polling adds jitter. Transient errors use exponential backoff and respect longer retry delays. A schema mismatch can suspend a provider until the next scan. Sleep, offline state and Low Power Mode pause requests. [File monitoring and snapshot storage](Tokenini/Services/FileMonitor.swift) run independently of the visible countdown.

## Build and test

Use Xcode 27, Swift 6 and XcodeGen 2.42 or later. [project.yml](project.yml) defines the targets and pins Sparkle. The macOS deployment target is 14.0. Select your own development team in Xcode for a local signed run.

```sh
git clone https://github.com/marcelrgberger/tokenini.git
cd tokenini
brew install xcodegen
xcodegen generate
open Tokenini.xcodeproj
```

Select the **Tokenini** scheme and run it. A targeted provider test from the project root uses the fixture bundle and needs no live account.

```sh
xcodebuild -project Tokenini.xcodeproj -scheme Tokenini \
  -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO \
  -only-testing:TokeniniTests/ProviderTests test
```

| Path | Responsibility |
| --- | --- |
| [App](Tokenini/App) | Menu scene, app lifecycle, refresh scheduling and settings windows |
| [Models](Tokenini/Models) | Provider identity, readings, preferences and setup state |
| [Providers](Tokenini/Providers) | Login checks, CLI adapters, parsers and local fallbacks |
| [Services](Tokenini/Services) | Process management, detection, refresh policy, file watches, update checks and the optional hook |
| [Views](Tokenini/Views) | Setup, popover, settings, legal notices and licences |
| [Tests](TokeniniTests) | Redacted [fixtures](TokeniniTests/Fixtures/README.md), parser contracts, process timeouts and refresh behaviour |
| [Scripts](scripts) | Release packaging and Homebrew cask generation |

## Release pipeline

The [development check](.github/workflows/dev-build-check.yml) builds and tests changes. The [release workflow](.github/workflows/build-and-release.yml) runs manually on `main`. A push alone does not publish an app. Maintainers should follow the [release checklist](docs/RELEASE.md). The [Homebrew installation check](.github/workflows/homebrew-check.yml) verifies upgrades, saved settings and removal on a disposable Mac.

```mermaid
flowchart TD
    A[Manual dispatch on main] --> B[Generate project and run tests]
    B --> C[Check version and build number]
    C --> D[Archive and export with Developer ID]
    D --> E[Notarize and staple the app]
    E --> F[Package ZIP and sign Sparkle update]
    E --> G[Build and sign disk image]
    G --> H[Notarize and staple the DMG]
    F --> I[Validate feed and Homebrew cask]
    H --> I
    I --> J[Publish GitHub Release]
    J --> K[Update Homebrew tap with DMG SHA-256]
    J --> L[Serve appcast and ZIP to Sparkle]
```

The DMG is the installer for Homebrew and manual downloads. Sparkle uses the signed ZIP and the appcast. A release must keep the same update signing identity so existing installations can verify the next version.

## Publisher and contacts

Open **Settings → About → Imprint** for the full offline notice in all 15 app languages. **Privacy & terms** covers data use, licence terms, support and security contacts. The same links are available before the first scan. See [the application profile and document versions](docs/LEGAL.md).

[GitHub Sponsors](https://github.com/sponsors/marcelrgberger) is optional. Every feature is free.

## License

[MIT](LICENSE) © 2026 DigitalFreedom Global LLC. [Sparkle 2.9.0 and bundled component notices](Tokenini/Licenses/Sparkle.txt) and the [GitHub Octicons licence](Tokenini/Licenses/Octicons.txt) are available offline under **Settings → About → Open Source Licenses**.

Provider marks identify compatible tools. They belong to their respective owners and are separate from the code licence. Codex and Claude use their macOS icons. The other sources are [Grok](https://grok.com/images/favicon.svg), [GitHub Copilot from Octicons](https://github.com/primer/octicons/blob/main/icons/copilot-24.svg) and [Gemini](https://www.gstatic.com/lamda/images/gemini_sparkle_4g_512_lt_f94943af3be039176192d.png). Tokenini is independent of these providers.
