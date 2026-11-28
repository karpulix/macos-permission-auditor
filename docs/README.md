# Permissions Auditor — Documentation

Documentation for **Permissions Auditor**, a native macOS utility that shows which privacy
permissions (TCC) have been granted to apps and lets you revoke them.

These docs are written for someone who has **never built a macOS / Swift app**. Technical terms are
kept as-is (easier to search for), with plain-language explanations around them.

> A Russian version of these docs lives in [`ru/`](ru/README.md). The English version is the
> canonical one.

## Where to start

If you have just opened the project, read in order:

1. [01 — What the app is](01-overview.md) — what it does and why.
2. [02 — Build and run](02-build-and-run.md) — tools, commands, code signing, Full Disk Access.
3. [03 — Architecture](03-architecture.md) — the layers and how data flows through them.
4. [04 — macOS concepts: TCC, FDA, SIP, launchd, code signing](04-tcc-concepts.md) — the theory you need to understand the code.

## Code reference (by module)

5. [05 — Models](05-models.md) — `TCCModels`, `ServiceCatalog`.
6. [06 — Services](06-services.md) — reading the databases, classification, revoking permissions, etc.
7. [07 — ViewModel (`PermissionsStore`)](07-viewmodel.md) — app state and the loading pipeline.
8. [08 — Views (SwiftUI)](08-views.md) — screens and components.

## Deep dives (how the tricky parts work)

9. [09 — Presence and Origin: how we decide "found" and "Apple"](09-presence-origin.md)
10. [10 — Revocation and cleaning up leftovers](10-revocation.md)
11. [11 — Glossary](11-glossary.md) — short definitions of every term.

## More

- [Releasing](releasing.md) — how a release is built, signed and published to Homebrew (maintainers).
- [Design spec](design-spec.md) — the original specification written before the code. Useful for
  the "why it was designed this way".

---

### Project map at a glance

```
macos-permission-auditor/
├── project.yml                 # project description for the XcodeGen generator
├── Configs/                    # code-signing settings (xcconfig)
├── scripts/                    # release and signing-identity scripts
├── packaging/                  # Homebrew cask template + homebrew-tools tap (git submodule)
├── docs/                       # this documentation
└── PermissionsAuditor/
    ├── App/                    # entry point, Info.plist, entitlements
    ├── Models/                 # "what the data is": structs, enums
    ├── Services/               # "how to get/process the data": reading TCC, signatures, resets…
    ├── ViewModel/              # "screen state": PermissionsStore
    ├── Views/                  # "how to draw it": SwiftUI components
    └── Assets.xcassets/        # app icon
```

The key idea: **Models = data**, **Services = logic**, **ViewModel = state**, **Views = UI**.
A classic separation so that each file is responsible for one thing.
