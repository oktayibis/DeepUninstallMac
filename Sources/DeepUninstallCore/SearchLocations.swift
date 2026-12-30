import Foundation

public struct SearchLocation: Sendable, Hashable {
    public let url: URL
    public let category: LeftoverCategory
    /// Look one level into vendor folders, e.g. `Application Support/Google/Chrome`.
    public let descendIntoVendorFolders: Bool
    /// Files are named `Executable-date.ips`.
    public var isCrashReports: Bool { style == .crashReports }
    public let style: Style

    public enum Style: Sendable {
        /// Entries are matched by bundle ID, team ID and name.
        case standard
        case crashReports
        /// Installer receipts, matched by the installed files as well.
        case receipts
        /// Places next to personal files or settings. Only exact names count, never pre-selected.
        case exactNames
        /// Like `exactNames`, but only hidden entries (`~/.foo`).
        case dotfiles
        /// Command line tools: only symlinks that point into the app.
        case symlinks
        /// Homebrew's record of an installed app: `Caskroom/<token>/<version>/Foo.app`.
        case caskroom
    }

    public init(url: URL, category: LeftoverCategory, descendIntoVendorFolders: Bool = false, style: Style = .standard) {
        self.url = url
        self.category = category
        self.descendIntoVendorFolders = descendIntoVendorFolders
        self.style = style
    }
}

public enum SearchLocations {
    /// All places where apps typically leave files.
    /// - Parameters:
    ///   - home: user home (injectable for tests)
    ///   - systemRoot: `/` in production (injectable for tests)
    ///   - darwinCacheRoot: `$TMPDIR/../C` – per-user Darwin cache dir
    public static func standard(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        systemRoot: URL = URL(fileURLWithPath: "/"),
        darwinCacheRoot: URL? = defaultDarwinCacheRoot
    ) -> [SearchLocation] {
        let user = home.appendingPathComponent("Library")
        let system = systemRoot.appendingPathComponent("Library")

        func u(_ p: String, _ c: LeftoverCategory, vendor: Bool = false, crash: Bool = false) -> SearchLocation {
            SearchLocation(url: user.appendingPathComponent(p), category: c, descendIntoVendorFolders: vendor, style: crash ? .crashReports : .standard)
        }
        func s(_ p: String, _ c: LeftoverCategory, vendor: Bool = false, crash: Bool = false) -> SearchLocation {
            SearchLocation(url: system.appendingPathComponent(p), category: c, descendIntoVendorFolders: vendor, style: crash ? .crashReports : .standard)
        }

        var list: [SearchLocation] = [
            // ~/Library
            u("Application Support", .applicationSupport, vendor: true),
            u("Caches", .caches, vendor: true),
            u("Preferences", .preferences),
            u("Preferences/ByHost", .preferences),
            u("Containers", .containers),
            u("Group Containers", .containers),
            u("Application Scripts", .containers),
            u("Saved Application State", .savedState),
            u("HTTPStorages", .webData),
            u("WebKit", .webData),
            u("Cookies", .webData),
            u("Logs", .logs, vendor: true),
            u("Logs/DiagnosticReports", .logs, crash: true),
            u("LaunchAgents", .launchItems),
            u("Internet Plug-Ins", .extensions),
            u("PlugIns", .extensions),
            u("PreferencePanes", .extensions),
            u("QuickLook", .extensions),
            u("Services", .extensions),
            u("Screen Savers", .extensions),
            u("Spotlight", .extensions),
            u("Frameworks", .other),
            // /Library
            s("Application Support", .applicationSupport, vendor: true),
            s("Caches", .caches, vendor: true),
            s("Preferences", .preferences),
            s("Logs", .logs, vendor: true),
            s("Logs/DiagnosticReports", .logs, crash: true),
            s("LaunchAgents", .launchItems),
            s("LaunchDaemons", .launchItems),
            s("PrivilegedHelperTools", .launchItems),
            s("Internet Plug-Ins", .extensions),
            s("PreferencePanes", .extensions),
            s("QuickLook", .extensions),
            s("Screen Savers", .extensions),
            s("Spotlight", .extensions),
            s("Audio/Plug-Ins/HAL", .extensions),
            s("Audio/Plug-Ins/Components", .extensions),
            s("Frameworks", .other),
            SearchLocation(url: systemRoot.appendingPathComponent("private/var/db/receipts"), category: .receipts, style: .receipts),
            // Outside of Library
            SearchLocation(url: systemRoot.appendingPathComponent("Users/Shared"), category: .other, style: .exactNames),
            SearchLocation(url: home, category: .other, style: .dotfiles),
            SearchLocation(url: home.appendingPathComponent(".config"), category: .other, style: .exactNames),
            SearchLocation(url: home.appendingPathComponent(".cache"), category: .other, style: .exactNames),
            SearchLocation(url: home.appendingPathComponent(".local/share"), category: .other, style: .exactNames),
            SearchLocation(url: home.appendingPathComponent(".local/state"), category: .other, style: .exactNames),
            SearchLocation(url: home.appendingPathComponent(".local/bin"), category: .other, style: .symlinks),
            SearchLocation(url: systemRoot.appendingPathComponent("usr/local/bin"), category: .other, style: .symlinks),
            SearchLocation(url: systemRoot.appendingPathComponent("opt/homebrew/bin"), category: .other, style: .symlinks),
            SearchLocation(url: systemRoot.appendingPathComponent("opt/homebrew/Caskroom"), category: .receipts, style: .caskroom),
            SearchLocation(url: systemRoot.appendingPathComponent("usr/local/Caskroom"), category: .receipts, style: .caskroom),
        ]
        if let darwinCacheRoot {
            list.append(SearchLocation(url: darwinCacheRoot, category: .caches))
        }
        return list
    }

    public static var defaultDarwinCacheRoot: URL? {
        // $TMPDIR = /var/folders/xx/yyyy/T/  →  /var/folders/xx/yyyy/C/
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
        let c = tmp.deletingLastPathComponent().appendingPathComponent("C")
        return FileManager.default.fileExists(atPath: c.path) ? c : nil
    }
}
