# Design spec — Permissions Auditor (macOS)

> **This is the original specification, written before the code.** It is kept for the "why it was
> designed this way". The implementation has since moved on in a few places:
>
> - **Revoking is implemented** (via `tccutil`, including orphan cleanup with a stub bundle) — §9 says
>   it wouldn't be. See [10 — Revocation](10-revocation.md).
> - The filter is a **collapsible sidebar** rather than a bar above the list, and it also filters by
>   **Origin** (Apple / third party, by code signature) and **Presence** (found / not found).
> - Duplicate TCC clients of one app are **merged** into a single row. See [09](09-presence-origin.md).
> - Distribution is a **self-signed, non-notarized** build via a Homebrew cask, not Developer ID +
>   notarization. See [Releasing](releasing.md).
>
> The other pages in [docs](README.md) describe the app as it is now.

Environment at the time: macOS 26.3 (Tahoe), Xcode 26.3, Swift 6.2, SwiftUI + Liquid Glass.

---

## 1. What the app does

A native macOS app that shows **which privacy permissions (TCC) have been granted to installed apps**,
and offers a quick way to jump to System Settings to revoke a permission.

The main screen is a table:

```
Icon | App name | [permission] [permission] [permission] …  (chips, wrapping onto new lines)
```

- **Icon** — the app icon from its bundle.
- **Name** — the human-readable app name.
- **Permissions** — chips (flow layout, with wrapping). Each chip is a button that opens the System
  Settings pane where the permission can be revoked.
- **Filter at the top** — a set of checkboxes/chips by permission type (Camera, Microphone…). You can
  select several and keep only the apps that have the selected permissions.

---

## 2. Data source: TCC.db

TCC (Transparency, Consent & Control) stores grants in SQLite databases. There are **two**:

| Database | Path | What it stores |
|---|---|---|
| Per-user | `~/Library/Application Support/com.apple.TCC/TCC.db` | Camera, Microphone, Contacts, Calendar, Photos, Reminders, Automation, Bluetooth, Speech… |
| System | `/Library/Application Support/com.apple.TCC/TCC.db` | Full Disk Access, Accessibility, Screen Recording, Input Monitoring, Developer Tools… |

We read **both** and merge the result.

> Both files are protected: without Full Disk Access, accessing them fails with `Operation not
> permitted` / `authorization denied`. See §8.

### 2.1. Why this way (alternatives rejected)

- `tccutil` — can only `reset`, it can't read or list.
- Public APIs (`AVCaptureDevice.authorizationStatus` etc.) — return the status of **your own** process
  only.
- MDM / Configuration Profiles (PPPC) — manage policy, but don't let you read grants locally.
- `x-apple.systempreferences:` deep links — only for navigating/revoking, not for reading.

Conclusion: reading `TCC.db` with FDA is the only working approach.

---

## 3. Reading the database

The algorithm for each of the two databases:

1. **Copy** the file (`TCC.db`, plus `-wal` and `-shm` if present) to a temporary folder.
   Reason: the live file may be locked and have an uncommitted WAL.
2. Open the copy with `SQLITE_OPEN_READONLY`.
3. Determine the set of columns via `PRAGMA table_info(access)` — **the schema varies between macOS
   versions**, so you can't hard-code `SELECT *` with a fixed order.
4. Run the query (only the needed columns, if present):

```sql
SELECT service, client, client_type, auth_value, auth_reason,
       indirect_object_identifier, last_modified
FROM access;
```

5. Close the database and delete the temporary copy.

### 3.1. Columns of the `access` table

| Column | Type | Meaning |
|---|---|---|
| `service` | TEXT | Permission identifier, e.g. `kTCCServiceCamera` (see §4) |
| `client` | TEXT | Who got access: a bundle id or an absolute path |
| `client_type` | INT | `0` = bundle id, `1` = absolute path to a binary |
| `auth_value` | INT | Current status (see below). Older versions have `allowed` (0/1) instead |
| `auth_reason` | INT | Why it was granted (user consent, MDM, system set…) — optionally shown |
| `indirect_object_identifier` | TEXT | For Automation (`kTCCServiceAppleEvents`) — the **target** app being controlled |
| `last_modified` | INT | Unix time of the grant's last change |

### 3.2. Mapping `auth_value`

| Value | Meaning | Shown in the table? |
|---|---|---|
| `0` | Denied (explicitly) | Not by default; enabled with the "Show denied" toggle (see §7.4) |
| `1` | Unknown / not set | No |
| `2` | Allowed | **Yes** |
| `3` | Limited (e.g. limited Photos access) | **Yes**, marked "limited" |

Compatibility with the old schema: if there is an `allowed` column instead of `auth_value`, then
`allowed=1` → treat as `2 (Allowed)`.

By default the table shows only **granted** permissions (`auth_value ∈ {2,3}`).
Denied ones (`0`) are always loaded into the model but hidden until "Show denied" is on — a denied chip
has a different style (dimmed / struck through).

### 3.3. Client normalization

- `client_type == 0` → `client` is a bundle id → resolve to path / name / icon (see §5).
- `client_type == 1` → `client` is a path to an executable (CLI tools, daemons). For these:
  - name = the last path component (or `displayName`),
  - icon = the default one (or the `.app` icon if the path is inside a bundle).

---

## 4. Service reference (kTCCService*)

Each service is mapped to: a human-readable name, an SF Symbol for the chip, a category, and a System
Settings deep-link anchor.

> Deep-link anchors are verified on Tahoe at build time. Base format:
> `x-apple.systempreferences:com.apple.preference.security?<ANCHOR>`
> new format (Ventura+): `x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?<ANCHOR>`.
> The code keeps both and uses the one that works.

| service | Name (UI) | Category | SF Symbol | Anchor (`<ANCHOR>`) |
|---|---|---|---|---|
| `kTCCServiceCamera` | Camera | media | `camera` | `Privacy_Camera` |
| `kTCCServiceMicrophone` | Microphone | media | `mic` | `Privacy_Microphone` |
| `kTCCServiceScreenCapture` | Screen Recording | system | `rectangle.dashed.badge.record` | `Privacy_ScreenCapture` |
| `kTCCServiceAccessibility` | Accessibility | control | `accessibility` | `Privacy_Accessibility` |
| `kTCCServiceSystemPolicyAllFiles` | Full Disk Access | files | `externaldrive` | `Privacy_AllFiles` |
| `kTCCServiceListenEvent` | Input Monitoring | control | `keyboard` | `Privacy_ListenEvent` |
| `kTCCServicePostEvent` | Send Input Events | control | `keyboard.badge.ellipsis` | `Privacy_Accessibility` |
| `kTCCServiceDeveloperTool` | Developer Tools | system | `hammer` | `Privacy_DevTools` |
| `kTCCServiceAppleEvents` | Automation (Apple Events) | control | `gearshape.2` | `Privacy_Automation` |
| `kTCCServiceAddressBook` | Contacts | personal | `person.crop.circle` | `Privacy_Contacts` |
| `kTCCServiceContactsFull` | Contacts (Full) | personal | `person.crop.circle` | `Privacy_Contacts` |
| `kTCCServiceContactsLimited` | Contacts (Limited) | personal | `person.crop.circle.badge.minus` | `Privacy_Contacts` |
| `kTCCServiceCalendar` | Calendar | personal | `calendar` | `Privacy_Calendars` |
| `kTCCServiceReminders` | Reminders | personal | `checklist` | `Privacy_Reminders` |
| `kTCCServicePhotos` | Photos | personal | `photo` | `Privacy_Photos` |
| `kTCCServicePhotosAdd` | Photos (Add Only) | personal | `photo.badge.plus` | `Privacy_Photos` |
| `kTCCServiceMediaLibrary` | Media & Apple Music | media | `music.note` | `Privacy_Media` |
| `kTCCServiceMotion` | Motion & Fitness | personal | `figure.walk` | `Privacy_Motion` |
| `kTCCServiceLocation` | Location | personal | `location` | `Privacy_LocationServices` |
| `kTCCServiceSpeechRecognition` | Speech Recognition | media | `waveform` | `Privacy_SpeechRecognition` |
| `kTCCServiceBluetoothAlways` | Bluetooth | system | `dot.radiowaves.right` | `Privacy_Bluetooth` |
| `kTCCServiceWillow` | Home (HomeKit) | personal | `house` | `Privacy_HomeKit` |
| `kTCCServiceFocusStatus` | Focus Status | personal | `moon` | `Privacy_FocusStatus` |
| `kTCCServiceSystemPolicyDesktopFolder` | Desktop Folder | files | `menubar.dock.rectangle` | `Privacy_DesktopFolder` |
| `kTCCServiceSystemPolicyDocumentsFolder` | Documents Folder | files | `doc` | `Privacy_DocumentsFolder` |
| `kTCCServiceSystemPolicyDownloadsFolder` | Downloads Folder | files | `arrow.down.circle` | `Privacy_DownloadsFolder` |
| `kTCCServiceSystemPolicyNetworkVolumes` | Network Volumes | files | `network` | `Privacy_NetworkVolumes` |
| `kTCCServiceSystemPolicyRemovableVolumes` | Removable Volumes | files | `externaldrive.badge.minus` | `Privacy_RemovableVolumes` |

For an unknown `service` (not in the reference): name = the cleaned-up string (strip the `kTCCService`
prefix), SF Symbol `lock`, category `other`, deep link → the Privacy root.

### 4.1. Categories (for grouping the filter and colouring chips)

`media` (camera/microphone/media), `personal` (contacts/calendar/photos/location…), `files`
(disk/folders/volumes), `control` (accessibility/automation/input), `system` (screen
recording/bluetooth/devtools), `other`.

---

## 5. Resolving an app (bundle id / path → name + icon)

Input: `client` + `client_type`.

1. If `client_type == 0` (bundle id):
   - path: `NSWorkspace.shared.urlForApplication(withBundleIdentifier: client)`.
2. If `client_type == 1` (path):
   - path = the `client` itself.
3. **Name**:
   - from `Bundle(url:).infoDictionary` → `CFBundleDisplayName` ?? `CFBundleName`,
   - otherwise `FileManager.default.displayName(atPath:)`,
   - otherwise the bundle id itself / the last path component.
4. **Icon**:
   - `NSWorkspace.shared.icon(forFile: path)`,
   - if the app isn't found — a system placeholder (`NSImage(named: NSImage.applicationIconName)` or the
     SF Symbol `app.dashed`).
5. Cache the result by `client` so we don't hit Workspace for every row.

An app may have been deleted while its grant remains in the database → mark the row "app not found",
use a placeholder icon, name = bundle id.

---

## 6. Data model

```swift
enum TCCAuth { case allowed, limited, denied, unknown }

struct PermissionGrant: Identifiable {
    let id: String              // client + service
    let service: String         // raw kTCCService*
    let serviceInfo: ServiceInfo // name/symbol/category/deep link (from §4)
    let auth: TCCAuth
    let indirectTarget: String? // for Automation — the target app
    let lastModified: Date?
    let source: TCCSource       // .user / .system
}

struct AppEntry: Identifiable {
    let id: String              // client (bundle id or path)
    let displayName: String
    let icon: NSImage
    let isPresent: Bool         // the app was found on the system
    var grants: [PermissionGrant]
}

struct ServiceInfo {
    let service: String
    let displayName: String
    let symbol: String
    let category: ServiceCategory
    let settingsAnchor: String
}
```

Grouping: all `PermissionGrant`s are grouped by `client` → one `AppEntry` with a list of permissions.

---

## 7. UI and behaviour

### 7.1. Screen structure

```
┌──────────────────────────────────────────────────┐
│ Toolbar: [↻ Refresh] [Search] [Sort▾] [Export▾]   │  ← Liquid Glass (system)
├──────────────────────────────────────────────────┤
│ Filter bar: service toggle-chips                   │  ← Liquid Glass panel at the top
│  ☑Camera ☑Microphone ☐Photos ☐Full Disk … [Reset]│
│  mode: ( AND | OR )        [ ] Show denied         │
├──────────────────────────────────────────────────┤
│ [icon] AppName   [Camera][Microphone][Photos]      │
│ [icon] AppName   [Full Disk Access]                │  ← list
│ [icon] AppName   [Contacts][Calendar]…             │
└──────────────────────────────────────────────────┘
```

All UI strings are **in English** (English-only, no localization).

### 7.2. Liquid Glass

- Toolbar, filter bar, popovers — glass (the toolbar gets it from the system; the filter bar uses
  `.glassEffect()` / `GlassEffectContainer` for the group of chips).
- **The table content has no glass** (glass-on-glass is an anti-pattern): regular system materials /
  background.
- Buttons in the filter/toolbar — `.buttonStyle(.glass)` where appropriate.

### 7.3. App list

- `List` (not `Table`), because the right column is a flow layout with wrapping chips. A custom row:
  icon + name on the left, a flow container of chips on the right.
- The chip flow layout is a custom `Layout` (wraps onto a new line when width runs out).
- A chip is a button. Tap → `NSWorkspace.shared.open(url)` with the service's deep link. For
  `auth == .limited` — a visual marker.

### 7.4. Filter

- State: a `Set<String>` of selected services + an `AND`/`OR` mode + a `showDenied` flag.
- Empty → show all apps with any granted permissions.
- `OR`: an app is shown if it has **at least one** of the selected permissions.
- `AND`: an app is shown if it has **all** of the selected permissions.
- **"Show denied"** (toggle): when off, only `allowed/limited` take part in rows and counts; when on,
  `denied` chips are shown too (dimmed style). The service filter considers denied only when the toggle
  is on.
- Search by app name — an additional text filter (ANDed with the rest).
- Filter chips are grouped by category (§4.1) with subheadings.

### 7.5. Sorting

By name (A–Z) by default; options: by number of permissions, by last-modified date.

### 7.6. Refreshing

The "Refresh" button re-reads both databases. Optionally — auto-refresh when the window regains focus.

### 7.7. Export

An "Export" menu in the toolbar → save the **current filtered** list via `NSSavePanel`:

- **CSV** — flat rows `app_name, bundle_id, service, service_name, auth, source, last_modified` (one
  row per grant).
- **JSON** — an array of `AppEntry` objects with a nested `grants` array (the full structure from §6).

We export what is currently visible (respecting filter / search / `showDenied`). Default file name:
`permissions-audit-YYYY-MM-DD.{csv,json}`.

---

## 8. Full Disk Access (critical)

- The app **itself** (its .app) needs Full Disk Access, otherwise reading `TCC.db` fails.
- **Check for FDA at startup**: try to open `~/Library/Application Support/com.apple.TCC/TCC.db` for
  reading.
  - Success → read the data.
  - Error (`EPERM` / `authorization denied`) → show an onboarding screen: an explanation + an "Open FDA
    settings" button (deep link `…?Privacy_AllFiles`) + a "Retry" button.
- FDA is tied to the .app's signature (designated requirement) + bundle id. With a stable Apple
  Development certificate the grant survives rebuilds; with ad-hoc signing it may get lost (account for
  this in the dev instructions).

---

## 9. Distribution and constraints

- **Non-sandboxed** (the sandbox is incompatible with reading another app's `TCC.db`) → **not on the
  App Store**.
- Distribution: Developer ID + notarization.
- `Info.plist`: `LSMinimumSystemVersion` = 26.0; no privacy usage descriptions are needed (we don't
  request those permissions ourselves, we only read the database).
- UI language: **English-only**, no localization (one set of strings, inline in code / a single String
  Catalog with `en`).
- TCC.db is read-only for us. We do **not** revoke permissions programmatically (that needs even more
  privileges and is fragile) — we send the user to System Settings via a deep link.

---

## 10. Data flow (summary)

```
launch
  └─ FDA check ── no ──> onboarding (grant FDA) ──┐
        │ yes                                     │
        ▼                                         │
  read user TCC.db + system TCC.db <──────────────┘ (after "Retry")
        ▼
  parse access (PRAGMA → SELECT) → [PermissionGrant]
        ▼
  filter auth_value ∈ {allowed, limited}
        ▼
  group by client → [AppEntry] (resolve name + icon, cached)
        ▼
  apply filter (services AND/OR + search) + sorting
        ▼
  render: List(AppEntry) → row(icon, name, flow chips)
        ▼
  tap on a chip → open(System Settings deep link)
```

---

## 11. Decisions (settled)

| # | Question | Decision |
|---|---|---|
| 1 | UI language | **English-only**, no localization |
| 2 | Which databases we read | **Both** — user + system TCC.db |
| 3 | Showing denied permissions (`auth_value=0`) | **Yes**, via a separate "Show denied" toggle (§7.4); hidden by default |
| 4 | Exporting the list | **Yes** — CSV and JSON, the current filtered list (§7.7) |
| 5 | Grouping of filter chips | By the categories in §4.1, with subheadings |

### Still open (doesn't block starting on the code)

- Show `last_modified` / `auth_reason` in the row or in a popover on the chip? (proposal: in a popover)
- Auto-refresh when the window regains focus — needed? (proposal: yes, a lightweight one)
