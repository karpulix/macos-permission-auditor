# 05 — Models (data types)

Folder `PermissionsAuditor/Models/`. Only **data structures** live here — no I/O logic and no UI.
In Swift, `struct`/`enum` are value types (copied when passed around).

## TCCModels.swift

File: [`Models/TCCModels.swift`](../PermissionsAuditor/Models/TCCModels.swift)

### `enum TCCAuth`
Permission status: `allowed`, `limited`, `denied`, `unknown`.
- `isGranted` — true for `allowed`/`limited` (access is actually granted).
- `fromAuthValue(_:)` — turns the numeric `auth_value` from the database (0/2/3/…) into a case.
- `fromLegacyAllowed(_:)` — supports the old schema that had an `allowed` column (0/1) instead of
  `auth_value`.

### `enum TCCSource`
Which database a record came from: `.user` or `.system`. The `label` property is "User"/"System" for
the UI.

### `struct PermissionGrant`
One row of the `access` table (one grant). Fields:
`client`, `clientType`, `service` (raw `kTCCService…`), `auth`, `authReason`, `indirectTarget`
(for Automation — the app being controlled), `lastModified`, `source`, `csreq` (signature fingerprint).
- `info: ServiceInfo` — computed: the human-readable service description (from `ServiceCatalog`).

### `enum AppPresence`
`found` / `notFound` — whether the app was found on the system.

### `struct PresenceCheck`
One line of the "traffic light" in the presence popover: `label` (name of the condition), `passed`
(🟢/🔴), `detail` (path/explanation). More in [09](09-presence-origin.md).

### `struct AppEntry` — the key model for a list row
One app with all of its permissions (after grouping and collapsing duplicates). Fields:

| Field | What it is |
|---|---|
| `key` | canonical grouping key (path to the `.app` or the raw client) |
| `displayName` | name to display |
| `origin` | `AppOrigin`: `apple` / `thirdParty` / `unknown` |
| `teamID` | the developer's Team ID (for third-party apps) |
| `presence` | `found` / `notFound` |
| `checks` | array of `PresenceCheck` — the reasoning behind the presence verdict |
| `revocable` | whether it can be reset via `tccutil` |
| `iconClient` | which client to use to look up the icon in the cache |
| `clients` | **all** raw TCC clients merged into this row (used for revocation) |
| `grants` | permissions, **one per service** (the most permissive status) |

> Why `clients` is an array: one app can be recorded in TCC under several identifiers (e.g.
> `com.google.Chrome.beta` and `Google Chrome Beta.app.bundle`). We merge them into one row. See
> [09](09-presence-origin.md#merging-duplicates).

`==`/`hash` compare by content (without the icon) so SwiftUI can tell whether a row has changed.

## ServiceCatalog.swift

File: [`Models/ServiceCatalog.swift`](../PermissionsAuditor/Models/ServiceCatalog.swift)

Turns a raw `kTCCService…` into a human-readable description.

### `enum ServiceCategory`
Permission category, used to group the filter and colour the chip: `media`, `personal`, `files`,
`control`, `system`, `other`. Each has a `title`, a `color` (SwiftUI `Color`) and a `sortIndex`.

### `struct ServiceInfo`
`service` (raw id), `displayName` (e.g. "Camera"), `symbol` (SF Symbol for the chip icon),
`category`, `settingsAnchor` (anchor for the System Settings deep link).

### `enum ServiceCatalog`
- `info(for: "kTCCServiceCamera")` → `ServiceInfo`. If the service is unknown — a **graceful
  fallback**: strips the `kTCCService` prefix, uses a lock icon and the `.other` category. So an
  unfamiliar permission doesn't break the app; it is simply shown "as is".
- `table` — dictionary of known services (≈40 entries), including the code names
  (`Liverpool→Location`, `Ubiquity→iCloud`, `Willow→Home`, `ShareKit→Sharing` and others).

> Adding a new permission = one line: `make("kTCCServiceX", "Name", .category, "sf.symbol", "Privacy_Anchor")`.

Next: [Services →](06-services.md)
