import Foundation
import Security

/// Reads which helpers an app brings along and which shared containers it may use.
enum EmbeddedCode {
    /// Frameworks shipped by thousands of apps. Their files never identify a single app.
    static let genericPrefixes = [
        "com.apple.", "org.sparkle-project.", "com.github.electron", "org.electronjs.",
        "org.chromium.", "org.cef.", "org.python.", "org.qt-project.", "io.qt.", "net.java.", "com.oracle.java",
        "com.crashlytics.", "io.sentry.",
    ] + vendorUpdaters
    /// Shared by the apps of one vendor. Real leftovers once the last of them is gone.
    static let vendorUpdaters = ["com.google.keystone", "com.google.googleupdater", "com.microsoft.autoupdate"]

    private static let folders = [
        "Library", "PlugIns", "XPCServices", "Extensions", "MacOS", "Helpers", "Frameworks", "Applications",
    ]
    private static let bundleTypes: Set<String> = ["app", "xpc", "appex", "systemextension", "prefpane"]

    /// Bundle IDs of embedded apps, services and extensions plus privileged helpers.
    static func relatedBundleIDs(in app: URL, info: [String: Any], appID: String?) -> [String] {
        let fm = FileManager.default
        let contents = app.appendingPathComponent("Contents")
        var ids = Set<String>()

        if let helpers = info["SMPrivilegedExecutables"] as? [String: Any] { ids.formUnion(helpers.keys) }
        for name in (try? fm.contentsOfDirectory(atPath: contents.appendingPathComponent("Library/LaunchServices").path)) ?? [] {
            ids.insert(name)
        }
        for folder in ["LaunchAgents", "LaunchDaemons"] {
            let url = contents.appendingPathComponent("Library/\(folder)")
            for file in (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? [] where file.pathExtension == "plist" {
                if let label = LaunchJob(plist: file)?.label { ids.insert(label) }
            }
        }

        for folder in folders {
            // Only `Library` is nested (Library/LoginItems/X.app); the others hold bundles directly.
            collect(contents.appendingPathComponent(folder), depth: folder == "Library" ? 2 : 1, into: &ids)
        }

        let own = appID?.lowercased()
        return ids.filter { id in
            let lower = id.lowercased()
            return lower != own && lower.split(separator: ".").count >= 3
                && !lower.contains("/") && !genericPrefixes.contains { lower.hasPrefix($0) }
        }.sorted()
    }

    private static func collect(_ folder: URL, depth: Int, into ids: inout Set<String>) {
        guard let entries = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for entry in entries {
            let ext = entry.pathExtension.lowercased()
            if bundleTypes.contains(ext) {
                let info = NSDictionary(contentsOf: entry.appendingPathComponent("Contents/Info.plist"))
                if let id = info?["CFBundleIdentifier"] as? String { ids.insert(id) }
            } else if depth > 1, ext.isEmpty {
                collect(entry, depth: depth - 1, into: &ids)
            }
        }
    }

    static func hasSystemExtension(_ app: URL) -> Bool {
        let url = app.appendingPathComponent("Contents/Library/SystemExtensions")
        return (try? FileManager.default.contentsOfDirectory(atPath: url.path))?.contains { $0.hasSuffix(".systemextension") } == true
    }

    /// Team identifier and app groups from the code signature (no validation, fast).
    static func signature(of url: URL) -> (teamID: String?, appGroups: [String]) {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else { return (nil, []) }
        var info: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation | kSecCSRequirementInformation)
        guard SecCodeCopySigningInformation(code, flags, &info) == errSecSuccess, let dict = info as? [String: Any] else { return (nil, []) }
        let entitlements = dict[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
        let groups = entitlements?["com.apple.security.application-groups"] as? [String] ?? []
        return (dict[kSecCodeInfoTeamIdentifier as String] as? String, groups)
    }
}

/// The parts of a launchd plist that tell which program it starts.
public struct LaunchJob: Sendable {
    public let label: String?
    /// `Program`, or the first of `ProgramArguments`. Both forms are valid.
    public let program: String?
    public let arguments: [String]

    public init?(plist: URL) {
        guard let dict = NSDictionary(contentsOf: plist) else { return nil }
        label = dict["Label"] as? String
        arguments = dict["ProgramArguments"] as? [String] ?? []
        program = dict["Program"] as? String ?? arguments.first
    }

    /// True only if the program is an absolute path that certainly no longer exists.
    public func isDangling(fileManager fm: FileManager = .default) -> Bool {
        guard let program, program.hasPrefix("/") else { return false }
        // An unmounted external disk is not a deleted program.
        if program.hasPrefix("/Volumes/") { return false }
        if fm.fileExists(atPath: program) { return false }
        // Unreadable parents make existing files look missing.
        var parent = URL(fileURLWithPath: program).deletingLastPathComponent()
        while parent.path != "/" {
            if fm.fileExists(atPath: parent.path) { return fm.isReadableFile(atPath: parent.path) && fm.isExecutableFile(atPath: parent.path) }
            parent.deleteLastPathComponent()
        }
        return true
    }
}
