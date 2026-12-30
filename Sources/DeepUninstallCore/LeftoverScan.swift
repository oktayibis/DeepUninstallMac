import Foundation

/// One pass over all search locations for a single app.
struct LeftoverScan {
    private let app: AppInfo
    private let installedApps: [AppInfo]
    private let locations: [SearchLocation]
    private let classifier: ItemClassifier
    private let appPath: String
    private let exactNames: Set<String>
    private let fm = FileManager.default
    private var found: [String: LeftoverItem] = [:]

    /// Settings of basic tools. An app that happens to be called "SSH" must never offer them.
    private static let protectedDotNames: Set<String> = [
        "ssh", "gnupg", "aws", "kube", "config", "local", "cache", "trash", "git", "npm", "bash", "zsh", "profile", "gem", "cargo",
    ]

    init(app: AppInfo, installedApps: [AppInfo], locations: [SearchLocation]) {
        self.app = app
        self.installedApps = installedApps
        self.locations = locations
        classifier = ItemClassifier(app: app, installedApps: installedApps)
        appPath = app.url.standardizedFileURL.path

        var names = classifier.identity.names
        if let last = app.bundleID?.split(separator: ".").last.map({ Matcher.normalize(String($0)) }),
           last.count >= 4, !AppIdentity.genericNames.contains(last) { names.insert(last) }
        exactNames = names.subtracting(Self.protectedDotNames).subtracting(classifier.others.names)
    }

    mutating func run() -> [LeftoverItem] {
        found[appPath] = LeftoverItem(
            url: app.url, category: .application, confidence: .high, matchKind: .appBundle,
            requiresAdmin: Remover.requiresAdmin(app.url)
        )
        for location in locations {
            switch location.style {
            case .standard, .crashReports: scanLibrary(location)
            case .receipts: scanReceipts(location)
            case .exactNames, .dotfiles: scanExactNames(location)
            case .symlinks: scanSymlinks(location)
            case .caskroom: scanCaskroom(location)
            }
        }
        return Array(found.values)
    }

    private func entries(of url: URL) -> [URL] {
        (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])) ?? []
    }

    private mutating func add(_ url: URL, _ category: LeftoverCategory, _ match: Classification, admin: Bool? = nil, package: String? = nil) {
        let path = url.standardizedFileURL.path
        guard path != appPath, !path.hasPrefix(appPath + "/") else { return }
        if let existing = found[path], existing.confidence >= match.confidence { return }
        found[path] = LeftoverItem(
            url: url, category: match.kind == .sharedComponent ? .sharedComponents : category,
            confidence: match.confidence, matchKind: match.kind,
            requiresAdmin: admin ?? Remover.requiresAdmin(url), risk: match.risk, detail: match.detail, forgetPackageID: package
        )
    }

    // MARK: - Library folders

    private mutating func scanLibrary(_ location: SearchLocation) {
        for entry in entries(of: location.url) {
            let name = entry.lastPathComponent
            if name.hasPrefix(".") { continue }
            if let match = classifier.classify(name, crashReports: location.isCrashReports) {
                add(entry, location.category, match)
            } else if location.descendIntoVendorFolders, classifier.shouldDescend(into: name), entry.isDirectoryURL {
                scanVendorFolder(entry, location.category)
            }
            if location.category == .launchItems { scanJob(entry) }
        }
    }

    /// Application Support/Google/Chrome
    private mutating func scanVendorFolder(_ folder: URL, _ category: LeftoverCategory) {
        for child in entries(of: folder) where !child.lastPathComponent.hasPrefix(".") {
            if let match = classifier.classify(child.lastPathComponent, inVendorFolder: true) {
                add(child, category, match)
            } else if child.lastPathComponent == "Uninstall", child.isDirectoryURL {
                // Application Support/Adobe/Uninstall/PHSP_27_2_32.app
                for entry in entries(of: child) {
                    if let match = classifier.classify(entry.lastPathComponent, inVendorFolder: true) { add(entry, category, match) }
                }
            }
        }
    }

    /// A launchd job that starts a program inside the app is useless without it, whatever it is called.
    private mutating func scanJob(_ plist: URL) {
        guard plist.pathExtension == "plist", let job = LaunchJob(plist: plist), let program = job.program else { return }
        if isInsideApp(program) {
            add(plist, .launchItems, Classification(confidence: .high, kind: .reference))
            return
        }
        // The other way round: the tool started by one of the app's own jobs.
        guard let own = found[plist.standardizedFileURL.path] else { return }
        let tool = URL(fileURLWithPath: program).standardizedFileURL
        if tool.deletingLastPathComponent().lastPathComponent == "PrivilegedHelperTools", fm.fileExists(atPath: tool.path),
           !Matcher.isOwnedByOther(tool.lastPathComponent, others: classifier.others) {
            add(tool, .launchItems, Classification(confidence: own.confidence, kind: own.matchKind, risk: own.risk, detail: own.detail))
        }
    }

    private func isInsideApp(_ path: String) -> Bool {
        guard path.hasPrefix("/") else { return false }
        return URL(fileURLWithPath: path).standardizedFileURL.path.hasPrefix(appPath + "/")
    }

    // MARK: - Outside of Library

    private mutating func scanExactNames(_ location: SearchLocation) {
        for entry in entries(of: location.url) {
            var name = entry.lastPathComponent
            if location.style == .dotfiles || name.hasPrefix(".") {
                guard name.hasPrefix(".") else { continue }
                name.removeFirst()
            }
            guard exactNames.contains(Matcher.normalize(name)) else { continue }
            // ~/.docker or ~/.claude also hold settings of the command line tools with the same name.
            add(entry, location.category, Classification(confidence: .low, kind: .name, risk: .possibleUserData))
        }
    }

    private mutating func scanSymlinks(_ location: SearchLocation) {
        for entry in entries(of: location.url) where pointsIntoApp(entry) {
            add(entry, location.category, Classification(confidence: .high, kind: .wrapper))
        }
    }

    private func pointsIntoApp(_ url: URL) -> Bool {
        guard let target = try? fm.destinationOfSymbolicLink(atPath: url.path) else { return false }
        let absolute = target.hasPrefix("/") ? target : url.deletingLastPathComponent().appendingPathComponent(target).path
        return isInsideApp(absolute) || URL(fileURLWithPath: absolute).standardizedFileURL.path == appPath
    }

    private mutating func scanCaskroom(_ location: SearchLocation) {
        for cask in entries(of: location.url) where cask.isDirectoryURL {
            let links = entries(of: cask).filter { !$0.lastPathComponent.hasPrefix(".") }.flatMap(entries)
            guard links.contains(where: pointsIntoApp) else { continue }
            add(cask, .receipts, Classification(confidence: .high, kind: .receipt, detail: "Homebrew"))
        }
    }

    // MARK: - Installer packages

    private mutating func scanReceipts(_ location: SearchLocation) {
        let root = (0..<4).reduce(location.url) { url, _ in url.deletingLastPathComponent() }   // private/var/db/receipts
        let packages = PackageReceipt.load(from: location.url, root: root)
        let otherApps = installedApps.map(\.url.standardizedFileURL.path).filter { $0 != appPath }

        for package in packages {
            let installedApp = package.paths.contains(appPath)
            var match = classifier.classify(package.id)
            if installedApp { match = Classification(confidence: .high, kind: .receipt) }
            guard var match else { continue }
            match.detail = package.id
            // One package may install a whole suite.
            let isSuite = otherApps.contains(where: package.paths.contains)
            if isSuite { match.risk = .sharedComponent }
            add(package.plist, .receipts, match, admin: true, package: package.id)

            if installedApp { addPayload(of: package, others: packages, isSuite: isSuite) }
        }
    }

    /// Other files the package placed in folders we know, e.g. audio drivers or launch daemons.
    private mutating func addPayload(of package: PackageReceipt, others: [PackageReceipt], isSuite: Bool) {
        var known: [String: SearchLocation] = [:]
        for location in locations where location.style == .standard || location.style == .symlinks {
            known[location.url.standardizedFileURL.path] = location
        }
        for path in package.paths {
            // Direct children only: deeper paths may sit in folders shared by several products.
            guard let slash = path.lastIndex(of: "/"), let location = known[String(path[..<slash])], known[path] == nil else { continue }
            let url = URL(fileURLWithPath: path), name = url.lastPathComponent
            guard !name.hasPrefix("."), fm.fileExists(atPath: path), found[path] == nil,
                  !classifier.shouldDescend(into: name),
                  !Matcher.isOwnedByOther(name, others: classifier.others) else { continue }
            let shared = isSuite || others.contains { $0.id != package.id && $0.paths.contains(path) }
            add(url, location.category, Classification(
                // Frameworks and command line tools may be used by other software.
                confidence: location.category == .other ? .low : .medium,
                kind: .receipt, risk: shared ? .sharedComponent : .none, detail: package.id
            ))
        }
    }
}
