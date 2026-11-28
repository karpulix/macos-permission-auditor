import Foundation

/// Snapshot of the macOS registries that prove a component exists, regardless of whether
/// it is currently running, plus a map to each component's executable (LOGIC §5).
/// Built once per refresh on a background thread.
struct ExistenceIndex {
    let launchdLabels: Set<String>           // launchctl list ∪ plist Labels
    let launchdPlistStems: Set<String>       // plist filenames (covers dormant/disabled)
    let runningProcessPaths: [String: String]// running executable basename -> full path
    let executablePaths: [String: String]    // client/label -> on-disk binary (for live signature)
    let normalizedLabels: Set<String>        // labels/stems with case+punctuation stripped
    let normalizedExecutablePaths: [String: String] // normalized label -> binary

    static let empty = ExistenceIndex(launchdLabels: [], launchdPlistStems: [],
                                      runningProcessPaths: [:], executablePaths: [:],
                                      normalizedLabels: [], normalizedExecutablePaths: [:])

    /// Collapse a client/label to a comparison key: lowercase, alphanumerics only.
    /// Bridges `com.apple.callhistory.sync-helper` ⇄ `com.apple.CallHistorySyncHelper`.
    static func normalize(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Present only if a real executable exists — a running process, or a launchd Program still
    /// on disk. A launchd registration whose binary was deleted (a leftover of an uninstalled
    /// app, launchctl status 78) is NOT counted as present.
    func contains(client: String) -> Bool { evidence(for: client) != nil }

    /// Human-readable proof of presence from these registries, or nil if not present.
    func evidence(for client: String) -> String? {
        let last = client.components(separatedBy: ".").last ?? client
        if let p = runningProcessPaths[last] { return "running process: \(p)" }
        if let exe = launchdExecutable(for: client), FileManager.default.fileExists(atPath: exe) {
            return "launchd item: \(exe)"
        }
        return nil
    }

    func launchdExecutable(for client: String) -> String? {
        executablePaths[client] ?? normalizedExecutablePaths[Self.normalize(client)]
    }

    /// Whether a launchd job/plist references this client (declared), regardless of its binary.
    func isRegistered(client: String) -> Bool {
        launchdLabels.contains(client) || launchdPlistStems.contains(client)
            || normalizedLabels.contains(Self.normalize(client))
    }

    /// Best-effort on-disk binary: launchd Program path, running process, then normalized label.
    func executablePath(for client: String) -> String? {
        if let p = executablePaths[client] { return p }
        let last = client.components(separatedBy: ".").last ?? client
        if let p = runningProcessPaths[last] { return p }
        return normalizedExecutablePaths[Self.normalize(client)]
    }

    static func build() -> ExistenceIndex {
        let launchd = scanLaunchd()
        let allLabels = launchdLabelSet().union(launchd.labels)

        var normalizedLabels = Set<String>()
        for s in allLabels { normalizedLabels.insert(normalize(s)) }
        for s in launchd.stems { normalizedLabels.insert(normalize(s)) }

        var normalizedPaths: [String: String] = [:]
        for (key, path) in launchd.paths { normalizedPaths[normalize(key)] = path }

        return ExistenceIndex(
            launchdLabels: allLabels,
            launchdPlistStems: launchd.stems,
            runningProcessPaths: runningProcessMap(),
            executablePaths: launchd.paths,
            normalizedLabels: normalizedLabels,
            normalizedExecutablePaths: normalizedPaths
        )
    }

    // MARK: - Sources

    private static let launchDirs = [
        "/System/Library/LaunchDaemons",
        "/System/Library/LaunchAgents",
        "/Library/LaunchDaemons",
        "/Library/LaunchAgents",
        NSHomeDirectory() + "/Library/LaunchAgents",
    ]

    private static func launchdLabelSet() -> Set<String> {
        // `launchctl list` => "PID\tStatus\tLabel" rows; take the label column.
        let output = Shell.run("/bin/launchctl", ["list"])
        var set = Set<String>()
        for line in output.split(separator: "\n").dropFirst() {
            if let label = line.split(separator: "\t").last {
                set.insert(String(label))
            }
        }
        return set
    }

    /// Scan launchd plists for Label + executable path (Program / ProgramArguments[0]).
    private static func scanLaunchd() -> (labels: Set<String>, stems: Set<String>, paths: [String: String]) {
        let fm = FileManager.default
        var labels = Set<String>()
        var stems = Set<String>()
        var paths: [String: String] = [:]

        for dir in launchDirs {
            guard let names = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for name in names where name.hasSuffix(".plist") {
                let stem = String(name.dropLast(".plist".count))
                stems.insert(stem)

                guard let data = fm.contents(atPath: dir + "/" + name),
                      let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
                else { continue }

                let label = (plist["Label"] as? String) ?? stem
                labels.insert(label)

                var program = plist["Program"] as? String
                if program == nil, let args = plist["ProgramArguments"] as? [String] {
                    program = args.first
                }
                if let program {
                    paths[label] = program
                    paths[stem] = program
                }
            }
        }
        return (labels, stems, paths)
    }

    private static func runningProcessMap() -> [String: String] {
        // `ps -axo comm=` => one full executable path per line.
        let output = Shell.run("/bin/ps", ["-axo", "comm="])
        var map: [String: String] = [:]
        for line in output.split(separator: "\n") {
            let path = line.trimmingCharacters(in: .whitespaces)
            guard !path.isEmpty else { continue }
            let name = path.split(separator: "/").last.map(String.init) ?? path
            map[name] = path
        }
        return map
    }
}
