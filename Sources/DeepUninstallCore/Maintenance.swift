import Foundation

/// Small fixes for specific problems. None of them makes a healthy Mac faster.
public enum MaintenanceTask: String, CaseIterable, Identifiable, Sendable {
    case flushDNS, rebuildOpenWith, resetQuickLook, reindexSpotlight, deleteSnapshots
    public var id: String { rawValue }

    public var requiresAdmin: Bool {
        switch self {
        case .flushDNS, .reindexSpotlight, .deleteSnapshots: true
        case .rebuildOpenWith, .resetQuickLook: false
        }
    }

    var script: String {
        switch self {
        case .flushDNS: "/usr/bin/dscacheutil -flushcache && /usr/bin/killall -HUP mDNSResponder"
        case .rebuildOpenWith:
            "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -r -domain local -domain user"
        case .resetQuickLook: "/usr/bin/qlmanage -r && /usr/bin/qlmanage -r cache"
        case .reindexSpotlight: "/usr/bin/mdutil -E /"
        case .deleteSnapshots: "/usr/bin/tmutil deletelocalsnapshots /"
        }
    }

    /// Returns an error message, or nil on success.
    public func run() async -> String? {
        let task = self
        return await Task.detached(priority: .userInitiated) {
            let (status, _, error) = task.requiresAdmin
                ? Remover.run("/usr/bin/osascript", ["-e", "do shell script \"\(Remover.appleScriptEscape(task.script))\" with administrator privileges"])
                : Remover.run("/bin/sh", ["-c", task.script])
            if status == 0 { return nil }
            if error.contains("-128") { return "Administrator authentication was cancelled" }
            let message = error.trimmingCharacters(in: .whitespacesAndNewlines)
            return message.isEmpty ? "Failed" : message
        }.value
    }
}
