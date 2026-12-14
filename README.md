# Permissions Auditor

A native macOS app that shows **which privacy permissions (TCC) every app on your Mac has** — camera,
microphone, screen recording, Full Disk Access, accessibility, location and more — in one list,
and lets you **revoke** them or **clean up** leftovers from apps you have already deleted.

Think of it as *System Settings → Privacy & Security*, but with every app and every permission on a
single screen, with filters, search, export and batch actions.

> Requires **macOS 26 Tahoe**. Built with SwiftUI and Liquid Glass.
>
> **macOS 27 is not supported.** Apple moved the per-user privacy database into a container that only
> the system can read — Full Disk Access no longer opens it, and there is no public API to list those
> permissions ([release notes](https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes):
> *"Apps can no longer access the local TCC database directly."*). On macOS 27 the app shows a screen
> explaining this instead of a half-empty list.

## Features

- **One list of all grants.** Reads both TCC databases (per-user and system-wide) and groups the
  grants by app, with icon and name.
- **Permission chips.** Click a chip to jump straight to the matching pane in System Settings;
  click ✕ to revoke that single permission. Denied permissions are shown struck through (optional).
- **Origin badge.** Tells Apple components apart from third-party apps by **code signature**, not by
  bundle id (which anyone can fake).
- **Presence badge.** `found` / `not found` — does the app still exist? Click the badge to see the
  evidence: app bundle, executable on disk, running process, launchd item, Spotlight index.
- **Orphan cleanup.** Removes grants left behind by uninstalled apps — something `tccutil` normally
  refuses to do (see [how it works](docs/10-revocation.md)).
- **Batch revoke.** Select several apps and *Flush* all their permissions at once.
- **Filters and search.** By permission type (match any / all), origin, presence; show or hide denied.
- **Export.** The current (filtered) list as CSV or JSON.
- **Transparent.** Before anything is revoked you see the exact `tccutil` commands that will run.
- **Local only.** No network access, no telemetry — the app never sends anything anywhere.

## Install

### Homebrew (recommended)

```sh
brew install --cask karpulix/tools/permissions-auditor
```

Upgrade with `brew upgrade --cask permissions-auditor`.

### Manual download

Download `PermissionsAuditor-<version>.zip` from
[Releases](https://github.com/karpulix/macos-permission-auditor/releases), unzip it, move
`PermissionsAuditor.app` to `/Applications`, then clear the quarantine flag (see the next section for why):

```sh
xattr -dr com.apple.quarantine /Applications/PermissionsAuditor.app
```

## About signing and Gatekeeper

Release builds are signed with the project's own **self-signed certificate**. They are **not
notarized** by Apple (that requires a paid Apple Developer membership). As a result, macOS
Gatekeeper blocks a freshly downloaded copy until the quarantine flag is removed; the Homebrew cask
does this for you after install.

What this means in practice:

- The code is fully open — you can read it and [build it yourself](#build-from-source).
- Every release is signed with the **same** certificate. macOS ties the Full Disk Access grant to
  the app's signature, so a stable certificate means **you grant Full Disk Access once** and it
  survives `brew upgrade`.
- You can verify a build's signature:
  ```sh
  codesign -dv --verbose=2 /Applications/PermissionsAuditor.app   # Authority=Permissions Auditor Release Signing (self-signed)
  ```

## First launch: Full Disk Access

macOS keeps permission records in protected SQLite databases (`TCC.db`). Reading them requires
**Full Disk Access**. On first launch the app shows an onboarding screen:

1. Click **Open Full Disk Access Settings**.
2. Turn on **Permissions Auditor** in the list.
3. Return to the app and click **Re-check**.

The app does **not** request any other permission. It only reads the TCC databases; changes go
through Apple's own `tccutil`, because the databases themselves are write-protected by SIP.

## How revoking works

- `tccutil reset` makes macOS **forget** a decision (allow or deny alike). The app will ask for the
  permission again the next time it needs it. It does not block the app forever.
- For apps that are no longer installed, `tccutil` rejects the unknown bundle id. Permissions Auditor
  then briefly creates an empty stub `.app` with that bundle id in `~/Applications`, registers it with
  LaunchServices, runs the reset, and removes the stub. The confirmation dialog tells you when this
  will happen.
- Grants recorded by **path** (command-line tools) cannot be reset — `tccutil` only accepts bundle ids.

Details: [docs/10-revocation.md](docs/10-revocation.md).

## Build from source

Requirements: macOS 26 to build and run (on macOS 27 it builds, but only shows the unsupported screen), Xcode 26+, [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
git clone https://github.com/karpulix/macos-permission-auditor.git
cd macos-permission-auditor
xcodegen generate
xcodebuild -project PermissionsAuditor.xcodeproj -scheme PermissionsAuditor \
           -configuration Release -derivedDataPath build build
open build/Build/Products/Release/PermissionsAuditor.app
```

The `.xcodeproj` is generated from [`project.yml`](project.yml) and is not committed. Local builds are
ad-hoc signed by default; to keep the Full Disk Access grant across rebuilds, sign with a stable
identity — see [docs/02-build-and-run.md](docs/02-build-and-run.md).

Debug builds are a separate app, **Permissions Auditor Dev** (`com.karpulix.PermissionsAuditor.dev`), so
they can run next to the Homebrew install with their own Full Disk Access grant. A self-built Release
uses the same bundle id as the Homebrew app: install one or the other, not both.

## Documentation

The [docs](docs/README.md) explain the app from the ground up, aimed at people who have never written a
macOS app:

- [Overview](docs/01-overview.md) · [Build and run](docs/02-build-and-run.md) ·
  [Architecture](docs/03-architecture.md) · [macOS concepts: TCC, FDA, SIP, launchd, code signing](docs/04-tcc-concepts.md)
- Code reference: [Models](docs/05-models.md) · [Services](docs/06-services.md) ·
  [ViewModel](docs/07-viewmodel.md) · [Views](docs/08-views.md)
- Deep dives: [Presence and Origin](docs/09-presence-origin.md) · [Revocation](docs/10-revocation.md) ·
  [Glossary](docs/11-glossary.md)
- [Releasing](docs/releasing.md) (for maintainers) · [Original design spec](docs/design-spec.md)

## License

[MIT](LICENSE)
