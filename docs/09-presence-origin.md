# 09 — Presence and Origin: how we decide "found" and "Apple"

The two trickiest parts. Here is why they are done the way they are.

## Principle: presence can be proven, absence cannot

macOS has **no single registry** of "bundle id → file". So we cannot strictly prove that something is
absent. All we can do is check a set of signals: if at least one says "it's there", then it is there.
If they are all silent, that means "could not confirm" (shown as `not found`), not "definitely deleted".

## Presence: a set of signals

An app is considered **found** if at least one signal fires:

| Signal | Where it's checked | What it means |
|---|---|---|
| **Installed app bundle** | `AppResolver` (LaunchServices / lookup by name) | there is a `.app` on disk |
| **Executable on disk** | `ExistenceIndex` / `presenceChecks` | the actual binary exists |
| **Running process** | `NSRunningApplication` + `ps` | it is running right now |
| **launchd item** | `ExistenceIndex` | a daemon/agent whose **`Program` binary exists** |
| **Spotlight index** | `Spotlight` (`mdfind`) | Spotlight knows the bundle (catches `.appex`/XPC) |

### Why "launchd registration" alone does not make it found

There are "zombies": the app was deleted, but its LaunchAgent remained. `launchctl` shows it with
status `78` (the binary can't start). We used to count that as `found` — which was misleading.

Now the rule is strict: the launchd signal counts **only if the `Program` binary is actually on disk**
(`ExistenceIndex.contains` → `evidence`). A zombie has no binary → `not found`. We still show the
registration itself in the checklist (the "launchd registration" line will be 🟢), so you can see:
"the entry exists, but the binary was deleted" — which is exactly orphaned junk.

### The checklist in the popover (traffic light)

Clicking the `found/not found` badge opens `PresenceChecksView` — a list of conditions with 🟢/🔴 and
paths. Example for a running Google Chrome:
```
🟢 Installed app bundle   /Applications/Google Chrome.app
🟢 Executable on disk     …/Contents/MacOS/Google Chrome
🟢 Running process        …/Contents/MacOS/Google Chrome
🔴 launchd registration   (Chrome is not a launchd service — that's normal)
🟢 Spotlight index        /Applications/Google Chrome.app
```
For a zombie (AltTab after it was deleted):
```
🔴 Installed app bundle
🔴 Executable on disk
🔴 Running process
🟢 launchd registration   Program: /Applications/AltTab.app/...  (the binary is gone)
🔴 Spotlight index
```

### Subtlety: process name ≠ id

`NSRunningApplication.runningApplications(withBundleIdentifier:)` is the authoritative way to check that
an app is running, even when the executable is named differently from the id (Chrome's binary is
"Google Chrome", while its id is `com.google.Chrome`). We used to match on the last component of the id
and missed.

<a name="origin"></a>
## Origin: Apple vs third party — by signature, not by name

A bundle id is just a string and can't be trusted (a random id ≠ malware, `com.apple.*` ≠ Apple).
**The reliable signal is the code signature.**

The logic (`CodeSignature.classify`):

1. `anchor apple` (without `generic`) → **Apple** — OS/platform components (daemons, Safari…).
2. leaf certificate `Apple Mac OS Application Signing` → **Apple** — Apple's first-party App Store apps
   (Logic Pro, Xcode, Keynote). They have **no single Team ID** (Logic Pro's and Xcode's differ), so we
   detect them by the leaf.
3. `anchor apple generic` → **Third-party** — third-party Developer ID / App Store apps, with their
   **Team ID**.
4. otherwise → **unknown**.

Two sources of signature information:
- **`csreq`** — the fingerprint from the TCC record itself. Works even for **orphans** (no binary left).
- the **live signature** of the actual binary on disk — more accurate, and catches first-party App
  Store apps.

`SignatureClassifier` uses the live signature if the binary was found, otherwise `csreq`.

<a name="merge"></a>
## Merging duplicates

One app can be recorded in TCC under **several clients**. A real example — Chrome Beta:
- `com.google.Chrome.beta` — Screen Recording **allowed**;
- `Google Chrome Beta.app.bundle` — Screen Recording **denied** (an old dead record).

Shown as-is, that would be two rows and a contradiction. So:
- **group by canonical key**: clients that resolve to the same `.app` (same path) are merged into one
  `AppEntry` (`canonicalKey` = path to the app);
- **collapse permissions by service**, keeping the most permissive status (`dedupeByService`). So Screen
  Recording shows as granted (the reality), not struck through;
- on revoke, **all** underlying clients are reset (the `clients` field).

Next: [Revocation →](10-revocation.md)
