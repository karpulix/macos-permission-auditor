# 04 — macOS concepts: TCC, FDA, SIP, launchd, code signing

The code won't make sense without these concepts. Here they are in plain words.

## TCC (Transparency, Consent, and Control)

The macOS subsystem that stores the user's decisions about "may app X access Y" (camera, microphone,
contacts, screen, disk, location…). When you see the system dialog "App would like to access the
camera" — that is TCC.

The decisions live in SQLite databases called **`TCC.db`**, in the **`access`** table. There are two:

| Database | Path | What it stores |
|---|---|---|
| Per-user | `~/Library/Application Support/com.apple.TCC/TCC.db` | Camera, Microphone, Contacts, Calendar, Photos, Location, Automation… |
| System | `/Library/Application Support/com.apple.TCC/TCC.db` | Full Disk Access, Accessibility, Screen Recording, Input Monitoring… |

We read **both** and merge them.
> **macOS 27 is not supported.** The upgrade moves the per-user database to
> `/private/var/containers/Data/ProtectedSystem/<UUID>/Data/Library/Application Support/com.apple.TCC/TCC.db`,
> a container that only the system can read. Full Disk Access does not open it — tested with this app's
> Apple Development and self-signed builds and with Apple's own `/usr/bin/sqlite3` run from Terminal.app
> with Full Disk Access: all get `authorization denied`. The private `TCCAccessCopyInformation` API
> returns nothing either, and there is no public API to list per-user grants. Apple's
> [release notes](https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes),
> TCC → Deprecations: *"Apps can no longer access the local TCC database directly."* The old
> `~/Library/...` folder is gone after the upgrade (a copy left there would be stale), so on macOS 27 the
> app shows an "isn't supported" screen (`UnsupportedOSView`) and reads nothing.

### `access` columns that matter to us

| Column | Meaning |
|---|---|
| `service` | which permission, e.g. `kTCCServiceCamera` (see the code names below) |
| `client` | who got access: usually a **bundle id** (`com.apple.Safari`), sometimes a path or a name |
| `client_type` | `0` = bundle id, `1` = absolute path |
| `auth_value` | status: `0` denied, `2` allowed, `3` limited, `1` unknown |
| `csreq` | a binary "fingerprint" of the client's code-signing requirement (who it must be signed by) |
| `last_modified` | when it was changed |

> The schema changes between macOS versions, so the code doesn't hard-code columns; it first asks the
> database which columns exist (`PRAGMA table_info`). See [`TCCReader`](06-services.md#tccreader).

### Service code names

Some service names are code names and not obvious:

| `kTCCService…` | Actually is |
|---|---|
| `Liverpool` | **Location** |
| `Ubiquity` | iCloud |
| `Willow` | Home (HomeKit) |
| `ShareKit` | Sharing |
| `SystemPolicyAllFiles` | Full Disk Access |
| `AppleEvents` | Automation |
| `ListenEvent` | Input Monitoring |

We translate them into human-readable names in [`ServiceCatalog`](05-models.md#servicecatalogswift).

## FDA (Full Disk Access)

To read **another app's** `TCC.db`, an app needs **Full Disk Access** — a special permission (also a
TCC service, `kTCCServiceSystemPolicyAllFiles`). Without it the file simply can't be opened
(`Operation not permitted`).

Important: FDA is tied to the app's **code signature**, not its path. That's why, with a stable
certificate, the grant survives rebuilds and updates. We check for FDA in
[`FullDiskAccess`](06-services.md#fulldiskaccess).

## SIP (System Integrity Protection)

The system integrity protection. The key consequence for us: **you cannot write to `TCC.db` directly**,
even with FDA. Only the system daemon `tccd` may change permissions. Therefore:

- **reading** TCC via SQLite (with FDA) — allowed;
- **revoking** permissions only via `tccutil` (which talks to `tccd`) — not via SQL.

See [10 — Revocation](10-revocation.md).

## launchd, daemons and agents

`launchd` is the macOS system for starting background processes. Background programs are described by
`.plist` files:

- `LaunchDaemons` — system daemons (run as root);
- `LaunchAgents` — per-user agents (start at login).

Folders: `/System/Library/LaunchDaemons`, `/System/Library/LaunchAgents`, `/Library/...`,
`~/Library/LaunchAgents`. An entry has a `Label` (≈ identifier) and `Program`/`ProgramArguments`
(path to the executable).

We use launchd as an **existence signal** for a component: if an app has a launchd entry with a live
binary, it "exists". This is handled by [`ExistenceIndex`](06-services.md#existenceindex).

> A subtlety: there are "zombies" — the app was deleted but its LaunchAgent remained. `launchctl list`
> shows it with status `78` (the binary can't start). We do NOT count that as "found". See
> [09](09-presence-origin.md).

## Code signing and Team ID

Every normal app is **signed**. The signature says who the developer is:

- **Apple OS components**: signed by the `Software Signing → Apple Root CA` chain, with no Team ID.
  They satisfy the `anchor apple` requirement.
- **Third-party apps** (Developer ID / App Store): signed with the developer's certificate carrying
  their **Team ID** (e.g. `5HD2ARTBFS`). They satisfy `anchor apple generic`, but NOT `anchor apple`.
- **Apple's first-party App Store apps** (Logic Pro, Xcode): a special leaf certificate,
  `Apple Mac OS Application Signing`.

This is the basis for determining **Origin** (`Apple` vs third party). See
[`CodeSignature`](06-services.md#codesignature) and [09](09-presence-origin.md).

## bundle id

The app identifier in reverse-DNS notation: `com.google.Chrome`, `com.apple.Safari`. In TCC the
`client` field is usually the bundle id. It can be used to locate an installed app
(`NSWorkspace.urlForApplication(withBundleIdentifier:)`).

> A random bundle id made of consonants (`com.fpfxtknjju.wbgcdolfev`) is a common sign of junk/PUPs, but
> legitimate apps sometimes do this too. It's the **signature**, not the name, that decides.

Next: [Models →](05-models.md)
