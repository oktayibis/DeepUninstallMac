import Foundation

/// An application bundle found on disk.
public struct AppInfo: Identifiable, Hashable, Sendable {
    public var id: String { url.path }
    public let url: URL
    /// File name without `.app` – what the user sees in Finder.
    public let name: String
    public let bundleID: String?
    public let bundleName: String?
    public let displayName: String?
    public let executableName: String?
    public let version: String?
    public let teamID: String?
    /// Bundle IDs of helpers embedded in the app (login items, XPC services, app extensions,
    /// SMJobBless helpers). Files belonging to them belong to this app too.
    public let relatedBundleIDs: [String]
    /// Shared containers the app is entitled to use (`Group Containers/<group>`).
    public let appGroups: [String]
    /// macOS itself removes system extensions, possibly only after a restart.
    public let hasSystemExtension: Bool
    /// Installer/uninstaller/helper apps that live next to a main app. Hidden from the list,
    /// but still known so they are never mistaken for foreign apps.
    public var isComponent: Bool

    public init(
        url: URL,
        name: String,
        bundleID: String?,
        bundleName: String? = nil,
        displayName: String? = nil,
        executableName: String? = nil,
        version: String? = nil,
        teamID: String? = nil,
        relatedBundleIDs: [String] = [],
        appGroups: [String] = [],
        hasSystemExtension: Bool = false,
        isComponent: Bool = false
    ) {
        self.url = url
        self.name = name
        self.bundleID = bundleID
        self.bundleName = bundleName
        self.displayName = displayName
        self.executableName = executableName
        self.version = version
        self.teamID = teamID
        self.relatedBundleIDs = relatedBundleIDs
        self.appGroups = appGroups
        self.hasSystemExtension = hasSystemExtension
        self.isComponent = isComponent
    }
}

/// Where a leftover lives. Order of cases = display order.
public enum LeftoverCategory: String, CaseIterable, Sendable, Comparable {
    case application
    case applicationSupport
    case caches
    case preferences
    case containers
    case savedState
    case webData
    case logs
    case launchItems
    case extensions
    case receipts
    case sharedComponents
    case userData
    case other

    public static func < (lhs: Self, rhs: Self) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }
}

public enum Confidence: Int, Comparable, Sendable {
    case low = 0, medium, high
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Why a file was considered to belong to an app.
public enum MatchKind: String, Sendable {
    case appBundle          // the .app itself
    case installRoot        // /Applications/<Vendor Product>/ wrapping the .app
    case wrapper            // symlink / alias folders pointing into the install
    case bundleID           // exact bundle identifier
    case bundleIDPrefix     // com.foo.Bar.helper, ByHost plists …
    case relatedBundleID    // helper embedded in the app (login item, XPC, extension)
    case teamGroup          // TEAMID.com.foo group container
    case name               // folder named like the app
    case olderVersion       // same product, other (no longer installed) version
    case vendor             // vendor knowledge base (product alias / installer code)
    case reference          // a launchd job that runs a file of the app
    case receipt            // installer package receipt
    case crashReport        // AppName-2026-…ips
    case partialName        // name contained in file name (weak)
    case sharedComponent    // shared by all products of the vendor
    case userContent        // lives in Documents/Movies/…
    case orphan             // reverse-DNS file with no installed owner
    case brokenInstall      // install folder without any app inside
    case danglingJob        // launchd job whose program no longer exists

    public var explanation: String {
        switch self {
        case .appBundle: "The application"
        case .installRoot: "Installation folder of the application"
        case .wrapper: "Shortcut folder pointing into the application"
        case .bundleID: "Matches the app's bundle identifier"
        case .bundleIDPrefix: "Starts with the app's bundle identifier"
        case .relatedBundleID: "Belongs to a helper embedded in the app"
        case .teamGroup: "Shared container of the app's developer account"
        case .name: "Named like the app"
        case .olderVersion: "Left over from an older version of this product"
        case .vendor: "Known component of this product"
        case .reference: "Starts a file that belongs to the app"
        case .receipt: "Installer receipt"
        case .crashReport: "Crash report of the app"
        case .partialName: "Name resembles the app (weak match)"
        case .sharedComponent: "Shared by all products of this developer"
        case .userContent: "Possibly your own files"
        case .orphan: "No installed app uses this identifier"
        case .brokenInstall: "Installation folder without an app inside"
        case .danglingJob: "Background job whose program no longer exists"
        }
    }
}

/// Extra warning attached to an item. Items with a risk are never pre-selected.
public enum Risk: Sendable {
    case none
    /// Still used by another installed app / version.
    case sharedComponent
    /// May contain the user's own projects or documents.
    case possibleUserData
}

/// A single file or folder proposed for removal.
public struct LeftoverItem: Identifiable, Hashable, Sendable {
    public var id: String { url.path }
    public let url: URL
    public let category: LeftoverCategory
    public let confidence: Confidence
    public let matchKind: MatchKind
    public var size: Int64
    public let requiresAdmin: Bool
    public let risk: Risk
    /// Extra context shown next to `matchKind.explanation`.
    public let detail: String?
    /// For installer receipts: removing the item runs `pkgutil --forget <id>`.
    public let forgetPackageID: String?

    public init(
        url: URL, category: LeftoverCategory, confidence: Confidence, matchKind: MatchKind,
        size: Int64 = 0, requiresAdmin: Bool = false, risk: Risk = .none,
        detail: String? = nil, forgetPackageID: String? = nil
    ) {
        self.url = url
        self.category = category
        self.confidence = confidence
        self.matchKind = matchKind
        self.size = size
        self.requiresAdmin = requiresAdmin
        self.risk = risk
        self.detail = detail
        self.forgetPackageID = forgetPackageID
    }

    /// Weak, shared or personal items are shown but not pre-selected.
    public var selectedByDefault: Bool { confidence >= .medium && risk == .none }

    public var reason: String {
        guard let detail, !detail.isEmpty else { return matchKind.explanation }
        return "\(matchKind.explanation) · \(detail)"
    }
}

/// Leftovers without an installed owner, grouped by identifier / folder.
public struct OrphanGroup: Identifiable, Hashable, Sendable {
    public var id: String { key }
    public let key: String
    public let title: String
    public var items: [LeftoverItem]
    /// Another installed app from the same vendor exists – these files may be shared.
    public let vendorHasInstalledApps: Bool
    public var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }

    public init(key: String, title: String? = nil, items: [LeftoverItem], vendorHasInstalledApps: Bool = false) {
        self.key = key
        self.title = title ?? key
        self.items = items
        self.vendorHasInstalledApps = vendorHasInstalledApps
    }
}

public enum RemovalMode: Sendable {
    case trash, permanent
}

public struct RemovalFailure: Hashable, Sendable {
    public let url: URL
    public let message: String
}

public struct TrashedItem: Hashable, Sendable {
    public let original: URL
    public let inTrash: URL
}

public struct RemovalResult: Identifiable, Sendable {
    public let id = UUID()
    public var removed: [URL] = []
    public var failures: [RemovalFailure] = []
    public var skippedAdmin: Int = 0
    public var freedBytes: Int64 = 0
    /// Part of `freedBytes` that was deleted for good although the rest went to the Trash.
    public var deletedBytes: Int64 = 0
    public var stoppedProcesses: Int = 0
    /// Filled by the UI after a verification scan.
    public var remaining: [LeftoverItem] = []
    /// Where items went in the Trash, so the removal can be undone.
    public var trashed: [TrashedItem] = []
    public var mode: RemovalMode
    public init(mode: RemovalMode) { self.mode = mode }
}
