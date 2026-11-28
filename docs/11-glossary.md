# 11 — Glossary

Short definitions. Details are behind the links to the other pages.

## macOS / the system

- **TCC** (Transparency, Consent, and Control) — the macOS privacy subsystem; stores "may this app
  access X" decisions in the SQLite databases `TCC.db`. → [04](04-tcc-concepts.md)
- **`TCC.db`** — a TCC SQLite database. There are two: per-user and system. Table `access`.
- **FDA** (Full Disk Access) — the permission required to read another app's `TCC.db`. Tied to the
  app's code signature.
- **SIP** (System Integrity Protection) — integrity protection; forbids writing to `TCC.db` directly.
- **`tccutil`** — a system tool; the only way to reset permissions. → [10](10-revocation.md)
- **launchd** — the system for starting background processes. A **LaunchDaemon** (system) /
  **LaunchAgent** (per-user) is described by a `.plist` file with a `Label` and a `Program`.
- **`launchctl`** — controls launchd; `launchctl list` shows loaded jobs (status `78` = the binary can't
  start → often a "zombie").
- **bundle id** — an app identifier, e.g. `com.apple.Safari`. In TCC it usually equals the `client` field.
- **`client` / `client_type`** — in the `access` table: who got access and how it is specified
  (0 = bundle id, 1 = path).
- **`auth_value`** — permission status: 0 denied, 2 allowed, 3 limited, 1 unknown.
- **`csreq`** — a binary fingerprint of the client's code-signing requirement, stored in TCC.
  → [09](09-presence-origin.md#origin)
- **code signing** — a cryptographic signature on an app that identifies its developer.
- **designated requirement** — the rule macOS uses to decide whether two builds are "the same app"
  (e.g. bundle id + signing certificate). TCC grants, including FDA, are tied to it.
- **`anchor apple`** — a signing requirement: "signed by Apple's OS chain" = a system component.
- **`anchor apple generic`** — "signed by any certificate from Apple's chain" = third parties included.
- **Team ID** — the developer team identifier in a certificate (e.g. `5HD2ARTBFS`).
- **Apple Mac OS Application Signing** — the leaf certificate of Apple's first-party App Store apps.
- **`mdfind` / Spotlight** — the macOS index/search; we use it to find a bundle by bundle id.
- **`lsregister` / LaunchServices** — the macOS app registry (what opens what, where each app is).
- **`NSWorkspace`** — an AppKit class: find an app by bundle id, get an icon. Requires the main thread.
- **`NSRunningApplication`** — running apps; a reliable "is it running" check.
- **SF Symbol** — a system icon glyph (`"camera"`, `"lock"`); used for the chips.
- **`x-apple.systempreferences:` deep link** — a URL that opens a specific System Settings pane.

## Swift / SwiftUI

- **`struct` / `enum` / `class`** — types. `struct`/`enum` are values (copied), `class` is a reference.
- **View** — a piece of UI in SwiftUI (`struct ... : View` with `var body`).
- **`@Observable`** — a class whose property changes SwiftUI tracks (re-rendering).
- **`@State`** — state storage inside a View.
- **`@Bindable` / `$`** — two-way binding to `@Observable` properties (for pickers, toggles).
- **`@MainActor`** — code runs only on the main (UI) thread.
- **`async` / `await`** — asynchrony; `await` waits without blocking the thread.
- **`Task.detached`** — run work in the background (off the main thread).
- **`Layout` (protocol)** — custom layout of subviews; our `FlowLayout` wraps chips onto new lines.
- **modifier** — `.padding()`, `.help()`, `.popover()` … — chained, each returns a new View.
- **Liquid Glass** — the native macOS 26 visual style ("glass"); `.glassEffect`, `.buttonStyle(.glass)`.

## App concepts

- **Origin** — where an app comes from: `apple` / `thirdParty` / `unknown`; computed from the signature.
  → [09](09-presence-origin.md#origin)
- **Presence** — whether the app was found: `found` / `notFound`; from a set of signals.
  → [09](09-presence-origin.md)
- **PresenceCheck** — one "traffic light" condition in the popover (🟢/🔴 + path).
- **AppEntry** — a list row: an app with all of its merged permissions. → [05](05-models.md)
- **PermissionGrant** — one grant (one `access` row). → [05](05-models.md)
- **"zombie" / orphan** — an orphaned record: the app was deleted, but its grant/LaunchAgent remained.
- **stub trick** — a temporary placeholder `.app` so that `tccutil` accepts a deleted app's id.
  → [10](10-revocation.md)
- **merge / collapsing** — combining several TCC clients of one app into a single row.
  → [09](09-presence-origin.md#merging-duplicates)

← [back to contents](README.md)
