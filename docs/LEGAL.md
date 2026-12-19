# Tokenini legal and privacy profile

Reviewed against the application code on 19 December 2026 for Tokenini 1.0.0. The source of company information is the DigitalFreedom legal repository at d4c57bb. This is an implementation record. Release approval, supported markets, country-specific consumer notices, the CRA assessment and legal review of the translations remain open.

| Question | Evidence and decision |
| --- | --- |
| Distribution | LICENSE, project.yml and the release workflow describe a free, directly distributed macOS utility. MIT governs the code. There is no checkout, paid unlock, subscription sale, app account, store distribution, organisation seat or trial. GitHub Sponsors is optional and external. |
| Content and models | Providers read usage and login status through installed tools and local records. The app does not host user content, submit inference requests, process health data or run an advertising, analytics or crash reporting SDK. There is no chat, content generation, push service or server-side profile. |
| Access and retention | Dashboard, SnapshotStore, StatusHook and LocalProvider use local settings, usage snapshots, optional filtered status-line values and local CLI files. The cache keeps the last snapshot for each selected provider. Switching off the status line removes the hook. Local data can be removed with the app stopped. External CLI tools and portals have independent storage. |
| Network | CLIs can contact their providers. Setup can launch a browser or Homebrew on request. The update feed and project links use GitHub. Support uses the DigitalFreedom portal. Contact forms have separate notices. |
| Scope | The direct-distribution build ships da, de, en, es, fi, fr, it, ja, ko, nb, nl, pl, pt, sv and tr. No app account deletion, purchase, model consent, beta store, health or subscription forms apply to this build. |

## In-app documents

The imprint is IMPRESSUM 1.5.2 of 30 November 2026. The English text is generated from website/IMPRESSUM.en.md. The translations reuse the matching company translations of that same revision (59e17cf, unchanged through d4c57bb). Norwegian uses the Bokmål localization. Each of the 15 localized HTML fragments contains sections 1–11 and links to the publisher's explanation of the LLC. Resync from the source when it changes. Check the version, address, representatives, filing ID, language, section count, links and unresolved placeholders in every bundle.

The app-specific disclosure uses SETTINGS_LEGAL_HUB 1.0.1, SUPPORT_AND_CONTACT 1.0.0, PRIVACY_POLICY 2.8.0, LEGAL_FRAMEWORK_OVERVIEW 1.3.1, TERMS_OF_SERVICE 2.3.2, EULA 1.4.2 (open-source precedence), SUPPORT_AND_UPDATE_POLICY 2.1.0 and TRADEMARK_DISCLAIMER 1.0.2. The MIT grant and actual dependency notices are available in full under Open Source Licenses. No proprietary licence terms are imposed on MIT code. The notices summarize applicable product facts. A full jurisdiction-by-jurisdiction assessment of the general templates is pending.
