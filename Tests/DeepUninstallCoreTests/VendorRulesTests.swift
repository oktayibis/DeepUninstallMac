import Foundation
import Testing
@testable import DeepUninstallCore

private func adobe(_ name: String, _ id: String, version: String? = nil) -> AppInfo {
    AppInfo(url: URL(fileURLWithPath: "/Applications/\(name)/\(name).app"), name: name,
            bundleID: id, version: version, teamID: "JQ525L2MZD")
}

private let ps2025 = adobe("Adobe Photoshop 2025", "com.adobe.Photoshop", version: "26.11.2")
private let ps2024 = adobe("Adobe Photoshop 2024", "com.adobe.Photoshop", version: "25.0.1")
private let illustrator = adobe("Adobe Illustrator 2025", "com.adobe.illustrator", version: "29.0")
private let lightroom = adobe("Adobe Lightroom", "com.adobe.lightroomCC", version: "8.0")

@Suite struct NameTokensTests {
    @Test func splitsWordsAndCamelCase() {
        #expect(NameTokens.split("lightroomCC") == ["lightroom", "cc"])
        #expect(NameTokens.split("Adobe Photoshop-2025") == ["adobe", "photoshop", "2025"])
    }

    @Test func keyDropsVendorEditionAndYear() {
        #expect(NameTokens.key("Adobe Photoshop 2025", vendor: "adobe") == NameKey(core: "photoshop", year: "2025"))
        #expect(NameTokens.key("Lightroom CC", vendor: "adobe") == NameKey(core: "lightroom", year: nil))
        #expect(NameTokens.key("Spotify", vendor: "spotify")?.core == "spotify")   // must not become empty
        #expect(NameTokens.key("CC 2025", vendor: nil) == nil)
    }

    @Test func versionsCompareMajorMinor() {
        #expect(NameTokens.versionsMatch([26, 11, 2], [26, 11]))
        #expect(!NameTokens.versionsMatch([26, 10], [26, 11]))
        #expect(!NameTokens.versionsMatch([], [26]))
    }

    @Test func glob() {
        #expect(Glob.matches("com.adobe.acc*", "com.adobe.AccMac"))
        #expect(Glob.matches("*.com.adobe.NGL", "ABC.com.adobe.ngl"))
        #expect(!Glob.matches("CEP", "CEPX"))
    }
}

@Suite struct ItemClassifierTests {
    @Test func productAliasOnlyInsideVendorFolder() {
        let c = ItemClassifier(app: ps2025, installedApps: [ps2025])
        #expect(c.classify("PS", inVendorFolder: true)?.kind == .vendor)
        #expect(c.classify("PS") == nil)
    }

    @Test func sharedComponentsAreNeverPreselected() {
        let c = ItemClassifier(app: ps2025, installedApps: [ps2025, illustrator])
        let r = c.classify("CEP", inVendorFolder: true)
        #expect(r?.kind == .sharedComponent)
        #expect(r?.risk == .sharedComponent)
        #expect(c.classify("CEP") == nil)   // unrelated folder that happens to have this name

        let last = ItemClassifier(app: ps2025, installedApps: [ps2025]).classify("CEP", inVendorFolder: true)
        #expect(last?.risk == Risk.none)
        #expect(last?.confidence == .low)
    }

    @Test func installerCodes() {
        let c = ItemClassifier(app: ps2025, installedApps: [ps2025, ps2024])
        #expect(c.classify("PHSP_26_11_2.app", inVendorFolder: true)?.kind == .vendor)
        #expect(c.classify("PHSP_25_0.app", inVendorFolder: true) == nil)              // 2024 is installed
        #expect(c.classify("PHSP_24_1.app", inVendorFolder: true)?.kind == .olderVersion)
        #expect(c.classify("ILST_29_0.app", inVendorFolder: true) == nil)
    }

    @Test func otherVersionKeepsSharedSettings() {
        let both = ItemClassifier(app: ps2025, installedApps: [ps2025, ps2024])
        #expect(both.classify("com.adobe.Photoshop.plist")?.risk == .sharedComponent)
        #expect(both.classify("Adobe Photoshop 2025", inVendorFolder: true)?.risk == Risk.none)
        #expect(both.classify("Adobe Photoshop 2024", inVendorFolder: true) == nil)

        let only = ItemClassifier(app: ps2025, installedApps: [ps2025])
        #expect(only.classify("com.adobe.Photoshop.plist")?.risk == Risk.none)
        #expect(only.classify("Adobe Photoshop 2024", inVendorFolder: true)?.kind == .olderVersion)
    }

    @Test func productsDoNotStealFromEachOther() {
        // Adobe/Lightroom holds the data of Lightroom Classic.
        let c = ItemClassifier(app: lightroom, installedApps: [lightroom])
        #expect(c.classify("Lightroom CC", inVendorFolder: true)?.kind == .vendor)
        #expect(c.classify("Lightroom", inVendorFolder: true) == nil)
        #expect(c.classify("Lightroom Classic", inVendorFolder: true) == nil)
    }

    @Test func wholeVendorFolderIsNotPreselectedWhileOthersUseIt() throws {
        let google = AppInfo(url: URL(fileURLWithPath: "/Applications/Google.app"), name: "Google", bundleID: "com.google.GoogleApp")
        let s = try Sandbox()
        try s.make("Library/Application Support/Google/Chrome", dir: true)
        let items = LeftoverFinder.find(for: google, installedApps: [google, chrome], locations: s.locations, computeSizes: false)
        #expect(items.first { $0.url.lastPathComponent == "Google" }?.selectedByDefault == false)
    }

    @Test func finderUsesVendorRules() throws {
        let s = try Sandbox()
        try s.make("Library/Application Support/Adobe/CEP", dir: true)
        try s.make("Library/Application Support/Adobe/Adobe Photoshop 2025", dir: true)
        try s.make("Library/Application Support/Adobe/Uninstall/PHSP_26_11_2.app", in: s.system, dir: true)
        let items = LeftoverFinder.find(for: ps2025, installedApps: [ps2025, illustrator], locations: s.locations, computeSizes: false)
        func item(_ name: String) -> LeftoverItem? { items.first { $0.url.lastPathComponent == name } }

        #expect(item("CEP")?.category == .sharedComponents)
        #expect(item("CEP")?.selectedByDefault == false)
        #expect(item("Adobe Photoshop 2025")?.selectedByDefault == true)
        #expect(item("PHSP_26_11_2.app")?.selectedByDefault == true)
        #expect(item("Adobe") == nil)
    }
}
