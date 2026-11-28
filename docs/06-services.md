# 06 — Services (all the logic)

Folder `PermissionsAuditor/Services/`. This is "how to get and process the data": reading databases,
working with the file system, subprocesses, signature checks, revoking permissions. No UI here.

Contents: [SQLite](#sqlite) · [TCCReader](#tccreader) · [AppResolver](#appresolver) ·
[ExistenceIndex](#existenceindex) · [CodeSignature](#codesignature) · [SignatureClassifier](#signatureclassifier) ·
[Spotlight](#spotlight) · [Shell](#shell) · [FullDiskAccess](#fulldiskaccess) ·
[SettingsLink](#settingslink) · [TCCReset](#tccreset) · [Exporter](#exporter)

---

## SQLite
[`Services/SQLite.swift`](../PermissionsAuditor/Services/SQLite.swift)

A thin wrapper over the C library `libsqlite3` (linked in `project.yml`). Why our own: to avoid pulling
in a third-party dependency for a couple of queries.

- `SQLiteDB(readOnlyPath:)` — opens a database **read-only**.
- `db.columns(of: "access")` — list of the table's columns (via `PRAGMA table_info`). Needed because
  the schema varies between macOS versions.
- `db.prepare(sql)` → `SQLiteStatement` — a prepared statement.
- `SQLiteStatement`: `step()` (next row), `text/int/blob(column)` with NULL checks.

## TCCReader
[`Services/TCCReader.swift`](../PermissionsAuditor/Services/TCCReader.swift)

Reads both `TCC.db` files and returns an array of `PermissionGrant`.

- `readAll()` → `TCCReadResult { grants, errors }`. Errors (e.g. no FDA) are recorded per source
  instead of failing everything.
- `read(path:source:)`:
  1. **Copies** `TCC.db` (+ `-wal`, `-shm`) to a temporary folder. Why: the live file may be locked and
     have an uncommitted WAL; a copy is safer. (It is exactly this copy that fails with EPERM when
     there is no FDA.)
  2. Opens the copy read-only.
  3. Finds out which columns are available and builds a `SELECT` from the existing ones only
     (`service, client, client_type, auth_value/allowed, auth_reason, indirect_object_identifier,
     last_modified, csreq`).
  4. Iterates over the rows and builds `PermissionGrant` values.

## AppResolver
[`Services/AppResolver.swift`](../PermissionsAuditor/Services/AppResolver.swift)

A `@MainActor` singleton (`NSWorkspace` requires the main thread). Turns a `client` into a name + icon +
path + quick presence. Caches results (`clearCache()` at the start of every refresh).

- `resolve(client:clientType:index:)` → `ResolvedApp { displayName, isApp, icon, presence, path }`.
  - bundle id → `NSWorkspace.urlForApplication(...)`; path → existence check;
  - **fallback** `locateAppByName` — for clients like `<Name>.app` / `<Name>.app.bundle` (Screen
    Recording records look like this) it looks the app up by name in `/Applications`,
    `~/Applications`, `/System/Applications`;
  - quick presence = it is an app, or the path exists, or `index.contains(client)`;
  - icon: the real app icon → a gear icon (daemon) → "?" (not found).
- `cachedIcon(for:)`, `cachedName(for:)` — fetch from the cache (for list rows).
- `finalizeIcon(client:presence:)` — after background classification, fixes the icon if presence changed.

## ExistenceIndex
[`Services/ExistenceIndex.swift`](../PermissionsAuditor/Services/ExistenceIndex.swift)

A snapshot of the macOS "existence registries", built once per refresh **in the background**. Answers
the question "does this component exist", without depending on whether it is running right now.

It collects:
- `launchdLabels` — from `launchctl list` + the Labels from plists;
- `launchdPlistStems` — names of `.plist` files in the Launch* folders;
- `runningProcessPaths` — basename→path of running processes (`ps -axo comm=`);
- `executablePaths` / `normalizedExecutablePaths` — label/id → executable path (from
  `Program`/`ProgramArguments`).

Key methods:
- `contains(client)` — **present only if there is a live binary**: a running process OR a launchd
  `Program` that actually exists on disk. A "zombie" (binary deleted) is NOT considered present.
- `evidence(for:)` — human-readable evidence ("running process: …" / "launchd item: …").
- `isRegistered(client)` — whether there is a launchd entry at all (even if the binary is gone) — for
  the checklist.
- `normalize(_:)` — reduces an id to "letters/digits only, lowercase" to link
  `com.apple.callhistory.sync-helper` ↔ `com.apple.CallHistorySyncHelper`.

## CodeSignature
[`Services/CodeSignature.swift`](../PermissionsAuditor/Services/CodeSignature.swift)

Determines **Origin** (`apple` / `thirdParty` / `unknown`) from the code signature (Security framework).

- `classify(csreq:)` — decodes the `csreq` fingerprint from TCC into a requirement string and checks:
  `anchor apple` (without generic) → Apple; `anchor apple generic` → third party (+ extracts the Team
  ID). Works even if the app is no longer on disk.
- `classify(binaryPath:)` — a "live" check of the actual binary: `anchor apple` → Apple;
  leaf `Apple Mac OS Application Signing` → Apple (first-party from the App Store, e.g. Logic Pro/Xcode);
  otherwise `anchor apple generic` → third party (+ Team ID).

The logic in detail: [09](09-presence-origin.md#origin).

## SignatureClassifier
[`Services/SignatureClassifier.swift`](../PermissionsAuditor/Services/SignatureClassifier.swift)

The background "glue": for each app it decides **Origin + final presence** without touching AppKit
(so it can run off the main thread).

`classify([Input]) -> [key: Output]`:
- if the quick signals weren't enough, tries **Spotlight** (`mdfind` by bundle id) as the last presence
  signal (catches on-demand `.appex`/XPC services);
- Origin: first the live signature of the found binary, otherwise `csreq` (for orphans with no binary).

## Spotlight
[`Services/Spotlight.swift`](../PermissionsAuditor/Services/Spotlight.swift)

`path(forBundleID:)` — asks Spotlight via `mdfind "kMDItemCFBundleIdentifier == '…'"` and returns the
bundle path or nil.

## Shell
[`Services/Shell.swift`](../PermissionsAuditor/Services/Shell.swift)

Runs external tools as subprocesses. `run(...)` (stdout only) and `runResult(...)` (exit code +
stdout/stderr). Used for `launchctl`, `ps`, `mdfind`, `tccutil`, `lsregister`.

## FullDiskAccess
[`Services/FullDiskAccess.swift`](../PermissionsAuditor/Services/FullDiskAccess.swift)

- `isGranted()` — actually tries to read bytes from the per-user `TCC.db`. If that works, FDA is granted.
- `openSettings()` — opens the Full Disk Access pane in System Settings (deep link).

## SettingsLink
[`Services/SettingsLink.swift`](../PermissionsAuditor/Services/SettingsLink.swift)

`open(for: ServiceInfo)` — opens the right **System Settings → Privacy** pane via the deep link
`x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?<anchor>`. This is what happens
when you click a permission chip.

## TCCReset
[`Services/TCCReset.swift`](../PermissionsAuditor/Services/TCCReset.swift)

Revokes (resets) permissions via `tccutil`. Direct SQL is impossible (SIP). Details in
[10](10-revocation.md).

- `resetAll(bundleID:)` → `tccutil reset All <id>`.
- `reset(service:bundleID:)` → `tccutil reset <Service> <id>` (name without the `kTCCService` prefix).
- if `tccutil` rejects an unknown id (an orphan) — the **stub trick**: an empty placeholder `.app` with
  that bundle id is temporarily created in `~/Applications`, registered with LaunchServices
  (`lsregister`), then reset, and the placeholder is removed (via `defer`, guaranteed).

## Exporter
[`Services/Exporter.swift`](../PermissionsAuditor/Services/Exporter.swift)

Exports the current (filtered) list:
- `csv(...)` — one row per grant (`app_name, clients, client_type, origin, team_id, presence,
  service, …`);
- `json(...)` — an array of apps with nested grants;
- `defaultFileName(ext:)` — a file name like `permissions-audit-YYYY-MM-DD.csv`.

Next: [ViewModel →](07-viewmodel.md)
