import Foundation

/// Revokes (forgets) TCC grants via `tccutil`. Direct SQL is impossible — TCC.db writes are
/// SIP-protected and only `tccd` may modify it. `reset` forgets a decision (allow or deny),
/// so the app is re-prompted next time it needs access.
///
/// For orphaned grants (the app is uninstalled), `tccutil` rejects the unknown bundle id.
/// We work around this by briefly registering a stub `.app` with that bundle id in
/// ~/Applications so LaunchServices resolves it, running the reset, then removing the stub.
enum TCCReset {
    struct Result {
        let command: String
        let success: Bool
        let message: String
    }

    /// tccutil wants the service name without the `kTCCService` prefix (e.g. Camera, Liverpool).
    static func shortService(_ raw: String) -> String {
        raw.hasPrefix("kTCCService") ? String(raw.dropFirst("kTCCService".count)) : raw
    }

    static func allCommand(bundleID: String) -> String {
        "tccutil reset All \(bundleID)"
    }

    static func serviceCommand(service raw: String, bundleID: String) -> String {
        "tccutil reset \(shortService(raw)) \(bundleID)"
    }

    static func resetAll(bundleID: String) -> Result {
        revoke(args: ["reset", "All", bundleID], display: allCommand(bundleID: bundleID), bundleID: bundleID)
    }

    static func reset(service raw: String, bundleID: String) -> Result {
        revoke(args: ["reset", shortService(raw), bundleID],
               display: serviceCommand(service: raw, bundleID: bundleID), bundleID: bundleID)
    }

    // MARK: - Core

    /// Run tccutil; if it fails because the bundle is unknown (orphaned), retry behind a stub app.
    private static func revoke(args: [String], display: String, bundleID: String) -> Result {
        let direct = run(args, display: display)
        if direct.success || !isUnknownBundle(direct) { return direct }
        return withStubBundle(bundleID) { run(args, display: display) } ?? direct
    }

    private static func run(_ args: [String], display: String) -> Result {
        let r = Shell.runResult("/usr/bin/tccutil", args)
        let ok = r.status == 0
        return Result(command: display, success: ok,
                      message: ok ? "OK" : (r.output.isEmpty ? "exit \(r.status)" : r.output))
    }

    private static func isUnknownBundle(_ r: Result) -> Bool {
        r.message.contains("No such bundle identifier") || r.message.contains("-10814")
    }

    // MARK: - Stub-bundle workaround for orphaned grants

    private static let lsregister =
        "/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister"

    /// Create+register a stub .app for `bundleID`, run `body`, then unregister+delete the stub.
    private static func withStubBundle(_ bundleID: String, _ body: () -> Result) -> Result? {
        let fm = FileManager.default
        let appsDir = (NSHomeDirectory() as NSString).appendingPathComponent("Applications")
        let appPath = (appsDir as NSString).appendingPathComponent("PermAuditorStub-\(UUID().uuidString).app")
        let macOS = (appPath as NSString).appendingPathComponent("Contents/MacOS")
        let exe = (macOS as NSString).appendingPathComponent("Stub")

        defer {
            _ = Shell.runResult(lsregister, ["-u", appPath])
            try? fm.removeItem(atPath: appPath)
        }

        do {
            try fm.createDirectory(atPath: macOS, withIntermediateDirectories: true)
            let info = """
            <?xml version="1.0" encoding="UTF-8"?>
            <plist version="1.0"><dict>
            <key>CFBundleIdentifier</key><string>\(bundleID)</string>
            <key>CFBundleName</key><string>Stub</string>
            <key>CFBundleExecutable</key><string>Stub</string>
            <key>CFBundlePackageType</key><string>APPL</string>
            </dict></plist>
            """
            try info.write(toFile: (appPath as NSString).appendingPathComponent("Contents/Info.plist"),
                           atomically: true, encoding: .utf8)
            try "#!/bin/sh\n".write(toFile: exe, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: exe)
        } catch {
            return nil
        }

        _ = Shell.runResult(lsregister, ["-f", appPath])
        Thread.sleep(forTimeInterval: 0.3) // let LaunchServices settle
        return body()
    }
}
