# 01 — What the app is

## In short

**Permissions Auditor** reads the macOS system databases that record "which app has access to what"
(camera, microphone, screen, disk, location, and so on) and shows that information as a convenient list.
It can also **revoke** granted permissions and **clean up** leftovers from deleted apps.

It is a "privacy auditor": like **System Settings → Privacy & Security**, but as a single list with all
apps at once, plus filters, search and batch actions.

## What the user sees

The main screen is a list of apps. For each one:

- **icon** and **name**;
- a **copy identifier** button (bundle id);
- an **Origin** badge: `Apple` (an Apple system / first-party component) or nothing (third party);
- a **Presence** badge: `found` / `not found` — whether the app actually still exists;
- **permission chips** (Camera, Microphone, Full Disk Access, …). Clicking a chip opens the matching
  pane in System Settings; the ✕ on a chip revokes that permission; a struck-through chip means the
  permission is `denied`.

On the left is a collapsible **filter sidebar**: by permission type, by Origin, by Presence, plus
show/hide denied permissions and a button to reset the filter.

Top right is the toolbar: sorting, export (CSV/JSON), refresh. Search by name lives in the toolbar too.

## Why you would want this

- See **who has access to your camera / microphone / screen / disk** — and revoke it from apps you
  don't trust.
- Find **orphaned records** — the app was deleted, but its permission and launch agent are still there.
- Quickly **tidy up** your privacy settings without clicking through dozens of settings panes.

## Key technical facts (details in [04](04-tcc-concepts.md))

- Permission data lives in **TCC** — a set of macOS SQLite databases. They can only be read with
  **Full Disk Access**.
- They **cannot** be modified directly with SQL (SIP protection) — revocation goes through the
  `tccutil` tool.
- The app is **not sandboxed** (the sandbox is incompatible with reading other apps' TCC data), so it
  is distributed outside the App Store.
- The UI is written in **SwiftUI** with the native **Liquid Glass** style (macOS 26 Tahoe).

## Technologies

| What | With |
|---|---|
| Language | Swift |
| UI | SwiftUI (+ Liquid Glass) |
| Xcode project generation | XcodeGen (`project.yml`) |
| Build | `xcodebuild` |
| Reading TCC | SQLite (`libsqlite3`) |
| Signature classification | Security framework |
| Revoking permissions | `tccutil`, `launchctl`, `lsregister`, `mdfind` (as subprocesses) |

Next: [build and run →](02-build-and-run.md)
