import AppKit

/// Opens the relevant System Settings > Privacy & Security pane to revoke a grant (LOGIC §4).
enum SettingsLink {
    /// Ventura+/Tahoe URL scheme. Empty anchor opens the Privacy & Security root.
    private static let base = "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension"

    static func open(anchor: String) {
        let urlString = anchor.isEmpty ? base : "\(base)?\(anchor)"
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }

    static func open(for info: ServiceInfo) {
        open(anchor: info.settingsAnchor)
    }
}
