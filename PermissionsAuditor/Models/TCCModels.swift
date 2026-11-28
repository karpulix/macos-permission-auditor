import Foundation

/// Authorization state of a TCC grant (maps `access.auth_value`, LOGIC §3.2).
enum TCCAuth: String, Codable, Hashable {
    case allowed
    case limited
    case denied
    case unknown

    /// Whether this grant represents access that was actually given.
    var isGranted: Bool { self == .allowed || self == .limited }

    /// Map raw `auth_value` integer to a case.
    static func fromAuthValue(_ value: Int) -> TCCAuth {
        switch value {
        case 0: return .denied
        case 2: return .allowed
        case 3: return .limited
        default: return .unknown
        }
    }

    /// Legacy schema fallback: older TCC.db has `allowed` (0/1) instead of `auth_value`.
    static func fromLegacyAllowed(_ value: Int) -> TCCAuth {
        value == 1 ? .allowed : .denied
    }
}

/// Which TCC database a grant came from (LOGIC §2).
enum TCCSource: String, Codable, Hashable {
    case user
    case system

    var label: String {
        switch self {
        case .user: return "User"
        case .system: return "System"
        }
    }
}

/// A single permission grant: one row of the `access` table, enriched with catalog info.
struct PermissionGrant: Identifiable, Hashable {
    /// Stable identity = client + service + source.
    var id: String { "\(client)|\(service)|\(source.rawValue)" }

    let client: String          // bundle id or absolute path (the app/binary)
    let clientType: Int         // 0 = bundle id, 1 = absolute path
    let service: String         // raw kTCCService* identifier
    let auth: TCCAuth
    let authReason: Int?
    let indirectTarget: String? // for Automation: the app being controlled
    let lastModified: Date?
    let source: TCCSource
    let csreq: Data?            // code-signing requirement recorded by TCC (origin, LOGIC §4)

    /// Human-readable catalog info for this service (name, symbol, category, deep link).
    var info: ServiceInfo { ServiceCatalog.info(for: service) }
}

/// Whether the client could be found anywhere on the system (LOGIC §5).
enum AppPresence: String, Codable, Hashable {
    case found
    case notFound
}

/// One presence signal and whether it passed — shown as a traffic-light row (LOGIC §5).
struct PresenceCheck: Identifiable, Hashable {
    let label: String
    let passed: Bool
    let detail: String?
    var id: String { label }
}

/// One application (or binary) with all of its grants grouped (LOGIC §6).
struct AppEntry: Identifiable, Hashable {
    var id: String { key }

    let key: String             // canonical group key (resolved app path, or raw client)
    let displayName: String
    let origin: AppOrigin       // Apple system / third-party / unknown
    let teamID: String?         // Developer ID team, for third-party clients
    let presence: AppPresence   // found anywhere on the system, or not
    let checks: [PresenceCheck] // per-signal pass/fail, shown in the presence popover
    let revocable: Bool         // can be reset via tccutil (bundle-id / resolved app)
    let iconClient: String      // raw client used for the cached icon/name lookup
    let clients: [String]       // all underlying raw TCC client identifiers (for revocation)
    var grants: [PermissionGrant]  // deduped to one per service (most-permissive auth)

    static func == (lhs: AppEntry, rhs: AppEntry) -> Bool {
        lhs.key == rhs.key &&
        lhs.displayName == rhs.displayName &&
        lhs.origin == rhs.origin &&
        lhs.teamID == rhs.teamID &&
        lhs.presence == rhs.presence &&
        lhs.grants == rhs.grants
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(key)
        hasher.combine(grants)
    }

    /// Distinct services this app holds (any auth state).
    var services: Set<String> { Set(grants.map(\.service)) }

    /// Most recent change across this app's grants.
    var lastModified: Date? { grants.compactMap(\.lastModified).max() }
}
