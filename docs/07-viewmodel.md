# 07 — ViewModel: `PermissionsStore`

File: [`ViewModel/PermissionsStore.swift`](../PermissionsAuditor/ViewModel/PermissionsStore.swift)

This is the "brain of the screen" — the single state object. Views read it and call its methods.

```swift
@MainActor
@Observable
final class PermissionsStore { … }
```
- `@Observable` — SwiftUI tracks its properties; a property changes → Views re-render.
- `@MainActor` — the whole class lives on the main thread (heavy work goes to `Task.detached`).

## State (properties)

| Property | Purpose |
|---|---|
| `apps: [AppEntry]` | loaded apps (after the whole pipeline) |
| `isLoading` | whether loading is in progress (for the spinner) |
| `fdaGranted` | whether Full Disk Access is granted |
| `sourceErrors` | per-source read errors |
| `selectedApps: Set<String>` | which rows are checked (by `key`) |
| `pendingReset` | a revoke action awaiting confirmation |
| `resetReport` | result text of a revoke (for the alert) |

**Filters** (changed by the sidebar): `selectedServices`, `filterMode` (Any/All), `searchText`,
`showDenied` (Show by default), `sortOrder`, `originFilter` (**Third-party** by default),
`presenceFilter`.

`init()` checks FDA synchronously — so the right screen shows immediately (no onboarding flicker).

## `refresh()` — the main pipeline

An async method that reloads the data. Stages (see also [03](03-architecture.md)):

```swift
func refresh() async {
    isLoading = true; defer { isLoading = false }
    fdaGranted = FullDiskAccess.isGranted()
    guard fdaGranted else { apps = []; return }       // no FDA → onboarding

    // background: read the databases and the existence index
    let result = await Task.detached { TCCReader.readAll() }.value
    let index  = await Task.detached { ExistenceIndex.build() }.value

    // main, PHASE 1: name / icon / path / quick presence for each client
    //   → AppResolver.resolve(...)

    // group by "canonical key": clients that resolve to the same app are merged
    //   canonicalKey(client) = path to the .app (if it resolves), otherwise the client itself

    // background, PHASE 2: Origin + final presence
    //   → SignatureClassifier.classify(...)

    // main, PHASE 3: build AppEntry values (collapse permissions, compute the presence checklist)
    apps = entries
}
```

Helpers (private static):
- `orderedClients(...)` — all raw clients of a group (bundle ids first).
- `dedupeByService(...)` — keep one grant per service, choosing the **most permissive** status
  (`allowed > limited > denied > unknown`). This is why Chrome Beta's Screen Recording shows as granted
  rather than struck through — see [09](09-presence-origin.md#merging-duplicates).
- `presenceChecks(...)` — builds the "traffic light" (Installed app bundle / Executable on disk /
  Running process / launchd registration). Running is determined via `NSRunningApplication`. Spotlight
  is computed lazily inside the popover itself (so it doesn't slow down refresh).

## Derived data (computed)

- `availableCategories` — which services are actually present in the data, grouped by category (for
  the filter). Depends on `showDenied`. The filter shows **only what is present**, not the whole catalog.
- `filteredApps` — the final list after applying all filters (services AND/OR, origin, presence,
  search) and sorting. Each row's `grants` are already trimmed according to `showDenied`.
- `activeFilterCount` — number of selected permissions (for the badge on the Reset button).

## Revoke actions

- `isRevocable(app)` — whether it can be revoked (has a bundle-id client or the app resolves).
- `toggleSelection(key)`, `clearSelection()` — checkboxes.
- `requestFlushSelected()` / `requestRevoke(grant, from:)` — set `pendingReset` (await confirmation).
- `confirmReset(action)` — runs `tccutil` for **all** clients of the group (in the background),
  builds `resetReport` and calls `refresh()`. Details in [10](10-revocation.md).
- `resetFilters()` — resets **only** the selected permissions (leaves the Origin/Presence/Match/Denied
  options alone).

## `PendingReset` (nested enum)

Describes the pending action: `.flush([AppEntry])` or `.service(app, grant)`. Contains a `title` and a
`message` — the alert text with the **exact** `tccutil` commands that will run (for transparency; for
orphans an explanation of the stub trick is added).

Next: [Views →](08-views.md)
