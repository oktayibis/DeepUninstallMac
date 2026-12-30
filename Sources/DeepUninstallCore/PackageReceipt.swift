import Foundation

/// Record of an installer package (`/private/var/db/receipts/<id>.plist` + `.bom`).
struct PackageReceipt: Sendable {
    let id: String
    let plist: URL
    /// Absolute paths of everything the package installed.
    let paths: Set<String>

    /// Reads all third-party receipts.
    static func load(from directory: URL, root: URL) -> [PackageReceipt] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        let plists = files.filter { $0.pathExtension == "plist" && !$0.lastPathComponent.lowercased().hasPrefix("com.apple.") }
        return Parallel.map(plists) { read($0, root: root) }.compactMap { $0 }
    }

    private static func read(_ plist: URL, root: URL) -> PackageReceipt? {
        guard let info = NSDictionary(contentsOf: plist) else { return nil }
        let id = info["PackageIdentifier"] as? String ?? plist.deletingPathExtension().lastPathComponent
        let prefix = (info["InstallPrefixPath"] as? String ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let bom = plist.deletingPathExtension().appendingPathExtension("bom")
        let (status, output, _) = Remover.run("/usr/bin/lsbom", ["-s", bom.path])
        var paths = Set<String>()
        if status == 0 {
            let base = root.standardizedFileURL.path
            let start = (base == "/" ? "" : base) + (prefix.isEmpty ? "" : "/" + prefix)
            for line in output.split(separator: "\n") where line.hasPrefix("./") {
                paths.insert(start + line.dropFirst(1))
            }
        }
        return PackageReceipt(id: id, plist: plist, paths: paths)
    }
}
