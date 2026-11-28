import Foundation

/// Last-resort presence signal: ask Spotlight for a bundle's path by its identifier.
/// Catches on-demand `.appex` / `.xpc` / plugins that have no launchd entry and aren't
/// running, yet exist on disk (LOGIC §5).
enum Spotlight {
    static func path(forBundleID id: String) -> String? {
        guard !id.isEmpty, !id.contains("'") else { return nil }
        let output = Shell.run("/usr/bin/mdfind", ["kMDItemCFBundleIdentifier == '\(id)'"])
        return output.split(separator: "\n").first
            .map(String.init)?
            .trimmingCharacters(in: .whitespaces)
    }
}
