# 10 — Revocation and cleaning up leftovers

## Why only `tccutil`, not SQL

You can read `TCC.db` (with FDA). **You cannot write to it**: the file is protected by SIP, and only the
system daemon `tccd` may change it. The only supported way to revoke is the **`tccutil`** tool (which
talks to `tccd`).

`tccutil reset` doesn't "deny forever"; it **forgets** the decision (`allow` and `deny` alike). After
that, the app will ask for permission again the next time it needs it.

```
tccutil reset All <bundle-id>        # forget all of an app's permissions
tccutil reset <Service> <bundle-id>  # forget one permission; Service is the name without the kTCCService prefix
```
The raw service name is used: `Camera`, `Microphone`, `SystemPolicyAllFiles`, `Liverpool` (Location).

## Two levels in the UI

- **Level 1 — flush an app.** Checkboxes on revocable rows → the red **Flush N** button at the
  bottom → confirmation → `tccutil reset All` for all clients of the selected apps.
- **Level 2 — a single permission.** The ✕ on a chip → confirmation → `tccutil reset <Service>` for all
  of the app's clients. Works the same for allowed and denied.

The flow in code (see [07](07-viewmodel.md)):
```
click → store.requestFlush.../requestRevoke(...) → pendingReset
      → ContentView .alert with the EXACT commands → the user clicks Reset
      → store.confirmReset(action) → TCCReset.* in the background → resetReport → refresh()
```
Confirmation is mandatory: a revoke can't be undone (the permission has to be granted again).

## The stub trick: cleaning up orphaned permissions

The problem: `tccutil` **validates the bundle id** and rejects unknown ones (`-10814`). So for a
**deleted** app the permission can't simply be reset — and that is the most common kind of junk.

The solution (in [`TCCReset.withStubBundle`](../PermissionsAuditor/Services/TCCReset.swift)):
1. create a temporary **empty placeholder `.app`** with the required bundle id in `~/Applications`;
2. register it with LaunchServices (`lsregister -f`) — now `tccutil` sees the id;
3. run `tccutil reset …` — `tccd` deletes the rows with that `client`;
4. unregister and delete the placeholder (`lsregister -u` + `rm`) — **guaranteed via `defer`**.

`TCCReset.resetAll/reset` first try directly; on a "No such bundle identifier" error they perform the
stub trick automatically. For orphans, the confirmation dialog honestly states that a placeholder will
be created and removed and that `lsregister` will be called.

## Cleaning up file leftovers (manually)

The TCC grant itself is just one thread. A deleted app often leaves a **file trail** too: a LaunchAgent
(autostart), Preferences, Application Support, HTTPStorages, Caches. The app does **not** touch these
automatically (they are outside TCC), but you can clean them up with commands like these — **review
what `find` prints before deleting anything**:

```sh
id="com.example.gone"
launchctl bootout gui/$(id -u)/$id 2>/dev/null                  # unload the autostart agent
find ~/Library -maxdepth 5 -iname "*$id*" -print                 # list every trace of the bundle id
find ~/Library -maxdepth 5 -iname "*$id*" -exec rm -rf {} +      # ...then delete them
```

> Sign of a "zombie": a `launchctl list` entry with status `78` (the binary can't start) — the app was
> deleted, but its LaunchAgent remained. See [09](09-presence-origin.md).

## What CAN'T be done

- Remove an orphaned grant for a **path client** (not a bundle id) — `tccutil` only accepts bundle ids.
- Delete a specific record with a direct SQL `DELETE` — blocked by SIP.
- Guarantee "deny forever" — `reset` forgets the decision; it doesn't block.

Next: [Glossary →](11-glossary.md)
