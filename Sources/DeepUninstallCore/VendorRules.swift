import Foundation

/// A product of a vendor (e.g. Photoshop) with the names its leftovers use.
public struct ProductRule: Sendable {
    public let bundlePrefixes: [String]   // lowercased, e.g. "com.adobe.photoshop"
    public let aliases: [String]          // folder / file names, e.g. "PS"
    public let codes: [String]            // installer codes, e.g. "PHSP" (PHSP_27_2_32.app)

    public init(bundlePrefixes: [String], aliases: [String] = [], codes: [String] = []) {
        self.bundlePrefixes = bundlePrefixes.map { $0.lowercased() }
        self.aliases = aliases
        self.codes = codes.map { $0.lowercased() }
    }
}

public struct UninstallerRule: Sendable {
    /// Absolute path of the vendor's own uninstaller (an `.app`).
    public let path: String
    public init(path: String) { self.path = path }
}

/// Knowledge about one software vendor. Built-in rules cover the vendors whose software
/// is known to leave the most behind; other vendors are derived from the bundle ID.
public struct VendorRule: Identifiable, Sendable {
    public let id: String
    public let name: String
    /// Lowercased bundle ID prefixes, e.g. "com.adobe."
    public let bundlePrefixes: [String]
    public let teamIDs: [String]
    /// Vendor-level folders in Library, /Users/Shared, /Applications, … (`*` wildcards allowed).
    public let folderNames: [String]
    public let products: [ProductRule]
    /// Items shared by every product of the vendor (updaters, licensing, sync services …).
    public let sharedPatterns: [String]
    public let uninstallers: [UninstallerRule]
    public let isBuiltIn: Bool

    public init(
        id: String, name: String, bundlePrefixes: [String], teamIDs: [String] = [],
        folderNames: [String] = [], products: [ProductRule] = [], sharedPatterns: [String] = [],
        uninstallers: [UninstallerRule] = [], isBuiltIn: Bool = true
    ) {
        self.id = id
        self.name = name
        self.bundlePrefixes = bundlePrefixes.map { $0.lowercased() }
        self.teamIDs = teamIDs.map { $0.lowercased() }
        self.folderNames = folderNames
        self.products = products
        self.sharedPatterns = sharedPatterns
        self.uninstallers = uninstallers
        self.isBuiltIn = isBuiltIn
    }

    public func owns(bundleID: String?) -> Bool {
        guard let b = bundleID?.lowercased() else { return false }
        return bundlePrefixes.contains { b.hasPrefix($0) }
    }

    public func product(forBundleID bundleID: String?) -> ProductRule? {
        guard let b = bundleID?.lowercased() else { return nil }
        return products.first { $0.bundlePrefixes.contains { b == $0 || b.hasPrefix($0 + ".") } }
    }

    public func isShared(_ name: String) -> Bool {
        Glob.matchesAny(sharedPatterns, name) || Glob.matchesAny(sharedPatterns, Matcher.stem(name))
    }

    public func isVendorFolder(_ name: String) -> Bool {
        Glob.matchesAny(folderNames, name)
    }
}

public enum VendorRules {
    public static func rule(forBundleID bundleID: String?, in rules: [VendorRule] = builtIn) -> VendorRule? {
        rules.first { $0.owns(bundleID: bundleID) }
    }

    /// Vendor derived from a bundle ID for software without a built-in rule: com.foo.bar → "foo".
    public static func derived(from app: AppInfo) -> VendorRule? {
        guard let bundleID = app.bundleID else { return nil }
        let parts = bundleID.split(separator: ".").map(String.init)
        guard parts.count >= 3, OrphanFinder.tlds.contains(parts[0].lowercased()) else { return nil }
        let vendor = parts[1]
        guard vendor.count >= 3, vendor.lowercased() != "apple" else { return nil }
        return VendorRule(
            id: "derived.\(vendor.lowercased())",
            name: vendor.prefix(1).uppercased() + vendor.dropFirst(),
            bundlePrefixes: ["\(parts[0]).\(vendor)."],
            teamIDs: app.teamID.map { [$0] } ?? [],
            folderNames: [vendor],
            isBuiltIn: false
        )
    }

    public static let builtIn: [VendorRule] = [
        VendorRule(
            id: "adobe", name: "Adobe",
            bundlePrefixes: ["com.adobe."],
            teamIDs: ["JQ525L2MZD"],
            folderNames: [
                "Adobe", "Adobe *", "AdobeVulcan", "AdobeGCInfo", "Adobe-Hub-App", "Adobe Camera Raw*",
                "regid.1986-12.com.adobe",
            ],
            products: [
                ProductRule(bundlePrefixes: ["com.adobe.photoshop"], aliases: ["PS", "Photoshop"], codes: ["PHSP"]),
                ProductRule(bundlePrefixes: ["com.adobe.lightroomcc"], aliases: ["Lightroom CC", "Lightroom AMT"], codes: ["LRCC"]),
                ProductRule(bundlePrefixes: ["com.adobe.lightroomclassiccc7", "com.adobe.lightroomclassic"], aliases: ["Lightroom Classic", "Lightroom"], codes: ["LTRM"]),
                ProductRule(bundlePrefixes: ["com.adobe.illustrator"], aliases: ["Illustrator"], codes: ["ILST"]),
                ProductRule(bundlePrefixes: ["com.adobe.afterfx"], aliases: ["After Effects"], codes: ["AEFT"]),
                ProductRule(bundlePrefixes: ["com.adobe.premierepro"], aliases: ["Premiere Pro"], codes: ["PPRO"]),
                ProductRule(bundlePrefixes: ["com.adobe.indesign"], aliases: ["InDesign"], codes: ["IDSN"]),
                ProductRule(bundlePrefixes: ["com.adobe.acrobat"], aliases: ["Acrobat"], codes: ["APRO"]),
            ],
            sharedPatterns: [
                "com.adobe.acc*", "com.adobe.accmac*", "com.adobe.ccxprocess", "com.adobe.ccd*", "com.adobe.cc.*",
                "com.adobe.AdobeCRDaemon", "com.adobe.AdobeIPCBroker", "com.adobe.headlights*", "com.adobe.dunamis*",
                "com.adobe.crashreporter", "com.adobe.mediabrowser", "com.adobe.AdobeGenuineService", "com.adobe.ARMDC*",
                "Adobe Desktop Common", "CoreSync", "NGL", "OOBE", "CEP", "UXP", "ACPLocal*", "CAI", "PII", "RTTransfer",
                "Sonar", "UPI", "LogTransport2CC", "Creative Cloud Libraries", "ExtensibilityLibrary", "Linguistics",
                "PseudoFontsCache", "SLCache", "SLStore*", "Vulcan", "caps", "PCF", "HelpCfg", "ADCRefs",
                "Scripting Dictionaries CC", "Startup Scripts CC", "Color", "Color Profiles", "Fonts", "TypeSupport",
                "typequest", "CCX Welcome", "AdobeApplicationManager", "Adobe PCD", "Adobe PDF",
                "JQ525L2MZD.com.adobe.*", "*.com.adobe.NGL", "com.adobe.accmac.*", "Adobe-Hub-App",
            ],
            uninstallers: [
                UninstallerRule(path: "/Applications/Utilities/Adobe Creative Cloud/Utils/Creative Cloud Uninstaller.app"),
            ]
        ),
        VendorRule(
            id: "microsoft", name: "Microsoft",
            bundlePrefixes: ["com.microsoft."],
            teamIDs: ["UBF8T346G9"],
            folderNames: ["Microsoft", "Microsoft *", "UBF8T346G9.*"],
            sharedPatterns: [
                "com.microsoft.autoupdate*", "Microsoft AutoUpdate*", "com.microsoft.office*", "com.microsoft.Office*",
                "UBF8T346G9.*", "com.microsoft.OneDriveUpdater*", "com.microsoft.teams.TeamsUpdaterDaemon*",
                "com.microsoft.SyncServices", "Microsoft Update Assistant*", "com.microsoft.MAU*",
            ]
        ),
        VendorRule(
            id: "google", name: "Google",
            bundlePrefixes: ["com.google."],
            folderNames: ["Google", "GoogleSoftwareUpdate", "Google *"],
            sharedPatterns: ["com.google.keystone*", "GoogleSoftwareUpdate", "com.google.GoogleUpdater*", "com.google.Keystone*"]
        ),
        VendorRule(
            id: "jetbrains", name: "JetBrains",
            bundlePrefixes: ["com.jetbrains."],
            folderNames: ["JetBrains", "JetBrains *"],
            sharedPatterns: ["jetbrains-toolbox*", "JetBrains Toolbox*", "com.jetbrains.toolbox*"]
        ),
        VendorRule(
            id: "autodesk", name: "Autodesk",
            bundlePrefixes: ["com.autodesk."],
            folderNames: ["Autodesk", "Autodesk *", "AdskLicensing*", "Autodesk Desktop Platform*"],
            sharedPatterns: ["AdskLicensing*", "com.autodesk.AdSSO*", "com.autodesk.AdskLicensing*", "Autodesk Desktop Platform*"]
        ),
        VendorRule(
            id: "zoom", name: "Zoom",
            bundlePrefixes: ["us.zoom."],
            folderNames: ["zoom.us", "Zoom", "ZoomOpener*"],
            sharedPatterns: ["us.zoom.ZoomDaemon*", "ZoomAudioDevice*", "ZoomPhoneDevice*", "us.zoom.ZoomUpdater*"]
        ),
        VendorRule(
            id: "docker", name: "Docker",
            bundlePrefixes: ["com.docker."],
            folderNames: ["Docker", "Docker Desktop", "docker*"],
            sharedPatterns: ["com.docker.vmnetd*", "com.docker.socket*"]
        ),
        VendorRule(
            id: "valve", name: "Steam",
            bundlePrefixes: ["com.valvesoftware."],
            folderNames: ["Steam"],
            sharedPatterns: []
        ),
        VendorRule(
            id: "dropbox", name: "Dropbox",
            bundlePrefixes: ["com.getdropbox.", "com.dropbox."],
            folderNames: ["Dropbox", "Dropbox *", ".dropbox"],
            sharedPatterns: ["com.dropbox.DropboxMacUpdate*", "com.getdropbox.dropbox*", "DropboxMacUpdate*"]
        ),
        VendorRule(
            id: "slack", name: "Slack",
            bundlePrefixes: ["com.tinyspeck."],
            folderNames: ["Slack"]
        ),
        VendorRule(
            id: "mozilla", name: "Mozilla",
            bundlePrefixes: ["org.mozilla."],
            folderNames: ["Mozilla", "Firefox", "Thunderbird"]
        ),
        VendorRule(
            id: "epic", name: "Epic Games",
            bundlePrefixes: ["com.epicgames."],
            folderNames: ["Epic", "Epic Games", "EpicGamesLauncher", "Unreal Engine"]
        ),
        VendorRule(
            id: "unity", name: "Unity",
            bundlePrefixes: ["com.unity3d.", "com.unity."],
            folderNames: ["Unity", "Unity Hub", "unityhub", "Unity3D"]
        ),
        VendorRule(
            id: "vmware", name: "VMware",
            bundlePrefixes: ["com.vmware."],
            folderNames: ["VMware*", "VMware Fusion*"],
            sharedPatterns: ["com.vmware.vmnet*", "VMware*"]
        ),
        VendorRule(
            id: "parallels", name: "Parallels",
            bundlePrefixes: ["com.parallels."],
            folderNames: ["Parallels", "Parallels *"],
            sharedPatterns: ["com.parallels.desktop.launchdaemon*", "com.parallels.*"]
        ),
        VendorRule(
            id: "logitech", name: "Logitech",
            bundlePrefixes: ["com.logitech.", "com.logi."],
            folderNames: ["Logitech", "LogiOptions*", "Logi*", "logioptionsplus"],
            sharedPatterns: ["com.logitech.*", "com.logi.*"]
        ),
        VendorRule(
            id: "elgato", name: "Elgato",
            bundlePrefixes: ["com.elgato."],
            folderNames: ["Elgato", "Elgato *"]
        ),
    ]
}
