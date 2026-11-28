import AppKit

/// Display info resolved for a TCC client (LOGIC §5).
struct ResolvedApp {
    let displayName: String
    let isApp: Bool       // resolved to a real app/file (keep its icon)
    let icon: NSImage
    let presence: AppPresence
    let path: String?     // located app/binary path, for live signature checks
}

/// Resolves a TCC `client` (bundle id or path) to a name + icon + fast presence, with caching.
/// NSWorkspace must be used on the main actor.
@MainActor
final class AppResolver {
    static let shared = AppResolver()
    private var cache: [String: ResolvedApp] = [:]

    private static func symbolIcon(_ name: String) -> NSImage {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)
            ?? NSImage(size: NSSize(width: 32, height: 32))
    }
    private static let daemonIcon = symbolIcon("gearshape.2")
    private static let missingIcon = symbolIcon("questionmark.app.dashed")

    func resolve(client: String, clientType: Int, index: ExistenceIndex) -> ResolvedApp {
        if let cached = cache[client] { return cached }
        let resolved = compute(client: client, clientType: clientType, index: index)
        cache[client] = resolved
        return resolved
    }

    func clearCache() { cache.removeAll() }

    /// Icon for an already-resolved client (cache is populated during load).
    func cachedIcon(for client: String) -> NSImage {
        cache[client]?.icon ?? Self.missingIcon
    }

    func cachedName(for client: String) -> String {
        cache[client]?.displayName ?? client
    }

    /// Reconcile a non-app client's icon with its final presence (after background
    /// classification, which may have found it via Spotlight). App icons are kept.
    func finalizeIcon(client: String, presence: AppPresence) {
        guard let r = cache[client], !r.isApp else { return }
        let icon = presence == .found ? Self.daemonIcon : Self.missingIcon
        cache[client] = ResolvedApp(displayName: r.displayName, isApp: false, icon: icon,
                                    presence: presence, path: r.path)
    }

    /// Resolve a name-based client ("<Name>.app" / "<Name>.app.bundle", possibly a full path)
    /// to an installed app by matching the .app filename in standard locations.
    private static func locateAppByName(_ client: String) -> URL? {
        let dirs = ["/Applications", "/Applications/Utilities",
                    "/System/Applications", "/System/Applications/Utilities",
                    NSHomeDirectory() + "/Applications"]
        // Try the whole string and its last path component (handles bare names and paths).
        for candidate in [client, (client as NSString).lastPathComponent] {
            var name = candidate
            if name.hasSuffix(".bundle") { name.removeLast(".bundle".count) }
            guard name.hasSuffix(".app") else { continue }
            for dir in dirs {
                let path = (dir as NSString).appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: path) { return URL(fileURLWithPath: path) }
            }
        }
        return nil
    }

    private func compute(client: String, clientType: Int, index: ExistenceIndex) -> ResolvedApp {
        let ws = NSWorkspace.shared

        // Try to locate an app bundle / file for the client.
        var appURL: URL?
        if clientType == 0 {
            appURL = ws.urlForApplication(withBundleIdentifier: client)
        } else {
            let url = URL(fileURLWithPath: client)
            if FileManager.default.fileExists(atPath: url.path) { appURL = url }
        }
        // Some TCC entries (notably Screen Recording) store the client as "<Name>.app" or
        // "<Name>.app.bundle" instead of a bundle id — resolve those to the installed app.
        if appURL == nil {
            appURL = Self.locateAppByName(client)
        }
        let isApp = appURL != nil

        // Fast presence: resolved app, OR an existing path, OR an existence-registry signal.
        let present = isApp
            || (clientType == 1 && FileManager.default.fileExists(atPath: client))
            || index.contains(client: client)
        let presence: AppPresence = present ? .found : .notFound

        // Name: bundle display name → localized file name → bundle id / last path component.
        var name = client
        if let appURL {
            if let bundle = Bundle(url: appURL),
               let info = bundle.infoDictionary,
               let n = (info["CFBundleDisplayName"] ?? info["CFBundleName"]) as? String,
               !n.isEmpty {
                name = n
            } else {
                name = FileManager.default.displayName(atPath: appURL.path)
            }
        } else if clientType == 1 {
            name = URL(fileURLWithPath: client).lastPathComponent
        }

        // Icon: real app icon → generic daemon gear (found) → missing placeholder.
        let icon: NSImage
        if let appURL {
            icon = ws.icon(forFile: appURL.path)
        } else {
            icon = present ? Self.daemonIcon : Self.missingIcon
        }

        let path = appURL?.path ?? (clientType == 1 ? client : nil)
        return ResolvedApp(displayName: name, isApp: isApp, icon: icon, presence: presence, path: path)
    }
}
