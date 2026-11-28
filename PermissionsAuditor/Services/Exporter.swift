import Foundation

/// Exports the current (filtered) list to CSV or JSON (LOGIC §7.7).
enum Exporter {

    // MARK: - CSV (one row per grant)

    static func csv(_ apps: [AppEntry]) -> String {
        var lines = ["app_name,client,client_type,origin,team_id,presence,service,service_name,auth,source,last_modified"]
        let iso = ISO8601DateFormatter()
        for app in apps {
            for g in app.grants {
                let cols = [
                    app.displayName,
                    app.clients.joined(separator: " | "),
                    String(g.clientType),
                    app.origin.rawValue,
                    app.teamID ?? "",
                    app.presence.rawValue,
                    g.service,
                    g.info.displayName,
                    g.auth.rawValue,
                    g.source.rawValue,
                    g.lastModified.map { iso.string(from: $0) } ?? "",
                ]
                lines.append(cols.map(escapeCSV).joined(separator: ","))
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func escapeCSV(_ field: String) -> String {
        if field.contains(",") || field.contains("\"") || field.contains("\n") {
            return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return field
    }

    // MARK: - JSON (nested structure, LOGIC §6)

    private struct ExportGrant: Codable {
        let service: String
        let serviceName: String
        let category: String
        let auth: String
        let source: String
        let indirectTarget: String?
        let lastModified: String?
    }

    private struct ExportApp: Codable {
        let name: String
        let clients: [String]
        let origin: String
        let teamID: String?
        let presence: String
        let grants: [ExportGrant]
    }

    static func json(_ apps: [AppEntry]) throws -> Data {
        let iso = ISO8601DateFormatter()
        let payload = apps.map { app in
            ExportApp(
                name: app.displayName,
                clients: app.clients,
                origin: app.origin.rawValue,
                teamID: app.teamID,
                presence: app.presence.rawValue,
                grants: app.grants.map { g in
                    ExportGrant(
                        service: g.service,
                        serviceName: g.info.displayName,
                        category: g.info.category.rawValue,
                        auth: g.auth.rawValue,
                        source: g.source.rawValue,
                        indirectTarget: g.indirectTarget,
                        lastModified: g.lastModified.map { iso.string(from: $0) }
                    )
                }
            )
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(payload)
    }

    static func defaultFileName(ext: String) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return "permissions-audit-\(df.string(from: Date())).\(ext)"
    }
}
