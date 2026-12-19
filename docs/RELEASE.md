# Release checklist

The Dev Build Check workflow builds and tests feature branches and pull requests. The release workflow is manual, restricted to main, and uses the release environment. Pushing main alone does not publish an app.

## One-time setup

Configure a GitHub environment named `release` with a main-only branch rule and required review. Put the following secrets in that environment.

| Name | Purpose |
| --- | --- |
| MACOS_DEVELOPER_ID_CERTIFICATE_BASE64 | Developer ID Application certificate and private key exported as a Base64 P12 |
| MACOS_DEVELOPER_ID_CERTIFICATE_PASSWORD | P12 password |
| MACOS_GITHUB_KEYCHAIN_PASSWORD | Temporary CI keychain |
| MACOS_APPSTORE_API_KEY_BASE64 | Base64 App Store Connect key for notarization |
| MACOS_APPSTORE_API_KEY_ID | Key ID |
| MACOS_APPSTORE_API_ISSUER_ID | Issuer ID |
| SPARKLE_PRIVATE_KEY | Tokenini-specific Sparkle signing key |
| HOMEBREW_TAP_DEPLOY_KEY | SSH private key paired with a write-enabled deploy key on marcelrgberger/homebrew-tap only |

Set the GitHub Actions variable `SPARKLE_PUBLIC_KEY` to the matching public key. The workflow checks the exported app for that key and the Developer ID Application identity of DigitalFreedom Global LLC, team `7TSZJCJY88`. Keep all private values out of the checkout and build logs.

## Before publishing

- [ ] Confirm the branch, marketing version and increasing build number in project.yml. Verify the app builds and tests pass on CI.
- [ ] Compare every available window with the corresponding tool. Check an unauthenticated profile and the unavailable and expired states.
- [ ] Exercise sign-in handoff, missing Homebrew, a cancelled install, local status-line chaining, opt-out and an unsupported binary.
- [ ] Check the menu in light and dark appearance, all indicator modes, cached opening time, offline recovery, sleep, wake and Low Power Mode.
- [ ] Check Login Items after a reboot and a cask upgrade. Inspect Console, preferences, cache, fixtures and crash reports for sensitive data.
- [ ] Verify the release environment, Apple signing identity, update key pair and tap permissions. Confirm approval to publish.

## Distribution

1. Dispatch **Build and release** on main. The job tests, archives, exports, notarizes and staples the app, creates the ZIP and signed DMG and notarizes and staples the DMG.
2. The workflow renders the tap cask and README from the final DMG, checks the cask, publishes the GitHub release and pushes the tap change. If the tap push fails, recover from the published DMG with `ruby scripts/update-tap.rb /path/to/homebrew-tap /path/to/Tokenini.dmg` at the matching tag. Verify the diff and digest before pushing.
3. On a clean Mac, validate the artifact and installed app.

```sh
xcrun stapler validate Tokenini.dmg
brew install --cask marcelrgberger/tap/tokenini
spctl --assess --type execute /Applications/Tokenini.app
xcrun stapler validate /Applications/Tokenini.app
```

Check the published appcast and Sparkle update flow. Verify upgrade, binary rediscovery, and uninstall with a disposable user profile. Disable the optional status line before removing the app.

## Homebrew acceptance

After the tap update, dispatch [Homebrew installation check](../.github/workflows/homebrew-check.yml) on `main`. A fresh GitHub-hosted Mac installs the previous cask, upgrades it, verifies the version, signing team, Gatekeeper assessment and stapled ticket, compares saved preferences and tests removal with `--zap`. For the first release only, the runner installs the same signed DMG with a temporary local cask version of `0.0.0`. That checks Homebrew's upgrade path with one app build.

On an interactive test Mac, enable Launch at Login and verify the app appears in System Settings → General → Login Items. Quit the app, upgrade, reopen it and confirm the provider paths, login states and login item. Sign out and back in to verify automatic launch from `/Applications/Tokenini.app`. Preserved preferences alone cannot confirm automatic launch.
