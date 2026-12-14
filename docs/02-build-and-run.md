# 02 — Build and run

## What you need

- **macOS 26 (Tahoe)** — required for Liquid Glass and system-level APIs. On macOS 27 the app builds and
  launches, but shows only the "isn't supported" screen: the per-user TCC.db can't be read there (see
  [TCC concepts](04-tcc-concepts.md)).
- **Xcode 26** or later (provides the Swift compiler and the SDK).
- **XcodeGen** — generates the `.xcodeproj` from the plain-text `project.yml`:
  ```sh
  brew install xcodegen
  ```

No Apple Developer account is needed to build and run the app locally.

## Why there is no `.xcodeproj` in the repository

`PermissionsAuditor.xcodeproj` is **generated**. The project is described in the human-readable
[`project.yml`](../project.yml), and XcodeGen builds the `.xcodeproj` from it. This is convenient: no
need to commit a huge unreadable `project.pbxproj`, and git merge conflicts in it disappear.

> Any change to the set of files (added/removed a `.swift` file) → run `xcodegen generate` again so the
> project "sees" the new files.

## Building from the terminal

```sh
cd macos-permission-auditor

# 1) generate the .xcodeproj from project.yml
xcodegen generate

# 2) build
xcodebuild -project PermissionsAuditor.xcodeproj \
           -scheme PermissionsAuditor \
           -configuration Debug \
           -derivedDataPath build \
           build
```

The `.app` ends up in `build/Build/Products/Debug/PermissionsAuditor.app`. Run it:

```sh
open build/Build/Products/Debug/PermissionsAuditor.app
```

## Building with Xcode

Open `PermissionsAuditor.xcodeproj` (after `xcodegen generate`) and press ▶︎ (**⌘R**).

## Debug and Release are two different apps

| | Debug (Xcode, ⌘R) | Release (Homebrew, GitHub releases) |
|---|---|---|
| Bundle id | `com.karpulix.PermissionsAuditor.dev` | `com.karpulix.PermissionsAuditor` |
| Name in System Settings | Permissions Auditor Dev | Permissions Auditor |

This is set per configuration in [`project.yml`](../project.yml) (`PRODUCT_BUNDLE_IDENTIFIER`,
`APP_DISPLAY_NAME`). The reason is Full Disk Access: TCC keeps **one** entry per bundle id, tied to the
signature of the copy that was granted. A local build and the Homebrew install are signed with different
certificates, so if they shared an id, granting access to one would silently take it from the other.
With separate ids each gets its own row in the Full Disk Access list, and you can run both side by side.

To forget a grant (for example after switching certificates):

```sh
tccutil reset SystemPolicyAllFiles com.karpulix.PermissionsAuditor.dev   # Debug build
tccutil reset SystemPolicyAllFiles com.karpulix.PermissionsAuditor       # Release / Homebrew
```

## Code signing

Signing is configured in [`Configs/Signing.xcconfig`](../Configs/Signing.xcconfig), not in
`project.yml`.

**By default builds are ad-hoc signed** ("Sign to Run Locally"): it works on any Mac with no
certificate at all. The downside is that an ad-hoc signature changes on every build.

Why that matters: **Full Disk Access is tied to the app's code signature** (its *designated
requirement*), not to its path. With an ad-hoc signature macOS sees every rebuild as a different app,
so you have to grant Full Disk Access again after each build. With a stable certificate the grant
**survives rebuilds** — grant it once and it keeps working.

To sign local builds with a stable identity:

```sh
security find-identity -v -p codesigning           # list your identities
cp Configs/Signing.local.xcconfig.example Configs/Signing.local.xcconfig
# edit Configs/Signing.local.xcconfig: put the SHA-1 of your identity (and team id, if any)
xcodegen generate
```

`Signing.local.xcconfig` is git-ignored and picked up automatically via `#include?`. An "Apple
Development" certificate (you get one by signing into Xcode with an Apple ID) works fine. Pinning it by
SHA-1 avoids ambiguity when several certificates have similar names.

Release builds are signed separately by [`scripts/release.sh`](../scripts/release.sh) with the
project's self-signed certificate — see [Releasing](releasing.md).

## First launch: grant Full Disk Access

The app needs access to protected system databases (see [04](04-tcc-concepts.md)). On first launch it
shows an onboarding screen:

1. Click **Open Full Disk Access Settings** (System Settings opens).
2. Turn on the switch next to **Permissions Auditor** (**Permissions Auditor Dev** for a Debug build)
   in the Full Disk Access list.
3. Go back to the app and click **Re-check**.

The list then fills with data.

## Installing it as a "normal" app

The easiest way is Homebrew:

```sh
brew install --cask karpulix/tools/permissions-auditor
```

Or build Release yourself and copy it to `/Applications`:

```sh
xcodebuild -project PermissionsAuditor.xcodeproj -scheme PermissionsAuditor \
           -configuration Release -derivedDataPath build build
cp -R build/Build/Products/Release/PermissionsAuditor.app /Applications/
```

If you sign with the same stable identity, a previously granted Full Disk Access keeps working.

Pick **one** of the two. A self-built Release has the same bundle id and path as the Homebrew app but a
different signature, so the two would fight over the Full Disk Access grant, and `brew install` refuses
to overwrite an app it didn't install. To switch from a self-built copy to Homebrew:

```sh
rm -rf /Applications/PermissionsAuditor.app
tccutil reset SystemPolicyAllFiles com.karpulix.PermissionsAuditor
brew install --cask karpulix/tools/permissions-auditor   # then grant Full Disk Access once
```

Next: [architecture →](03-architecture.md)
