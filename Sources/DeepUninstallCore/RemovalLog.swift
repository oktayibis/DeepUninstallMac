import Foundation

/// Plain text record of everything that was removed.
public enum RemovalLog {
    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DeepUninstall/removals.log")
    }

    static func append(_ result: RemovalResult, to url: URL) {
        let time = Date().formatted(.iso8601)
        let verb = result.mode == .trash ? "TRASHED" : "DELETED"
        let lines = result.removed.map { "\(time) \(verb) \($0.path)" }
            + result.failures.map { "\(time) FAILED \($0.url.path) (\($0.message))" }
        guard !lines.isEmpty else { return }
        let data = Data((lines.joined(separator: "\n") + "\n").utf8)
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
    }
}
