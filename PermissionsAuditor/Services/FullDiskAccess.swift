import AppKit

/// Detects whether this app has Full Disk Access, and helps the user grant it (LOGIC §8).
enum FullDiskAccess {
    /// Definitive check: try to actually read bytes from the system TCC.db.
    ///
    /// We probe the *system* database (`/Library/Application Support/com.apple.TCC/TCC.db`)
    /// rather than the per-user one: the system DB always exists and is gated exactly by
    /// Full Disk Access, whereas the user DB (`~/Library/.../com.apple.TCC/TCC.db`) is
    /// created lazily and is absent on machines with no user-scoped TCC grants — reading a
    /// missing file throws, making the probe report "not granted" even when FDA is on.
    ///
    /// Without FDA the open/read throws EPERM; with it we get data back.
    static func isGranted() -> Bool {
        let url = URL(fileURLWithPath: TCCReader.systemDBPath)
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 16)) != nil
    }

    /// Open System Settings at the Full Disk Access list.
    static func openSettings() {
        SettingsLink.open(anchor: "Privacy_AllFiles")
    }
}
