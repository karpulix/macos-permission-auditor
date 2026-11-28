import SwiftUI

/// A permission chip shown in an app row. Click opens System Settings to revoke (LOGIC §7.3).
/// Metadata (source / last changed / target) is surfaced on hover via help tooltip (LOGIC §11).
struct PermissionChip: View {
    let grant: PermissionGrant
    var onRevoke: (() -> Void)?   // nil = not revocable (path/orphaned client)

    private var tint: Color { grant.info.category.color }
    private var isDenied: Bool { grant.auth == .denied }

    var body: some View {
        HStack(spacing: 4) {
            Button {
                SettingsLink.open(for: grant.info)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: grant.info.symbol)
                    Text(grant.info.displayName)
                    if grant.auth == .limited {
                        Text("limited").foregroundStyle(.secondary)
                    }
                }
                .strikethrough(isDenied)
            }
            .buttonStyle(.plain)
            .help(tooltip)

            if let onRevoke {
                Button(action: onRevoke) {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .help("Reset this permission (tccutil)")
            }
        }
        .font(.caption)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(tint.opacity(isDenied ? 0.06 : 0.16), in: Capsule())
        .foregroundStyle(isDenied ? AnyShapeStyle(.secondary) : AnyShapeStyle(tint))
        .overlay(Capsule().strokeBorder(tint.opacity(isDenied ? 0.15 : 0.3)))
    }

    private var tooltip: String {
        var parts: [String] = []
        parts.append("\(grant.info.displayName) — \(grant.auth.rawValue)")
        parts.append("Source: \(grant.source.label) database")
        if let date = grant.lastModified {
            parts.append("Changed: \(date.formatted(date: .abbreviated, time: .shortened))")
        }
        if let target = grant.indirectTarget {
            parts.append("Controls: \(target)")
        }
        parts.append("Click to open in System Settings")
        return parts.joined(separator: "\n")
    }
}
