import Foundation

/// Order of cases = display order.
public enum CleanupGroup: String, CaseIterable, Sendable, Comparable {
    case appCaches, logs, xcode, simulators, developer, installers, backups, largeFiles, trash

    public static func < (lhs: Self, rhs: Self) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }
}

/// Why an item is not selected automatically.
public enum CleanupNote: Sendable, Hashable {
    /// The app that owns the cache is running.
    case inUse
    /// JetBrains IDEs and Android Studio keep the history of your edits in their cache folder.
    case localHistory
    /// Can't be recreated or takes long to get back.
    case review
}

public struct CleanupItem: Identifiable, Hashable, Sendable {
    public enum Action: Hashable, Sendable {
        case remove
        /// Simulators are deleted with `simctl`, which also updates its device list.
        case deleteSimulator(udid: String)
        /// Already in the Trash, so it can only be deleted for good.
        case deleteFromTrash
    }

    public var id: String { url.path }
    public let url: URL
    public let group: CleanupGroup
    public let title: String
    public let detail: String?
    public let note: CleanupNote?
    public let action: Action
    public var size: Int64

    public init(
        url: URL, group: CleanupGroup, title: String? = nil, detail: String? = nil,
        note: CleanupNote? = nil, action: Action = .remove, size: Int64 = 0
    ) {
        self.url = url
        self.group = group
        self.title = title ?? url.lastPathComponent
        self.detail = detail
        self.note = note
        self.action = action
        self.size = size
    }

    public var selectedByDefault: Bool { note == nil }
}

public struct RunningApp: Sendable {
    public let bundleID: String?
    public let name: String?
    public init(bundleID: String?, name: String?) {
        self.bundleID = bundleID
        self.name = name
    }
}

/// Finds files that can be removed to free space. Works with a fixed list of known places;
/// nothing is guessed from file names.
public struct CleanupScanner: Sendable {
    let home: URL
    /// Without Full Disk Access, macOS would ask for each personal folder separately.
    let includePersonalFolders: Bool
    private let runningIDs: Set<String>
    private let runningNames: Set<String>

    public init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser, running: [RunningApp] = [], includePersonalFolders: Bool
    ) {
        self.home = home
        self.includePersonalFolders = includePersonalFolders
        runningIDs = Set(running.compactMap { $0.bundleID?.lowercased() })
        runningNames = Set(running.compactMap { $0.name.map(Matcher.normalize) }.filter { $0.count >= 3 })
    }

    public func scan(_ group: CleanupGroup, minimumSize: Int64 = 1_000_000) -> [CleanupItem] {
        let candidates = switch group {
        case .appCaches: appCaches() + electronCaches()
        case .logs: logs()
        case .xcode: xcode()
        case .simulators: simulators()
        case .developer: developerCaches()
        case .installers: includePersonalFolders ? installers() : []
        case .backups: backups()
        case .largeFiles: includePersonalFolders ? largeFiles() : []
        case .trash: trash()
        }
        return Parallel.map(candidates) { item in
            var copy = item
            if copy.size == 0 { copy.size = FileSize.of(item.url) }
            return copy
        }
        .filter { $0.size >= (group == .trash ? 1 : minimumSize) }
        .sorted { $0.size > $1.size }
    }

    // MARK: - Helpers

    private func path(_ relative: String) -> URL { home.appendingPathComponent(relative) }

    private func children(_ url: URL, hidden: Bool = false) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])) ?? [])
            .filter { hidden || !$0.lastPathComponent.hasPrefix(".") }
            .filter { (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true }
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    private func isRunning(_ folder: String) -> Bool {
        let lower = folder.lowercased()
        return runningIDs.contains { lower == $0 || lower.hasPrefix($0 + ".") } || runningNames.contains(Matcher.normalize(folder))
    }

    // MARK: - Caches & logs

    /// Folders in ~/Library/Caches that hold caches of several products.
    private static let vendorCaches: Set<String> = ["Google", "JetBrains", "Mozilla", "Microsoft", "Adobe", "BraveSoftware"]
    /// Shown in the developer group with a proper name.
    private static let developerCacheNames: Set<String> = [
        "Homebrew", "CocoaPods", "pip", "Yarn", "go-build", "org.swift.swiftpm", "ms-playwright", "node-gyp", "typescript", "pnpm",
        "com.apple.dt.Xcode",
    ]

    private func appCaches() -> [CleanupItem] {
        children(path("Library/Caches")).flatMap { entry -> [CleanupItem] in
            let name = entry.lastPathComponent
            // macOS looks after its own caches; some of them are in constant use.
            if name.lowercased().hasPrefix("com.apple.") || Self.developerCacheNames.contains(name) { return [] }
            guard entry.isDirectoryURL else { return [] }
            if Self.vendorCaches.contains(name) {
                return children(entry).filter(\.isDirectoryURL).map { cacheItem($0, title: "\(name) \($0.lastPathComponent)", owner: [name, $0.lastPathComponent]) }
            }
            return [cacheItem(entry, title: name, owner: [name])]
        }
    }

    private func cacheItem(_ url: URL, title: String, owner: [String]) -> CleanupItem {
        var note: CleanupNote?
        if holdsLocalHistory(url) {
            note = .localHistory
        } else if owner.contains(where: isRunning) || isRunning(owner.joined()) {
            note = .inUse
        }
        return CleanupItem(url: url, group: .appCaches, title: title, note: note)
    }

    private func holdsLocalHistory(_ url: URL) -> Bool {
        exists(url.appendingPathComponent("LocalHistory"))
            || children(url).contains { exists($0.appendingPathComponent("LocalHistory")) }
    }

    /// Chromium based apps (Slack, VS Code, Discord …) keep caches next to their data.
    private func electronCaches() -> [CleanupItem] {
        let names = ["Cache", "Code Cache", "GPUCache", "CachedData", "CachedExtensionVSIXs"]
        return children(path("Library/Application Support")).flatMap { app -> [CleanupItem] in
            // "Cache" may mean anything elsewhere. These files prove that it is a Chromium profile.
            guard ["Local Storage", "Network Persistent State", "Cookies"].contains(where: { exists(app.appendingPathComponent($0)) }) else { return [] }
            let locked = (try? FileManager.default.destinationOfSymbolicLink(atPath: app.appendingPathComponent("SingletonLock").path)) != nil
            let busy = locked || isRunning(app.lastPathComponent)
            return names.map(app.appendingPathComponent).filter(exists).map {
                CleanupItem(url: $0, group: .appCaches, title: "\(app.lastPathComponent) – \($0.lastPathComponent)", note: busy ? .inUse : nil)
            }
        }
    }

    private func logs() -> [CleanupItem] {
        children(path("Library/Logs")).filter { $0.lastPathComponent != "DeepUninstall" }
            .map { CleanupItem(url: $0, group: .logs, note: isRunning($0.lastPathComponent) ? .inUse : nil) }
    }

    // MARK: - Xcode

    private func xcode() -> [CleanupItem] {
        let root = path("Library/Developer/Xcode")
        let busy: CleanupNote? = runningIDs.contains("com.apple.dt.xcode") ? .inUse : nil
        var items = children(root.appendingPathComponent("DerivedData")).map {
            CleanupItem(url: $0, group: .xcode, title: Self.projectName($0.lastPathComponent), detail: "DerivedData", note: busy)
        }
        items.append(CleanupItem(url: path("Library/Caches/com.apple.dt.Xcode"), group: .xcode, title: "Xcode", detail: "Caches", note: busy))
        for platform in ["iOS", "watchOS", "tvOS", "visionOS"] {
            let versions = children(root.appendingPathComponent("\(platform) DeviceSupport")).filter(\.isDirectoryURL)
            let newest = Self.newestPerDevice(versions.map(\.lastPathComponent))
            items += versions.map {
                CleanupItem(
                    url: $0, group: .xcode, detail: "\(platform) DeviceSupport",
                    note: newest.contains($0.lastPathComponent) ? .review : busy
                )
            }
        }
        for day in children(root.appendingPathComponent("Archives")) {
            items += children(day).filter { $0.pathExtension == "xcarchive" }
                .map { CleanupItem(url: $0, group: .xcode, title: $0.deletingPathExtension().lastPathComponent, detail: "Archives", note: .review) }
        }
        return items.filter { exists($0.url) }
    }

    /// `MyApp-gkqwzfxlbvrmbhcqzxkrnbdjvyqa` → `MyApp`
    static func projectName(_ folder: String) -> String {
        guard let dash = folder.lastIndex(of: "-"), folder.distance(from: dash, to: folder.endIndex) == 29 else { return folder }
        return String(folder[..<dash])
    }

    /// Symbols of the newest system version of each device are still needed for debugging.
    /// Names look like `iPhone16,1 27.0.1 (24A446)` or, without a device, `16.4 (20E247)`.
    static func newestPerDevice(_ names: [String]) -> Set<String> {
        func parse(_ name: String) -> (device: String, version: String) {
            let parts = name.split(separator: " ", maxSplits: 1).map(String.init)
            if parts.count == 2, parts[0].contains(",") { return (parts[0], parts[1]) }
            return ("", name)
        }
        return Set(Dictionary(grouping: names) { parse($0).device }.values.compactMap { group in
            group.max { parse($0).version.compare(parse($1).version, options: .numeric) == .orderedAscending }
        })
    }

    private func simulators() -> [CleanupItem] {
        children(path("Library/Developer/CoreSimulator/Devices")).compactMap { folder in
            guard let info = NSDictionary(contentsOf: folder.appendingPathComponent("device.plist")),
                  let udid = info["UDID"] as? String, UUID(uuidString: udid) != nil else { return nil }
            let runtime = (info["runtime"] as? String ?? "").split(separator: ".").last.map(String.init) ?? ""
            // 1 = shut down
            let running = (info["state"] as? Int ?? 1) != 1
            return CleanupItem(
                url: folder, group: .simulators, title: info["name"] as? String ?? udid,
                detail: Self.runtimeName(runtime), note: running ? .inUse : .review, action: .deleteSimulator(udid: udid)
            )
        }
    }

    /// `iOS-27-0` → `iOS 27.0`
    static func runtimeName(_ s: String) -> String {
        let parts = s.split(separator: "-")
        guard let system = parts.first else { return s }
        return "\(system) \(parts.dropFirst().joined(separator: "."))"
    }

    // MARK: - Developer tools

    /// Download and build caches the tools fill again on their own.
    private static let developerCaches: [(String, String)] = [
        ("npm", ".npm/_cacache"), ("Yarn", "Library/Caches/Yarn"), ("Bun", ".bun/install/cache"),
        ("Homebrew", "Library/Caches/Homebrew"), ("CocoaPods", "Library/Caches/CocoaPods"),
        ("Swift Package Manager", "Library/Caches/org.swift.swiftpm"),
        ("Gradle", ".gradle/caches"), ("Gradle Wrapper", ".gradle/wrapper/dists"),
        ("pip", "Library/Caches/pip"), ("uv", ".cache/uv"), ("Go", "Library/Caches/go-build"),
        ("Cargo", ".cargo/registry/cache"), ("Cargo", ".cargo/registry/src"), ("Dart & Flutter", ".pub-cache/hosted"),
        ("node-gyp", "Library/Caches/node-gyp"), ("TypeScript", "Library/Caches/typescript"),
    ]
    /// Not needed by default either, but projects or tools may rely on them until they are installed again.
    private static let reviewCaches: [(String, String)] = [
        ("npx", ".npm/_npx"), ("pnpm", "Library/pnpm/store"), ("Maven", ".m2/repository"), ("NuGet", ".nuget/packages"),
        ("Playwright", "Library/Caches/ms-playwright"),
    ]

    private func developerCaches() -> [CleanupItem] {
        func items(_ list: [(String, String)], _ note: CleanupNote?) -> [CleanupItem] {
            list.map { CleanupItem(url: path($0.1), group: .developer, title: $0.0, note: note) }.filter { exists($0.url) }
        }
        return items(Self.developerCaches, nil) + items(Self.reviewCaches, .review)
    }

    // MARK: - Personal files, never selected automatically

    private func installers() -> [CleanupItem] {
        children(path("Downloads")).filter { ["dmg", "pkg", "mpkg", "xip", "iso"].contains($0.pathExtension.lowercased()) }
            .map { CleanupItem(url: $0, group: .installers, detail: Self.date(of: $0), note: .review) }
    }

    private func backups() -> [CleanupItem] {
        children(path("Library/Application Support/MobileSync/Backup")).filter(\.isDirectoryURL).map { folder in
            let info = NSDictionary(contentsOf: folder.appendingPathComponent("Info.plist"))
            let date = (info?["Last Backup Date"] as? Date).map { $0.formatted(date: .abbreviated, time: .omitted) }
            return CleanupItem(url: folder, group: .backups, title: info?["Device Name"] as? String, detail: date, note: .review)
        }
    }

    private func trash() -> [CleanupItem] {
        children(path(".Trash"), hidden: true).filter { $0.lastPathComponent != ".DS_Store" }
            .map { CleanupItem(url: $0, group: .trash, note: .review, action: .deleteFromTrash) }
    }

    static let largeFileLimit: Int64 = 500_000_000

    private func largeFiles() -> [CleanupItem] {
        let skippedFolders: Set<String> = ["node_modules", "Pods", "build", "target", "venv"]
        let packages: Set<String> = [
            "app", "photoslibrary", "musiclibrary", "tvlibrary", "imovielibrary", "fcpbundle", "logicx", "band", "xcarchive", "bundle", "framework",
        ]
        let roots = children(home).filter { $0.lastPathComponent != "Library" && $0.lastPathComponent != "Applications" }
        return Parallel.map(roots) { root -> [CleanupItem] in
            var found: [CleanupItem] = []
            FileTree.walk(root) { entry in
                if entry.isDirectory {
                    let ext = (entry.name as NSString).pathExtension.lowercased()
                    return entry.name.hasPrefix(".") || skippedFolders.contains(entry.name) || packages.contains(ext) ? .skipChildren : .next
                }
                if entry.isRegularFile, entry.allocatedSize >= Self.largeFileLimit {
                    found.append(CleanupItem(
                        url: URL(fileURLWithPath: entry.path), group: .largeFiles,
                        detail: entry.modified.formatted(date: .abbreviated, time: .omitted), note: .review, size: entry.allocatedSize
                    ))
                }
                return .next
            }
            return found
        }.flatMap { $0 }
    }

    private static func date(of url: URL) -> String? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.formatted(date: .abbreviated, time: .omitted)
    }
}

public enum Cleaner {
    /// Removes the items. Simulators and files from the Trash are always deleted for good.
    public static func clean(_ items: [CleanupItem], mode: RemovalMode, log: URL? = nil) async -> RemovalResult {
        await Task.detached(priority: .userInitiated) {
            func leftovers(_ list: [CleanupItem]) -> [LeftoverItem] {
                list.map { LeftoverItem(url: $0.url, category: .caches, confidence: .high, matchKind: .name, size: $0.size) }
            }
            var result = Remover.performRemoval(leftovers(items.filter { $0.action == .remove }), mode: mode, allowAdmin: false)
            if let log { RemovalLog.append(result, to: log) }

            var final = Remover.performRemoval(leftovers(items.filter { $0.action == .deleteFromTrash }), mode: .permanent, allowAdmin: false)
            for item in items {
                guard case .deleteSimulator(let udid) = item.action else { continue }
                let (status, _, error) = Remover.run("/usr/bin/xcrun", ["simctl", "delete", udid])
                if status == 0 {
                    final.removed.append(item.url)
                    final.freedBytes += item.size
                } else {
                    final.failures.append(.init(url: item.url, message: error.trimmingCharacters(in: .whitespacesAndNewlines)))
                }
            }
            if let log { RemovalLog.append(final, to: log) }

            result.removed += final.removed
            result.failures += final.failures
            result.freedBytes += final.freedBytes
            result.deletedBytes = final.freedBytes
            return result
        }.value
    }
}

public enum DiskSpace {
    /// Free space as Finder shows it, including what macOS can purge on demand.
    public static func available(at url: URL = FileManager.default.homeDirectoryForCurrentUser) -> Int64 {
        (try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? 0
    }

    public static func total(at url: URL = FileManager.default.homeDirectoryForCurrentUser) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.volumeTotalCapacityKey]).volumeTotalCapacity) ?? 0)
    }
}
