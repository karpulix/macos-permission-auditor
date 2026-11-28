# 08 — Views (SwiftUI interface)

Folder `PermissionsAuditor/Views/`. SwiftUI components describe "what it looks like". They read
`PermissionsStore` and call its methods; they contain almost no business logic of their own.

A bit about SwiftUI:
- A View is a `struct ... : View` with a computed `var body`.
- `@State` — the View's own state; `@Bindable`/`$` — two-way binding to `@Observable` properties.
- Modifiers (`.padding()`, `.help()`, `.popover()`) are chained and return a new View.
- **Liquid Glass** — the native macOS 26 style: "glass" in the window chrome (the toolbar and sidebar
  get it automatically), buttons `.buttonStyle(.glass)/.glassProminent`. We don't use glass in the
  content area (an anti-pattern).

## App/PermissionsAuditorApp.swift
[file](../PermissionsAuditor/App/PermissionsAuditorApp.swift)

The `@main` entry point. Creates a `WindowGroup { ContentView() }` window with a minimum size.

## ContentView.swift
[file](../PermissionsAuditor/Views/ContentView.swift)

The root screen. Holds `@State private var store = PermissionsStore()`.

- If there is **no FDA** → shows `OnboardingView`; otherwise → `mainView`.
- `mainView` is a `NavigationSplitView`:
  - **left**: `FilterSidebar` (collapsible filter sidebar);
  - **right**: `content` + toolbar + search (`.searchable`).
- `content` (three branches):
  1. there are results → a `List` of `AppRow`;
  2. empty and the first load is running → an empty area + a "Loading…" bar at the bottom;
  3. empty and loading has finished → `ContentUnavailableView` ("No Granted Permissions" / "No Matches").
- `statusBar` (bottom) — an "N apps · M permissions" counter; when rows are selected — a red
  **Flush N** button + **Clear**.
- `toolbarContent` — a **Sort** menu, an **Export** menu (CSV/JSON via `NSSavePanel`), a **Refresh**
  button.
- Two `.alert`s:
  - revoke confirmation (`store.pendingReset`) — with the command text and Reset/Cancel buttons;
  - the result (`store.resetReport`).
- Auto-refresh when the window regains focus (`NSApplication.didBecomeActiveNotification`).

> A subtlety: in the alert the action is passed via `presenting:` straight into the button — otherwise,
> on dismissal, the alert would clear `pendingReset` before `confirmReset` runs (this was a real bug).

## OnboardingView.swift
[file](../PermissionsAuditor/Views/OnboardingView.swift)

The "Full Disk Access required" screen: an icon, an explanation, and the buttons **Open Full Disk
Access Settings** (`FullDiskAccess.openSettings()`) and **Re-check** (reload).

## FilterSidebar.swift
[file](../PermissionsAuditor/Views/FilterSidebar.swift)

The filter sidebar (`@Bindable var store`). It contains:
- an **Options** section: **Origin** (Any/Apple/Third-party) and **Presence** (Any/Found/Not found)
  pickers, a **Match** segment (Any/All), a **Denied** segment (Show/Hide);
- per-category sections with checkbox rows for services (only those present in the data);
- a prominent **Reset Filters** button pinned to the bottom, with a counter of selected permissions.

## AppRow.swift
[file](../PermissionsAuditor/Views/AppRow.swift)

One list row. Left to right:
- a **checkbox** (if `revocable`) — selection for Flush;
- the **icon** (`AppResolver.cachedIcon(for: app.iconClient)`);
- the **name** + a **copy identifier** button (📄, turns into ✓ for a second);
- an **Apple** badge (if `origin == .apple`);
- a **found/not found** badge — a **button** that opens the `PresenceChecksView` popover;
- below — a `FlowLayout` with permission chips (`PermissionChip`).

`PresenceChecksView` (in the same file) — the "traffic light" popover: a green/red dot + path for each
condition. The **Spotlight index** condition is computed lazily (`.task`) when the popover opens.

## Chips.swift
[file](../PermissionsAuditor/Views/Chips.swift)

`PermissionChip` — a chip for one permission:
- the main part (icon + name) is a button that opens System Settings (`SettingsLink`);
- the ✕ revokes the permission (`onRevoke`), if the app is revocable;
- the colour depends on the category; `denied` is drawn struck through and dimmed;
- `.help(...)` — a tooltip with the source/date.

## FlowLayout.swift
[file](../PermissionsAuditor/Views/FlowLayout.swift)

A custom `Layout` (a SwiftUI protocol): lays chips out left to right and **wraps to a new line** when
there isn't enough width. Needed because the standard stacks can't do that.

Next: [Presence and Origin (in depth) →](09-presence-origin.md)
