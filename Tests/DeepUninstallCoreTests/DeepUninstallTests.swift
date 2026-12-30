import Foundation
import Testing
@testable import DeepUninstallCore

private extension Sandbox {
    func writePlist(_ relative: String, _ dict: [String: Any], in base: URL? = nil) throws {
        let url = try make(relative, in: base)
        try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0).write(to: url)
    }

    /// `/Applications/<name>.app` inside the sandbox, optionally with helpers.
    func makeApp(_ name: String, id: String, helpers: [String: String] = [:], privileged: [String] = []) throws -> AppInfo {
        let base = "Applications/\(name).app/Contents"
        try writePlist("\(base)/Info.plist", [
            "CFBundleIdentifier": id, "CFBundleName": name,
            "SMPrivilegedExecutables": Dictionary(uniqueKeysWithValues: privileged.map { ($0, "") }),
        ], in: system)
        for (path, helperID) in helpers {
            try writePlist("\(base)/\(path)/Contents/Info.plist", ["CFBundleIdentifier": helperID], in: system)
        }
        return AppBundleReader.read(system.appendingPathComponent("Applications/\(name).app"))!
    }

    func makeReceipt(_ id: String, prefix: String, files: [String]) throws {
        let payload = root.appendingPathComponent("payload-\(id)")
        for file in files { try make(file, in: payload) }
        let receipts = "private/var/db/receipts"
        try writePlist("\(receipts)/\(id).plist", ["PackageIdentifier": id, "InstallPrefixPath": prefix], in: system)
        let bom = system.appendingPathComponent("\(receipts)/\(id).bom")
        #expect(Remover.run("/usr/bin/mkbom", [payload.path, bom.path]).0 == 0)
    }

    func find(_ app: AppInfo, others: [AppInfo] = []) -> [LeftoverItem] {
        LeftoverFinder.find(for: app, installedApps: [app] + others, locations: locations, computeSizes: false)
    }
}

private extension [LeftoverItem] {
    func named(_ name: String) -> LeftoverItem? { first { $0.url.lastPathComponent == name } }
}

@Suite struct EmbeddedHelperTests {
    @Test func readsHelpersButIgnoresCommonFrameworks() throws {
        let s = try Sandbox()
        let app = try s.makeApp("Foo", id: "com.foo.Foo", helpers: [
            "Library/LoginItems/Launcher.app": "com.foo.Launcher",
            "XPCServices/Work.xpc": "com.foo.Work",
            "XPCServices/Downloader.xpc": "org.sparkle-project.DownloaderService",
        ], privileged: ["com.foo.Tool"])
        #expect(app.relatedBundleIDs == ["com.foo.Launcher", "com.foo.Tool", "com.foo.Work"])
    }

    @Test func findsHelperFilesAndNeverSparkle() throws {
        let s = try Sandbox()
        let app = try s.makeApp("Foo", id: "com.foo.Foo", helpers: [
            "Library/LoginItems/Launcher.app": "com.foo.Launcher",
            "XPCServices/Downloader.xpc": "org.sparkle-project.DownloaderService",
        ], privileged: ["com.foo.Tool"])
        try s.make("Library/Preferences/com.foo.Launcher.plist")
        try s.make("Library/HTTPStorages/org.sparkle-project.DownloaderService", dir: true)
        try s.make("Library/PrivilegedHelperTools/com.foo.Tool", in: s.system)
        let items = s.find(app)
        #expect(items.named("com.foo.Launcher.plist")?.selectedByDefault == true)
        #expect(items.named("com.foo.Tool")?.selectedByDefault == true)
        #expect(items.named("org.sparkle-project.DownloaderService") == nil)
    }

    @Test func helperUsedByAnotherAppIsNotPreselected() throws {
        let s = try Sandbox()
        let helper = ["Library/LoginItems/Sync.app": "com.foo.Sync"]
        let one = try s.makeApp("Foo One", id: "com.foo.One", helpers: helper)
        let two = try s.makeApp("Foo Two", id: "com.foo.Two", helpers: helper)
        try s.make("Library/Preferences/com.foo.Sync.plist")
        #expect(s.find(one, others: [two]).named("com.foo.Sync.plist")?.risk == .sharedComponent)
        #expect(s.find(one).named("com.foo.Sync.plist")?.selectedByDefault == true)
    }

    @Test func appGroups() {
        func app(_ name: String, groups: [String]) -> AppInfo {
            AppInfo(url: URL(fileURLWithPath: "/Applications/\(name).app"), name: name, bundleID: "com.foo.\(name)", appGroups: groups)
        }
        let one = app("One", groups: ["group.shared", "X1.only"]), two = app("Two", groups: ["group.shared"])
        let both = ItemClassifier(app: one, installedApps: [one, two])
        #expect(both.classify("group.shared")?.risk == .sharedComponent)
        #expect(both.classify("X1.only")?.risk == Risk.none)
        #expect(ItemClassifier(app: two, installedApps: [one, two]).classify("X1.only") == nil)
    }
}

/// Mistakes other cleaners made. Each of these cost real users their data.
@Suite struct KnownIncidentTests {
    @Test func appleBundleIDDoesNotTakeOtherAppleFiles() throws {
        let s = try Sandbox()
        let app = try s.makeApp("Pixelmator Pro", id: "com.apple.pixelmator")
        for name in ["com.apple.dock", "com.apple.finder", "com.apple.pixelmator"] { try s.make("Library/Preferences/\(name).plist") }
        try s.make("Library/Containers/com.apple.Notes", dir: true)
        let items = s.find(app)
        #expect(Set(items.map(\.url.lastPathComponent)) == ["Pixelmator Pro.app", "com.apple.pixelmator.plist"])
    }

    @Test func personalFoldersWithSimilarNamesAreIgnored() throws {
        let s = try Sandbox()
        try s.make("Documents/chrome (film simulation)", dir: true)
        try s.make("Pictures/Google Chrome", dir: true)
        #expect(s.find(chrome).count == 1)
    }

    @Test func dotfilesOfCommandLineToolsAreNeverPreselected() throws {
        let s = try Sandbox()
        let claude = AppInfo(url: URL(fileURLWithPath: "/Applications/Claude.app"), name: "Claude", bundleID: "com.anthropic.claudefordesktop")
        try s.make(".claude/projects/x/memory/MEMORY.md")
        let item = s.find(claude).named(".claude")
        #expect(item?.selectedByDefault == false)
        #expect(item?.risk == .possibleUserData)

        let ssh = AppInfo(url: URL(fileURLWithPath: "/Applications/SSH.app"), name: "SSH", bundleID: "com.foo.ssh")
        try s.make(".ssh/id_ed25519")
        #expect(s.find(ssh).named(".ssh") == nil)
    }

    @Test func savedPrintersAndFrameworksAreNotOrphans() throws {
        let s = try Sandbox()
        for name in ["org.cups.printers", "org.cups.PrintingPrefs", "org.sparkle-project.Sparkle"] { try s.make("Library/Preferences/\(name).plist") }
        #expect(OrphanFinder.find(installedApps: [], locations: s.locations, computeSizes: false).isEmpty)
    }

    @Test func jobsWithProgramArgumentsAreNotBroken() throws {
        let s = try Sandbox()
        let agents = "Library/LaunchAgents"
        try s.writePlist("\(agents)/com.gone.Working.plist", ["Label": "com.gone.Working", "ProgramArguments": ["/bin/sh", "-c", "true"]])
        try s.writePlist("\(agents)/environment.plist", ["Label": "my.env", "ProgramArguments": ["sh", "-c", "true"]])
        try s.writePlist("\(agents)/disk.plist", ["Label": "disk", "Program": "/Volumes/External/tool"])
        try s.writePlist("\(agents)/broken.plist", ["Label": "broken", "ProgramArguments": ["\(s.root.path)/gone/tool"]])
        let groups = OrphanFinder.find(installedApps: [], locations: s.locations, computeSizes: false)
        #expect(groups.map(\.key) == ["broken"])
        #expect(groups.first?.items.first?.matchKind == .danglingJob)
    }

    @Test func credentialsAndMailAreProtected() {
        let home = URL(fileURLWithPath: "/Users/test")
        for path in ["/Users/test/.ssh/id", "/Users/test/Library/Mail/V10", "/Users/other", "/opt/homebrew", "/usr/local/bin",
                     "/usr/bin/true", "/private/var/db/receipts/x.plist", "/Users/test/Library/Keychains", "/Users/Shared",
                     "/Users/test/Library/Caches/../../Documents", "/Users/test/.config"] {
            #expect(Remover.isProtected(URL(fileURLWithPath: path), home: home), "\(path)")
        }
        #expect(!Remover.isProtected(URL(fileURLWithPath: "/usr/local/bin/docker"), home: home))
    }

    @Test func symlinkedParentCannotLeadIntoProtectedFolder() throws {
        let s = try Sandbox()
        try s.make("Library/Mail/V10", dir: true)
        try FileManager.default.createSymbolicLink(at: s.home.appendingPathComponent("link"), withDestinationURL: s.home.appendingPathComponent("Library/Mail"))
        let resolvedHome = s.home.resolvingSymlinksInPath()
        #expect(Remover.isProtected(s.home.appendingPathComponent("link/V10"), home: resolvedHome))
    }
}

@Suite struct ReferenceTests {
    @Test func jobStartingTheAppIsFoundByProgram() throws {
        let s = try Sandbox()
        let app = try s.makeApp("Foo", id: "com.foo.Foo")
        let other = try s.makeApp("Bar", id: "com.bar.Bar")
        try s.writePlist("Library/LaunchDaemons/weird-name.plist", ["Label": "x", "ProgramArguments": ["\(app.url.path)/Contents/MacOS/daemon"]], in: s.system)
        try s.writePlist("Library/LaunchDaemons/bar.plist", ["Label": "y", "ProgramArguments": ["\(other.url.path)/Contents/MacOS/daemon"]], in: s.system)
        let items = s.find(app, others: [other])
        #expect(items.named("weird-name.plist")?.matchKind == .reference)
        #expect(items.named("bar.plist") == nil)
    }

    @Test func commandLineLinksAndHomebrew() throws {
        let s = try Sandbox()
        let app = try s.makeApp("Foo", id: "com.foo.Foo")
        let fm = FileManager.default
        try s.make("usr/local/bin/real-tool", in: s.system)
        try fm.createSymbolicLink(atPath: s.system.path + "/usr/local/bin/foo", withDestinationPath: app.url.path + "/Contents/Resources/foo")
        try fm.createSymbolicLink(atPath: s.system.path + "/usr/local/bin/other", withDestinationPath: "/bin/ls")
        try s.make("opt/homebrew/Caskroom/foo-app/1.0", in: s.system, dir: true)
        try fm.createSymbolicLink(atPath: s.system.path + "/opt/homebrew/Caskroom/foo-app/1.0/Foo.app", withDestinationPath: app.url.path)
        let items = s.find(app)
        #expect(items.named("foo")?.matchKind == .wrapper)
        #expect(items.named("foo-app")?.selectedByDefault == true)
        #expect(items.named("other") == nil && items.named("real-tool") == nil)
    }

    @Test func receiptIsFoundByInstalledFiles() throws {
        let s = try Sandbox()
        let app = try s.makeApp("Foo", id: "com.foo.Foo")
        let other = try s.makeApp("Bar", id: "com.bar.Bar")
        try s.make("Library/PreferencePanes/Strange.prefPane", in: s.system, dir: true)
        try s.makeReceipt("pkg.unrelated.name", prefix: "", files: ["Applications/Foo.app/Contents/x", "Library/PreferencePanes/Strange.prefPane/x"])
        try s.makeReceipt("org.else.pkg", prefix: "Applications", files: ["Bar.app/Contents/x"])

        let items = s.find(app, others: [other])
        let receipt = items.named("pkg.unrelated.name.plist")
        #expect(receipt?.forgetPackageID == "pkg.unrelated.name")
        #expect(receipt?.selectedByDefault == true)
        #expect(items.named("Strange.prefPane")?.selectedByDefault == true)
        #expect(items.named("org.else.pkg.plist") == nil)
        #expect(!items.contains { $0.url.pathExtension == "bom" })
    }

    @Test func suitePackageIsShared() throws {
        let s = try Sandbox()
        let app = try s.makeApp("Foo", id: "com.foo.Foo")
        let other = try s.makeApp("Bar", id: "com.bar.Bar")
        try s.makeReceipt("com.suite.pkg", prefix: "Applications", files: ["Foo.app/x", "Bar.app/x"])
        #expect(s.find(app, others: [other]).named("com.suite.pkg.plist")?.selectedByDefault == false)
    }
}

@Suite struct RemovalTests {
    @Test func remainingListsOnlyWhatShouldBeGone() throws {
        let s = try Sandbox()
        let app = try s.makeApp("Foo", id: "com.foo.Foo")
        let cache = try s.make("Library/Caches/com.foo.Foo", dir: true)
        try s.make("Library/Preferences/com.foo.Foo.plist")
        let offered = s.find(app)
        let requested = offered.filter { $0.url.pathExtension != "plist" }   // user keeps the settings
        try FileManager.default.removeItem(at: app.url)

        func remaining() -> [LeftoverItem] {
            LeftoverFinder.remaining(for: app, installedApps: [], offered: offered, requested: requested,
                                     result: RemovalResult(mode: .trash), locations: s.locations)
        }
        #expect(remaining().map(\.url.lastPathComponent) == ["com.foo.Foo"])
        try FileManager.default.removeItem(at: cache)
        #expect(remaining().isEmpty)
        try s.make("Library/Logs/com.foo.Foo", dir: true)   // written again by a helper
        #expect(remaining().map(\.url.lastPathComponent) == ["com.foo.Foo"])
    }

    @Test func restorePutsFilesBack() throws {
        let s = try Sandbox()
        let trashed = try s.make("trash/file")
        let original = s.home.appendingPathComponent("a/b/file")
        #expect(Remover.restore([TrashedItem(original: original, inTrash: trashed)]).isEmpty)
        #expect(FileManager.default.fileExists(atPath: original.path))
        #expect(Remover.restore([TrashedItem(original: original, inTrash: trashed)]).count == 1)
    }

    @Test func findsRunningProcessesByFolder() {
        let own = Bundle.main.executableURL!.deletingLastPathComponent()
        #expect(ProcessStopper.processes(under: [own]).contains(getpid()))
        #expect(ProcessStopper.processes(under: []).isEmpty)
    }

    @Test func writesLog() async throws {
        let s = try Sandbox()
        let file = try s.make("Library/Caches/com.foo.bar")
        let log = s.home.appendingPathComponent("log/removals.log")
        let item = LeftoverItem(url: file, category: .caches, confidence: .high, matchKind: .bundleID)
        _ = await Remover.remove([item], mode: .permanent, allowAdmin: false, log: log)
        _ = await Remover.remove([item], mode: .permanent, allowAdmin: false, log: log)
        #expect(try String(contentsOf: log, encoding: .utf8).split(separator: "\n").count == 2)
    }
}
