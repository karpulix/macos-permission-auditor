# Releasing

How a release is built, signed and published to Homebrew. This is for maintainers; users just run
`brew install --cask karpulix/tools/permissions-auditor`.

## How distribution works

- Releases are **GitHub Releases** of this repository, with `PermissionsAuditor-<version>.zip` attached.
- The Homebrew cask lives in the tap [karpulix/homebrew-tools](https://github.com/karpulix/homebrew-tools)
  as `Casks/permissions-auditor.rb`. That repository is included here as a **git submodule** at
  `packaging/homebrew-tools`, so a release can update the cask in the same run.
- The cask is rendered from the template [`packaging/permissions-auditor.rb.in`](../packaging/permissions-auditor.rb.in).
  Change the template here, never the generated file in the tap.

## Signing: why a self-signed certificate

The app needs Full Disk Access, and macOS ties that grant to the app's **designated requirement**. For an
app signed with a self-signed certificate that requirement is:

```
identifier "com.karpulix.PermissionsAuditor" and certificate leaf = H"<certificate SHA-1>"
```

So as long as every release is signed with **the same certificate**, users grant Full Disk Access once
and it survives upgrades. An ad-hoc signature would change on every build and force users to re-grant
it after each `brew upgrade`.

Builds are **not notarized** (that needs a paid Apple Developer membership), so the cask removes the
quarantine attribute in `postflight_steps`. If the project ever moves to Developer ID + notarization:
switch `PA_SIGN_IDENTITY`, add `notarytool` + `stapler` to the script, drop the `postflight_steps` — and
warn users that they will need to grant Full Disk Access once more, because the designated requirement
changes.

Only the **Release** configuration carries the real bundle id `com.karpulix.PermissionsAuditor`. Debug
builds are `com.karpulix.PermissionsAuditor.dev` ("Permissions Auditor Dev"), so a maintainer's own
builds, signed with a different certificate, never compete with the released app for Full Disk Access
(see [Build and run](02-build-and-run.md#debug-and-release-are-two-different-apps)). The release script
checks the bundle id and the designated requirement of what it ships.

> **Protect the private key.** Anyone holding it can sign a binary that macOS treats as this app —
> including inheriting the Full Disk Access users granted. Keep it only in your keychain and in an
> encrypted backup. If it is ever lost or leaked, create a new identity and tell users to re-grant
> Full Disk Access.

## One-time setup (per release machine)

```sh
# 1. Tools
brew install xcodegen gh
gh auth login

# 2. The tap submodule (needs push access to karpulix/homebrew-tools)
git submodule update --init

# 3. The signing identity — creates "Permissions Auditor Release Signing (self-signed)" in the login keychain
scripts/create-signing-identity.sh
```

Then back up the identity: Keychain Access → My Certificates → *Permissions Auditor Release Signing (self-signed)* →
Export… → `.p12` with a strong password → store it in your password manager. On another machine,
import that `.p12` instead of creating a new identity (a new one would have a different SHA-1).

## Cutting a release

```sh
scripts/release.sh 1.2.0 --dry-run   # build, sign, zip and render the cask into dist/ — publishes nothing
scripts/release.sh 1.2.0             # the real thing
```

The real run:

1. checks that the GitHub repository is **public** (it refuses otherwise: Homebrew can't download
   release assets of a private repository), `main` is clean and up to date, the tag doesn't exist, and
   the identity is present;
2. builds a universal Release (ad-hoc), re-signs it with the self-signed identity and verifies the
   designated requirement;
3. zips it into `dist/`, re-verifies the signature inside the zip, renders the cask with the sha256;
4. bumps `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` in `project.yml`, commits `Release vX.Y.Z`,
   tags it and pushes;
5. creates the GitHub release with the zip and auto-generated notes;
6. commits `Casks/permissions-auditor.rb` to the tap, pushes it, and commits the new submodule pointer
   here.

Afterwards, check it like a user would:

```sh
brew update
brew upgrade --cask permissions-auditor   # or: brew install --cask karpulix/tools/permissions-auditor
codesign -d -r- /Applications/PermissionsAuditor.app
```

## If a release fails halfway

The script stops at the first error. What to do depends on how far it got:

- **Before "Commit and tag"** — nothing was published; fix and re-run.
- **After the tag was pushed, before the GitHub release** — create it by hand:
  `gh release create vX.Y.Z dist/PermissionsAuditor-X.Y.Z.zip --generate-notes`, then do the tap step
  below.
- **Tap step failed** — `cp dist/permissions-auditor.rb packaging/homebrew-tools/Casks/`, commit and push
  inside the submodule, then commit the submodule pointer here.
