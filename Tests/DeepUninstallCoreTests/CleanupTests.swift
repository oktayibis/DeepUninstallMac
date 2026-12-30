import Foundation
import Testing
@testable import DeepUninstallCore

@Suite struct CleanupTests {
    private func scan(_ s: Sandbox, _ group: CleanupGroup, running: [RunningApp] = [], personal: Bool = true) -> [CleanupItem] {
        CleanupScanner(home: s.home, running: running, includePersonalFolders: personal).scan(group, minimumSize: 1)
    }

    @Test func appCaches() throws {
        let s = try Sandbox()
        try s.make("Library/Caches/com.spotify.client/x")
        try s.make("Library/Caches/com.apple.Safari/x")
        try s.make("Library/Caches/Homebrew/x")
        try s.make("Library/Caches/Google/Chrome/x")
        let items = scan(s, .appCaches, running: [RunningApp(bundleID: "com.google.Chrome", name: "Google Chrome")])
        #expect(Set(items.map(\.title)) == ["com.spotify.client", "Google Chrome"])
        #expect(items.first { $0.title == "com.spotify.client" }?.selectedByDefault == true)
        #expect(items.first { $0.title == "Google Chrome" }?.note == .inUse)
    }

    /// Android Studio and JetBrains IDEs keep the edit history of your code in "Caches".
    @Test func localHistoryIsNotPreselected() throws {
        let s = try Sandbox()
        try s.make("Library/Caches/JetBrains/WebStorm2026.3/LocalHistory/changes.storageData")
        try s.make("Library/Caches/Google/AndroidStudio2026.1/LocalHistory/changes.storageData")
        try s.make("Library/Caches/SomeVendor/IDE/LocalHistory/x")
        let items = scan(s, .appCaches)
        #expect(items.count == 3)
        #expect(items.allSatisfy { $0.note == .localHistory && !$0.selectedByDefault })
    }

    @Test func electronCachesNeedAChromiumProfile() throws {
        let s = try Sandbox()
        try s.make("Library/Application Support/Slack/Local Storage/x")
        try s.make("Library/Application Support/Slack/Cache/x")
        try s.make("Library/Application Support/Slack/IndexedDB/x")
        try s.make("Library/Application Support/MyNotes/Cache/precious")
        #expect(scan(s, .appCaches).map(\.title) == ["Slack – Cache"])
        #expect(scan(s, .appCaches, running: [RunningApp(bundleID: nil, name: "Slack")]).first?.note == .inUse)
    }

    @Test func xcodeKeepsNewestDeviceSupportAndArchives() throws {
        let s = try Sandbox()
        let root = "Library/Developer/Xcode"
        for name in ["iPhone16,1 27.0 (24A435)", "iPhone16,1 27.2.1 (24B156)", "iPhone18,3 26.6.2 (23G90)"] {
            try s.make("\(root)/iOS DeviceSupport/\(name)/x")
        }
        try s.make("\(root)/DerivedData/MyApp-abcdefghijklmnopqrstuvwxyzab/x")
        try s.make("\(root)/Archives/2026-01-01/MyApp.xcarchive/x")
        let items = scan(s, .xcode)
        #expect(Set(items.filter(\.selectedByDefault).map(\.title)) == ["iPhone16,1 27.0 (24A435)", "MyApp"])
        #expect(items.filter { $0.detail == "Archives" }.allSatisfy { $0.note == .review })
        #expect(scan(s, .xcode, running: [RunningApp(bundleID: "com.apple.dt.Xcode", name: "Xcode")]).allSatisfy { !$0.selectedByDefault })
    }

    @Test func newestVersionIsComparedNumerically() {
        #expect(CleanupScanner.newestPerDevice(["16.4 (20E247)", "9.3 (13E230)"]) == ["16.4 (20E247)"])
        #expect(CleanupScanner.newestPerDevice(["iPad1,1 26.10 (A)", "iPad1,1 26.9 (B)"]) == ["iPad1,1 26.10 (A)"])
        #expect(CleanupScanner.runtimeName("iOS-27-0") == "iOS 27.0")
    }

    @Test func personalItemsAreNeverPreselected() throws {
        let s = try Sandbox()
        try s.make("Downloads/Tool.dmg")
        try s.make(".Trash/old")
        try s.make("Library/Application Support/MobileSync/Backup/abc/x")
        try s.make(".npm/_cacache/x")
        try s.make(".m2/repository/x")
        for group in [CleanupGroup.installers, .trash, .backups] {
            let items = scan(s, group)
            #expect(items.count == 1 && !items[0].selectedByDefault, "\(group)")
        }
        #expect(scan(s, .installers, personal: false).isEmpty)
        #expect(scan(s, .developer).filter(\.selectedByDefault).map(\.title) == ["npm"])
    }

    @Test func cleaningRemovesOnlyTheGivenItems() async throws {
        let s = try Sandbox()
        try s.make("Library/Caches/com.a.one/x")
        try s.make("Library/Caches/com.a.two/x")
        let items = scan(s, .appCaches).filter { $0.title == "com.a.one" }
        let result = await Cleaner.clean(items, mode: .permanent)
        #expect(result.removed.count == 1 && result.failures.isEmpty)
        #expect(scan(s, .appCaches).map(\.title) == ["com.a.two"])
    }

    @Test func sizeMatchesDiskUsageAndIgnoresLinks() throws {
        let s = try Sandbox()
        let file = try s.make("dir/a")
        try Data(count: 1_000_000).write(to: file)
        try FileManager.default.createSymbolicLink(at: s.home.appendingPathComponent("dir/link"), withDestinationURL: URL(fileURLWithPath: "/Applications"))
        let size = FileSize.of(s.home.appendingPathComponent("dir"))
        #expect(size >= 1_000_000 && size < 1_100_000)
    }
}
