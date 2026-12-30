import AppKit
import DeepUninstallCore
import SwiftUI

/// Files and folders the user never wants to see in a list again.
@MainActor
@Observable
final class Exclusions {
    private static let key = "excludedPaths"
    private(set) var paths: [String] = UserDefaults.standard.stringArray(forKey: key) ?? []

    /// Excluding a folder also covers everything inside, and protects its parents from being removed whole.
    func contains(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        return paths.contains { path == $0 || path.hasPrefix($0 + "/") || $0.hasPrefix(path + "/") }
    }

    func add(_ url: URL) {
        guard !contains(url) else { return }
        paths.append(url.standardizedFileURL.path)
        UserDefaults.standard.set(paths, forKey: Self.key)
    }

    func remove(_ path: String) {
        paths.removeAll { $0 == path }
        UserDefaults.standard.set(paths, forKey: Self.key)
    }
}

@MainActor
@Observable
final class CleanupModel {
    var items: [CleanupItem] = []
    var selected = Set<String>()
    var pending = Set<CleanupGroup>()
    var hasScanned = false
    var freeSpace = DiskSpace.available()
    let totalSpace = DiskSpace.total()

    var isScanning: Bool { !pending.isEmpty }
    var selectedItems: [CleanupItem] { items.filter { selected.contains($0.id) } }
    var groups: [(CleanupGroup, [CleanupItem])] {
        Dictionary(grouping: items, by: \.group).sorted { $0.key < $1.key }
    }

    func scan(includePersonalFolders: Bool, exclusions: Exclusions) async {
        guard !isScanning else { return }
        items = []
        selected = []
        hasScanned = true
        pending = Set(CleanupGroup.allCases)
        let running = NSWorkspace.shared.runningApplications.map { RunningApp(bundleID: $0.bundleIdentifier, name: $0.localizedName) }
        let scanner = CleanupScanner(running: running, includePersonalFolders: includePersonalFolders)

        // Quick groups show up while the big ones are still being measured.
        await withTaskGroup(of: (CleanupGroup, [CleanupItem]).self) { tasks in
            for group in CleanupGroup.allCases {
                tasks.addTask(priority: .utility) {
                    await Task.detached(priority: .utility) { (group, scanner.scan(group)) }.value
                }
            }
            for await (group, found) in tasks {
                let known = Set(items.map(\.id))
                let visible = found.filter { !exclusions.contains($0.url) && !known.contains($0.id) }
                items += visible
                selected.formUnion(visible.filter(\.selectedByDefault).map(\.id))
                pending.remove(group)
            }
        }
        freeSpace = DiskSpace.available()
    }

    func keep(_ item: CleanupItem, exclusions: Exclusions) {
        exclusions.add(item.url)
        items.removeAll { $0.id == item.id }
        selected.remove(item.id)
    }
}
