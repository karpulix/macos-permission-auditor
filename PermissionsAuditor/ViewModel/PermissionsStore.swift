import Foundation
import Observation
import AppKit

/// Observable app state: loads grants, holds filter/sort state, exposes filtered results
/// (LOGIC §6, §7.4–7.7, §10).
@MainActor
@Observable
final class PermissionsStore {

    enum FilterMode: String, CaseIterable, Identifiable {
        case or, and
        var id: String { rawValue }
        var label: String { self == .or ? "Any" : "All" }
    }

    enum SortOrder: String, CaseIterable, Identifiable {
        case name, permissions, recent
        var id: String { rawValue }
        var label: String {
            switch self {
            case .name: return "Name"
            case .permissions: return "Permissions"
            case .recent: return "Recently changed"
            }
        }
    }

    enum OriginFilter: String, CaseIterable, Identifiable {
        case any, apple, thirdParty
        var id: String { rawValue }
        var label: String {
            switch self {
            case .any: return "Any"
            case .apple: return "Apple"
            case .thirdParty: return "Third-party"
            }
        }
    }

    enum PresenceFilter: String, CaseIterable, Identifiable {
        case any, found, notFound
        var id: String { rawValue }
        var label: String {
            switch self {
            case .any: return "Any"
            case .found: return "Found"
            case .notFound: return "Not found"
            }
        }
    }

    /// A pending revoke awaiting user confirmation (LOGIC: destructive, confirm first).
    enum PendingReset: Identifiable {
        case flush([AppEntry])
        case service(app: AppEntry, grant: PermissionGrant)

        var id: String {
            switch self {
            case .flush(let apps): return "flush:" + apps.map(\.key).joined(separator: ",")
            case .service(let app, let grant): return "svc:\(app.key):\(grant.service)"
            }
        }

        var title: String {
            switch self {
            case .flush(let apps):
                return apps.count == 1 ? "Reset all permissions for this app?"
                                       : "Reset all permissions for \(apps.count) apps?"
            case .service: return "Reset this permission?"
            }
        }

        /// Explains the extra LaunchServices steps used to clean orphaned (uninstalled) ids.
        private static let stubNote = """
        For uninstalled apps macOS rejects the unknown id, so the tool also briefly:
          • creates a stub .app in ~/Applications with that bundle id
          • registers it (lsregister -f), runs the reset above, then
          • unregisters and deletes the stub (lsregister -u)
        """

        var message: String {
            switch self {
            case .flush(let apps):
                var lines = ["This will run:"]
                for app in apps {
                    for client in app.clients { lines.append("  " + TCCReset.allCommand(bundleID: client)) }
                }
                if apps.contains(where: { $0.presence == .notFound }) {
                    lines.append("")
                    lines.append(Self.stubNote)
                }
                lines.append("")
                lines.append("Installed apps are re-prompted next time they need access; leftover grants from uninstalled apps are removed.")
                return lines.joined(separator: "\n")

            case .service(let app, let grant):
                var lines = ["This will run:"]
                for client in app.clients {
                    lines.append("  " + TCCReset.serviceCommand(service: grant.service, bundleID: client))
                }
                if app.presence == .notFound {
                    lines.append("")
                    lines.append(Self.stubNote)
                    lines.append("")
                    lines.append("This removes the leftover \(grant.info.displayName) grant from the uninstalled app.")
                } else {
                    lines.append("")
                    lines.append("\(app.displayName) will be asked again next time it needs \(grant.info.displayName).")
                }
                return lines.joined(separator: "\n")
            }
        }
    }

    // Loaded data
    private(set) var apps: [AppEntry] = []
    private(set) var isLoading = false
    private(set) var fdaGranted = false
    private(set) var sourceErrors: [TCCSource: String] = [:]

    // Revocation
    var selectedApps: Set<String> = []
    var pendingReset: PendingReset?
    var resetReport: String?

    // Filter / sort state
    var selectedServices: Set<String> = []
    var filterMode: FilterMode = .or
    var searchText: String = ""
    var showDenied: Bool = true
    var sortOrder: SortOrder = .name
    var originFilter: OriginFilter = .thirdParty
    var presenceFilter: PresenceFilter = .any

    init() {
        // Synchronous check so the correct screen shows immediately (no onboarding flicker).
        fdaGranted = FullDiskAccess.isGranted()
    }

    // MARK: - Loading

    func refresh() async {
        isLoading = true
        defer { isLoading = false }

        fdaGranted = FullDiskAccess.isGranted()
        guard fdaGranted else {
            apps = []
            sourceErrors = [:]
            return
        }

        let result = await Task.detached(priority: .userInitiated) {
            TCCReader.readAll()
        }.value
        let index = await Task.detached(priority: .userInitiated) {
            ExistenceIndex.build()
        }.value
        sourceErrors = result.errors

        AppResolver.shared.clearCache()
        let grants = result.grants

        // Phase 1 (main): resolve each unique client (name/icon/presence/path via NSWorkspace).
        let byClient = Dictionary(grouping: grants, by: { $0.client })
        var resolved: [String: ResolvedApp] = [:]
        for (client, list) in byClient {
            resolved[client] = AppResolver.shared.resolve(
                client: client, clientType: list.first?.clientType ?? 0, index: index)
        }

        // Merge clients that resolve to the same installed app (LOGIC §5): canonical key.
        func canonicalKey(_ client: String) -> String {
            if let r = resolved[client], r.isApp, let p = r.path { return p }
            return client
        }
        let groups = Dictionary(grouping: grants, by: { canonicalKey($0.client) })

        // Phase 2 (background): origin per group (representative client's csreq + resolved path).
        var inputs: [SignatureClassifier.Input] = []
        inputs.reserveCapacity(groups.count)
        for (key, list) in groups {
            let rep = list[0]
            let path = resolved[rep.client]?.path ?? index.executablePath(for: rep.client)
            inputs.append(.init(client: key, clientType: rep.clientType,
                                csreq: rep.csreq, path: path,
                                fastPresent: resolved[rep.client]?.presence == .found))
        }
        let classifications = await Task.detached(priority: .userInitiated) {
            SignatureClassifier.classify(inputs)
        }.value

        // Phase 3 (main): assemble merged entries (deduped grants, all underlying clients).
        var entries: [AppEntry] = []
        entries.reserveCapacity(groups.count)
        for (key, list) in groups {
            let rep = list[0]
            let c = classifications[key]
                ?? SignatureClassifier.Output(origin: .unknown, teamID: nil, presence: .notFound, spotlightPath: nil)
            AppResolver.shared.finalizeIcon(client: rep.client, presence: c.presence)
            entries.append(AppEntry(
                key: key,
                displayName: AppResolver.shared.cachedName(for: rep.client),
                origin: c.origin,
                teamID: c.teamID,
                presence: c.presence,
                checks: Self.presenceChecks(resolved: resolved[rep.client], client: rep.client,
                                            clientType: rep.clientType, index: index),
                revocable: list.contains { $0.clientType == 0 } || (resolved[rep.client]?.isApp ?? false),
                iconClient: rep.client,
                clients: Self.orderedClients(list),
                grants: Self.dedupeByService(list)
            ))
        }
        apps = entries
    }

    /// Per-signal presence checks for the popover (traffic-light list). Spotlight is queried
    /// lazily by the popover itself. NSRunningApplication is used for accurate running detection.
    private static func presenceChecks(resolved: ResolvedApp?, client: String, clientType: Int,
                                       index: ExistenceIndex) -> [PresenceCheck] {
        let fm = FileManager.default
        let last = client.components(separatedBy: ".").last ?? client
        let appPath = (resolved?.isApp ?? false) ? resolved?.path : nil

        // Real executable on disk: app bundle's binary, a path-client, or a launchd Program.
        var exePath: String?
        if let appPath, let exe = Bundle(path: appPath)?.executableURL?.path, fm.fileExists(atPath: exe) {
            exePath = exe
        } else if clientType == 1, fm.fileExists(atPath: client) {
            exePath = client
        } else if let e = index.launchdExecutable(for: client), fm.fileExists(atPath: e) {
            exePath = e
        }

        // Running: NSRunningApplication by bundle id (handles "Google Chrome" ≠ "Chrome"),
        // then a process inside the app bundle, then the executable-basename heuristic.
        var runDetail: String?
        if clientType == 0, let r = NSRunningApplication.runningApplications(withBundleIdentifier: client).first {
            runDetail = r.executableURL?.path ?? r.bundleURL?.path ?? "pid \(r.processIdentifier)"
        }
        if runDetail == nil, let appPath,
           let m = index.runningProcessPaths.values.first(where: { $0.hasPrefix(appPath) }) {
            runDetail = m
        }
        if runDetail == nil, let p = index.runningProcessPaths[last] { runDetail = p }

        let registered = index.isRegistered(client: client)
        let program = index.launchdExecutable(for: client)

        return [
            PresenceCheck(label: "Installed app bundle", passed: appPath != nil, detail: appPath),
            PresenceCheck(label: "Executable on disk", passed: exePath != nil, detail: exePath),
            PresenceCheck(label: "Running process", passed: runDetail != nil, detail: runDetail),
            PresenceCheck(label: "launchd registration", passed: registered,
                          detail: registered ? (program.map { "Program: \($0)" } ?? "registered") : nil),
        ]
    }

    /// Underlying raw client ids, bundle-id clients first (nicer for revocation).
    private static func orderedClients(_ grants: [PermissionGrant]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for g in grants.sorted(by: { $0.clientType < $1.clientType }) where seen.insert(g.client).inserted {
            out.append(g.client)
        }
        return out
    }

    /// One grant per service, keeping the most-permissive auth (allowed > limited > denied).
    private static func dedupeByService(_ grants: [PermissionGrant]) -> [PermissionGrant] {
        func rank(_ a: TCCAuth) -> Int {
            switch a {
            case .allowed: return 3
            case .limited: return 2
            case .denied:  return 1
            case .unknown: return 0
            }
        }
        var best: [String: PermissionGrant] = [:]
        for g in grants {
            if let e = best[g.service], rank(e.auth) >= rank(g.auth) { continue }
            best[g.service] = g
        }
        return Array(best.values)
    }

    // MARK: - Derived

    /// Services present in the data (respecting `showDenied`), grouped by category for the filter bar.
    var availableCategories: [(category: ServiceCategory, services: [ServiceInfo])] {
        var present: Set<String> = []
        for app in apps {
            for g in app.grants where showDenied || g.auth.isGranted {
                present.insert(g.service)
            }
        }
        let grouped = Dictionary(grouping: present.map { ServiceCatalog.info(for: $0) },
                                 by: { $0.category })
        return grouped
            .map { (category: $0.key, services: $0.value.sorted { $0.displayName < $1.displayName }) }
            .sorted { $0.category.sortIndex < $1.category.sortIndex }
    }

    /// Apps after applying visibility (showDenied), service filter, search, and sort.
    /// Each returned app's `grants` are already trimmed to the visible set.
    var filteredApps: [AppEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var result: [AppEntry] = []

        for app in apps {
            let visible = showDenied ? app.grants : app.grants.filter { $0.auth.isGranted }
            if visible.isEmpty { continue }

            switch originFilter {
            case .any: break
            case .apple: if app.origin != .apple { continue }
            case .thirdParty: if app.origin != .thirdParty { continue }
            }

            switch presenceFilter {
            case .any: break
            case .found: if app.presence != .found { continue }
            case .notFound: if app.presence != .notFound { continue }
            }

            if !selectedServices.isEmpty {
                let visibleServices = Set(visible.map(\.service))
                switch filterMode {
                case .or:
                    if visibleServices.isDisjoint(with: selectedServices) { continue }
                case .and:
                    if !selectedServices.isSubset(of: visibleServices) { continue }
                }
            }

            if !query.isEmpty,
               !app.displayName.lowercased().contains(query),
               !app.clients.contains(where: { $0.lowercased().contains(query) }) {
                continue
            }

            var copy = app
            copy.grants = visible.sorted { $0.info.displayName < $1.info.displayName }
            result.append(copy)
        }

        return result.sorted(by: sortComparator)
    }

    var totalVisibleGrants: Int {
        filteredApps.reduce(0) { $0 + $1.grants.count }
    }

    private func sortComparator(_ a: AppEntry, _ b: AppEntry) -> Bool {
        switch sortOrder {
        case .name:
            return a.displayName.localizedCaseInsensitiveCompare(b.displayName) == .orderedAscending
        case .permissions:
            if a.grants.count != b.grants.count { return a.grants.count > b.grants.count }
            return a.displayName.localizedCaseInsensitiveCompare(b.displayName) == .orderedAscending
        case .recent:
            let da = a.lastModified ?? .distantPast
            let db = b.lastModified ?? .distantPast
            if da != db { return da > db }
            return a.displayName.localizedCaseInsensitiveCompare(b.displayName) == .orderedAscending
        }
    }

    // MARK: - Filter helpers

    func toggleService(_ service: String) {
        if selectedServices.contains(service) { selectedServices.remove(service) }
        else { selectedServices.insert(service) }
    }

    // MARK: - Revocation

    /// Revocable when the app resolves or has a bundle-id client. Found apps reset directly;
    /// orphaned ("not found") ones are cleaned via a temporary stub bundle (see TCCReset).
    func isRevocable(_ app: AppEntry) -> Bool { app.revocable }

    func toggleSelection(_ key: String) {
        if selectedApps.contains(key) { selectedApps.remove(key) }
        else { selectedApps.insert(key) }
    }

    func clearSelection() { selectedApps.removeAll() }

    func requestFlushSelected() {
        let targets = apps.filter { selectedApps.contains($0.key) && isRevocable($0) }
        guard !targets.isEmpty else { return }
        pendingReset = .flush(targets)
    }

    func requestRevoke(_ grant: PermissionGrant, from app: AppEntry) {
        pendingReset = .service(app: app, grant: grant)
    }

    func cancelReset() { pendingReset = nil }

    /// Action is passed in from the alert (via `presenting:`) — reading it from `pendingReset`
    /// here would race with the alert's dismissal clearing it.
    func confirmReset(_ action: PendingReset) async {
        let results: [TCCReset.Result]
        switch action {
        case .flush(let targets):
            let clients = targets.flatMap { $0.clients }
            results = await Task.detached(priority: .userInitiated) {
                clients.map { TCCReset.resetAll(bundleID: $0) }
            }.value
            clearSelection()
        case .service(let app, let grant):
            let clients = app.clients
            let service = grant.service
            results = await Task.detached(priority: .userInitiated) {
                clients.map { TCCReset.reset(service: service, bundleID: $0) }
            }.value
        }

        let failures = results.filter { !$0.success }
        if failures.isEmpty {
            resetReport = "Reset \(results.count) item(s) successfully."
        } else {
            resetReport = "Some resets failed:\n"
                + failures.map { "• \($0.command)\n  \($0.message)" }.joined(separator: "\n")
        }

        await refresh()
    }

    /// Reset clears only the selected permissions — Origin/Presence/Match/Denied are
    /// persistent options and are intentionally left untouched.
    func resetFilters() {
        selectedServices.removeAll()
    }

    /// Selected permission count — what the Reset button clears (and its badge shows).
    var activeFilterCount: Int { selectedServices.count }
}
