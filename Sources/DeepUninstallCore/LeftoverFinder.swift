import Foundation

public enum LeftoverFinder {
    /// Finds the app bundle plus all leftovers belonging to `app`.
    public static func find(
        for app: AppInfo,
        installedApps: [AppInfo],
        locations: [SearchLocation] = SearchLocations.standard(),
        computeSizes: Bool = true
    ) -> [LeftoverItem] {
        var scan = LeftoverScan(app: app, installedApps: installedApps, locations: locations)
        var items = removeNested(scan.run())
        if computeSizes {
            items = Parallel.map(items) { item in
                var copy = item
                copy.size = FileSize.of(item.url)
                return copy
            }
        }
        return items.sorted {
            $0.category != $1.category ? $0.category < $1.category : $0.url.path < $1.url.path
        }
    }

    /// Scans again after an uninstall. Returns what is still (or again) there, without the items the
    /// user was shown and chose to keep and without the ones already reported as failed.
    public static func remaining(
        for app: AppInfo, installedApps: [AppInfo], offered: [LeftoverItem], requested: [LeftoverItem],
        result: RemovalResult, locations: [SearchLocation] = SearchLocations.standard()
    ) -> [LeftoverItem] {
        let requestedPaths = Set(requested.map(\.url.path))
        var ignored = Set(offered.map(\.url.path)).subtracting(requestedPaths)
        ignored.formUnion(result.failures.map(\.url.path))
        return find(for: app, installedApps: installedApps, locations: locations).filter { item in
            !ignored.contains(item.url.path)
                && (requestedPaths.contains(item.url.path) || item.selectedByDefault)
                && (try? item.url.checkResourceIsReachable()) == true
        }
    }

    /// Drops items that live inside another selected item.
    static func removeNested(_ items: [LeftoverItem]) -> [LeftoverItem] {
        var kept: [LeftoverItem] = []
        for item in items.sorted(by: { $0.url.path.count < $1.url.path.count }) {
            let path = item.url.standardizedFileURL.path
            if !kept.contains(where: { path.hasPrefix($0.url.standardizedFileURL.path + "/") }) {
                kept.append(item)
            }
        }
        return kept
    }
}

public enum OrphanFinder {
    /// Finds reverse-DNS leftovers (`com.vendor.app…`) whose app is no longer installed.
    /// - Parameter isRegisteredBundleID: Launch Services lookup, injectable for tests.
    public static func find(
        installedApps: [AppInfo],
        locations: [SearchLocation] = SearchLocations.standard(),
        isRegisteredBundleID: @Sendable (String) -> Bool = { _ in false },
        computeSizes: Bool = true
    ) -> [OrphanGroup] {
        let bundleIDs = installedApps.compactMap { $0.bundleID?.lowercased() }
        let vendors = Set(bundleIDs.compactMap(vendorPrefix))
        // Helpers and shared containers of installed apps are not orphans either.
        let installed = Set(bundleIDs)
            .union(installedApps.flatMap(\.relatedBundleIDs).map { $0.lowercased() })
            .union(installedApps.flatMap(\.appGroups).map { group in
                let lower = group.lowercased()
                return lower.hasPrefix("group.") ? String(lower.dropFirst("group.".count)) : lower
            })
        let fm = FileManager.default
        var groups: [String: [LeftoverItem]] = [:]
        var registeredCache: [String: Bool] = [:]

        for location in locations where location.style == .standard || location.style == .crashReports {
            guard let entries = try? fm.contentsOfDirectory(at: location.url, includingPropertiesForKeys: nil) else { continue }
            for entry in entries {
                if location.category == .launchItems, entry.pathExtension == "plist",
                   !entry.lastPathComponent.lowercased().hasPrefix("com.apple."),
                   let job = LaunchJob(plist: entry), job.isDangling() {
                    let key = job.label ?? entry.deletingPathExtension().lastPathComponent
                    groups[key.lowercased(), default: []].append(LeftoverItem(
                        url: entry, category: .launchItems, confidence: .medium, matchKind: .danglingJob,
                        requiresAdmin: Remover.requiresAdmin(entry), detail: job.program
                    ))
                    continue
                }
                guard let (key, originalKey) = orphanKey(for: entry.lastPathComponent) else { continue }
                let stem = Matcher.stem(entry.lastPathComponent.lowercased())

                let owned = installed.contains { bid in
                    bid == key || bid.hasPrefix(key + ".") || key.hasPrefix(bid + ".") || stem == bid || stem.hasPrefix(bid + ".")
                }
                if owned { continue }

                let registered = registeredCache[key] ?? isRegisteredBundleID(originalKey)
                registeredCache[key] = registered
                if registered { continue }

                // A job that starts an existing program is in use, whatever its name says.
                if location.category == .launchItems, entry.pathExtension == "plist",
                   let job = LaunchJob(plist: entry), !job.isDangling() { continue }

                let vendorShared = vendorPrefix(key).map(vendors.contains) ?? false
                groups[key, default: []].append(LeftoverItem(
                    url: entry, category: location.category,
                    confidence: vendorShared ? .low : .medium, matchKind: .orphan,
                    requiresAdmin: Remover.requiresAdmin(entry)
                ))
            }
        }

        var result = groups.map { key, items in
            OrphanGroup(
                key: key,
                items: LeftoverFinder.removeNested(items),
                vendorHasInstalledApps: vendorPrefix(key).map(vendors.contains) ?? false
            )
        }
        if computeSizes {
            result = Parallel.map(result) { group in
                var g = group
                g.items = g.items.map { var i = $0; i.size = FileSize.of(i.url); return i }
                return g
            }
        }
        return result.sorted { $0.totalSize > $1.totalSize }
    }

    static let tlds: Set<String> = [
        "com", "org", "net", "io", "app", "co", "me", "de", "dev", "info", "biz", "us", "uk", "fr", "nl",
        "ch", "se", "jp", "cn", "ru", "tr", "it", "es", "ca", "au", "at", "be", "pl", "cz", "eu", "tv", "ai",
    ]

    /// Belong to macOS (saved printers!), to command line tools or to frameworks used by many apps.
    static let sharedPrefixes = EmbeddedCode.genericPrefixes.filter { !EmbeddedCode.vendorUpdaters.contains($0) } + [
        "org.cups.", "org.swift.", "org.llvm.", "org.webkit.", "com.segment.", "com.firebase.", "com.onevcat.",
        "com.plausiblelabs.", "com.breakpad.", "com.android.", "app.deepuninstall.",
    ]

    /// `com.Foo.Bar.helper.plist` → (`com.foo.bar`, `com.Foo.Bar`)
    static func orphanKey(for filename: String) -> (String, String)? {
        var s = Matcher.stem(filename)
        if s.lowercased().hasPrefix("group.") { s.removeFirst("group.".count) }
        let comps = s.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard comps.count >= 3, comps.allSatisfy({ !$0.isEmpty }) else { return nil }
        guard tlds.contains(comps[0].lowercased()) else { return nil }   // skips TEAMID.xxx and random files
        let original = comps.prefix(3).joined(separator: ".")
        let key = original.lowercased()
        if sharedPrefixes.contains(where: { key.hasPrefix($0) }) { return nil }
        return (key, original)
    }

    static func vendorPrefix(_ bundleID: String) -> String? {
        let comps = bundleID.split(separator: ".")
        guard comps.count >= 2 else { return nil }
        return comps.prefix(2).joined(separator: ".")
    }
}
