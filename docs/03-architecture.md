# 03 — Architecture

## Layers (the classic split)

The app is split into 4 layers. This helps: each file is responsible for one thing, and it is easy to
find "where things are".

```
┌────────────────────────────────────────────────────────────┐
│ Views (SwiftUI)         — how to draw it                    │
│   ContentView, FilterSidebar, AppRow, Chips, OnboardingView │
└──────────────▲─────────────────────────┬───────────────────┘
               │ reads state              │ calls methods (refresh, revoke…)
┌──────────────┴─────────────────────────▼───────────────────┐
│ ViewModel               — screen state                      │
│   PermissionsStore (@Observable, @MainActor)                │
└──────────────▲─────────────────────────┬───────────────────┘
               │ return data              │ calls
┌──────────────┴─────────────────────────▼───────────────────┐
│ Services                — logic and system access           │
│   TCCReader, AppResolver, CodeSignature, ExistenceIndex,    │
│   SignatureClassifier, TCCReset, Spotlight, Shell, …        │
└──────────────▲─────────────────────────────────────────────┘
               │ operate on types
┌──────────────┴─────────────────────────────────────────────┐
│ Models                  — what the data is                  │
│   TCCModels (PermissionGrant, AppEntry…), ServiceCatalog    │
└────────────────────────────────────────────────────────────┘
```

Dependency rule: **Views → ViewModel → Services → Models**. Lower layers know nothing about upper ones.
For example, `Models` know nothing about SwiftUI, and `Services` know nothing about screens.

## What these SwiftUI / Swift things are (for beginners)

- **View** — a piece of UI. In SwiftUI it is a `struct` describing "what it looks like", not "what to
  do". SwiftUI re-renders a View by itself when the data it depends on changes.
- **`@Observable`** — marks a class whose property changes SwiftUI tracks. A property changes → the
  Views that read it re-render. Our `PermissionsStore` is such a class.
- **`@State`** — where a View keeps its own object/state so it survives re-renders.
- **`@MainActor`** — "this code runs only on the main thread". The UI and some system APIs
  (`NSWorkspace`) require the main thread. Heavy work is moved to the background (`Task.detached`).
- **`async/await`** — asynchrony: `await` waits for a result without blocking the thread.

## Data flow on load (the pipeline)

The main scenario: Refresh was pressed / the app was opened. `PermissionsStore.refresh()`:

```
1. Check Full Disk Access.                                       (main)
2. Read both TCC.db files → list of "raw" grants.                (background)  TCCReader
3. Build the "existence index" (launchd + processes).            (background)  ExistenceIndex
4. PHASE 1: for each client — name / icon / path / presence.     (main)        AppResolver
5. Group grants by app (merge duplicates).                       (main)
6. PHASE 2: for each app — Origin and final presence             (background)  SignatureClassifier
   (csreq → Spotlight → live signature).
7. PHASE 3: build the final AppEntry values (collapse             (main)
   permissions, compute the presence checklist), store in `apps`.
8. SwiftUI sees that `apps` changed → re-renders the list.
```

Why 3 phases and the main/background switching: `NSWorkspace` (icons, locating apps) requires the main
thread, while reading files, subprocesses (`launchctl`, `ps`, `mdfind`) and signature checks are
heavy/slow, so they run in the background to keep the UI from freezing. Details in
[07 — ViewModel](07-viewmodel.md).

## Data flow on an action (revoking a permission)

```
Click on a chip's ✕ / the Flush button
   → PermissionsStore remembers the "pending action" (pendingReset)
   → ContentView shows an .alert with the exact tccutil commands
   → the user clicks Reset
   → confirmReset() runs tccutil in the background (+ the stub trick for orphans)
   → shows a report and reloads the list (refresh)
```
Details in [10 — Revocation](10-revocation.md).

## The app's entry point

[`App/PermissionsAuditorApp.swift`](../PermissionsAuditor/App/PermissionsAuditorApp.swift) is the entry
point (`@main`). It creates the window (`WindowGroup`) and shows `ContentView` in it. Everything else
grows from there.

Next: [macOS concepts (TCC and more) →](04-tcc-concepts.md)
