import Foundation

/// Result of reading the TCC databases (LOGIC §2, §3, §10).
struct TCCReadResult {
    var grants: [PermissionGrant] = []
    /// Per-source error message (e.g. permission denied when FDA is missing).
    var errors: [TCCSource: String] = [:]
}

/// Reads grants from the user and system TCC.db files.
enum TCCReader {
    static var userDBPath: String {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.apple.TCC/TCC.db")
            .path
    }

    static let systemDBPath = "/Library/Application Support/com.apple.TCC/TCC.db"

    /// Read both databases; failures are recorded per-source, not thrown (LOGIC §2).
    static func readAll() -> TCCReadResult {
        var result = TCCReadResult()
        for (path, source) in [(userDBPath, TCCSource.user), (systemDBPath, .system)] {
            do {
                result.grants += try read(path: path, source: source)
            } catch {
                result.errors[source] = String(describing: error)
            }
        }
        return result
    }

    /// Copy the DB (+ WAL/SHM) to temp, open read-only, discover columns, read rows.
    static func read(path: String, source: TCCSource) throws -> [PermissionGrant] {
        let fm = FileManager.default
        let tmpDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("tccread-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        // Copy main DB (throws EPERM here when FDA is missing) + sidecar WAL/SHM.
        let dbCopy = tmpDir.appendingPathComponent("TCC.db")
        try fm.copyItem(at: URL(fileURLWithPath: path), to: dbCopy)
        for suffix in ["-wal", "-shm"] {
            let side = URL(fileURLWithPath: path + suffix)
            if fm.fileExists(atPath: side.path) {
                try? fm.copyItem(at: side, to: tmpDir.appendingPathComponent("TCC.db" + suffix))
            }
        }

        let db = try SQLiteDB(readOnlyPath: dbCopy.path)
        let present = Set(db.columns(of: "access"))
        guard present.contains("service"), present.contains("client") else {
            return [] // unexpected schema
        }

        // Select only columns that exist in this OS version's schema (LOGIC §3.1).
        let wanted = ["service", "client", "client_type", "auth_value", "allowed",
                      "auth_reason", "indirect_object_identifier", "last_modified", "csreq"]
        let selected = wanted.filter { present.contains($0) }
        var idx: [String: Int32] = [:]
        for (i, name) in selected.enumerated() { idx[name] = Int32(i) }

        let sql = "SELECT \(selected.joined(separator: ", ")) FROM access"
        let stmt = try db.prepare(sql)

        var grants: [PermissionGrant] = []
        while stmt.step() {
            guard let service = idx["service"].flatMap({ stmt.text($0) }),
                  let client = idx["client"].flatMap({ stmt.text($0) }) else { continue }

            let clientType = idx["client_type"].flatMap { stmt.int($0) } ?? 0

            let auth: TCCAuth
            if let i = idx["auth_value"], let v = stmt.int(i) {
                auth = TCCAuth.fromAuthValue(v)
            } else if let i = idx["allowed"], let v = stmt.int(i) {
                auth = TCCAuth.fromLegacyAllowed(v)
            } else {
                auth = .unknown
            }

            let authReason = idx["auth_reason"].flatMap { stmt.int($0) }
            let indirect = idx["indirect_object_identifier"].flatMap { stmt.text($0) }
                .flatMap { $0 == "UNUSED" ? nil : $0 }
            let lastModified = idx["last_modified"].flatMap { stmt.int($0) }
                .map { Date(timeIntervalSince1970: TimeInterval($0)) }
            let csreq = idx["csreq"].flatMap { stmt.blob($0) }

            grants.append(PermissionGrant(
                client: client,
                clientType: clientType,
                service: service,
                auth: auth,
                authReason: authReason,
                indirectTarget: indirect,
                lastModified: lastModified,
                source: source,
                csreq: csreq
            ))
        }
        return grants
    }
}
