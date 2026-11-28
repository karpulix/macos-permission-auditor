import SwiftUI
import AppKit

/// One table row: icon | name | flow-wrapped permission chips (LOGIC §1, §7.3).
struct AppRow: View {
    let app: AppEntry
    let store: PermissionsStore

    @State private var copied = false
    @State private var showChecks = false

    private var revocable: Bool { store.isRevocable(app) }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if revocable {
                Toggle(isOn: Binding(
                    get: { store.selectedApps.contains(app.key) },
                    set: { _ in store.toggleSelection(app.key) }
                )) { EmptyView() }
                .toggleStyle(.checkbox)
                .labelsHidden()
            } else {
                Color.clear.frame(width: 14)
            }

            Image(nsImage: AppResolver.shared.cachedIcon(for: app.iconClient))
                .resizable()
                .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(app.displayName)
                        .font(.body.weight(.medium))
                        .lineLimit(1)

                    Button(action: copyIdentifier) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.caption)
                            .foregroundStyle(copied ? Color.green : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Copy identifier: \(app.clients.joined(separator: ", "))")

                    if app.origin == .apple {
                        badge("Apple", systemImage: "apple.logo", color: .secondary)
                    }

                    Button { showChecks = true } label: {
                        switch app.presence {
                        case .found:
                            badge("found", systemImage: "checkmark.circle", color: .green)
                        case .notFound:
                            badge("not found", systemImage: "questionmark.circle", color: .orange)
                        }
                    }
                    .buttonStyle(.plain)
                    .help("Why this verdict?")
                    .popover(isPresented: $showChecks, arrowEdge: .bottom) {
                        PresenceChecksView(app: app)
                    }
                }
                .help(app.clients.joined(separator: "\n"))

                FlowLayout(spacing: 6) {
                    ForEach(app.grants) { grant in
                        PermissionChip(grant: grant,
                                       onRevoke: revocable ? { store.requestRevoke(grant, from: app) } : nil)
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
    }

    private func copyIdentifier() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(app.clients.joined(separator: "\n"), forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { copied = false }
    }

    private func badge(_ text: String, systemImage: String, color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: systemImage)
            Text(text)
        }
        .font(.caption2)
        .foregroundStyle(color)
        .padding(.horizontal, 6)
        .padding(.vertical, 1)
        .background(color.opacity(0.12), in: Capsule())
    }
}

/// Popover listing each presence signal with a green/red traffic-light dot (LOGIC §5).
struct PresenceChecksView: View {
    let app: AppEntry
    @State private var spotlight: PresenceCheck?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(app.presence == .found ? "Found" : "Not found")
                    .font(.headline)
                    .foregroundStyle(app.presence == .found ? .green : .orange)
                Text("— presence signals").foregroundStyle(.secondary).font(.subheadline)
            }

            ForEach(app.checks) { row($0) }

            if let spotlight {
                row(spotlight)
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small).frame(width: 10)
                    Text("Spotlight index").foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(14)
        .frame(width: 380, alignment: .leading)
        .task {
            let id = app.clients.first(where: { !$0.contains("/") }) ?? app.clients.first ?? app.key
            let path = await Task.detached { Spotlight.path(forBundleID: id) }.value
            spotlight = PresenceCheck(label: "Spotlight index", passed: path != nil, detail: path)
        }
    }

    private func row(_ check: PresenceCheck) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(check.passed ? Color.green : Color.red)
                .frame(width: 10, height: 10)
                .padding(.top, 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(check.label)
                if let detail = check.detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
