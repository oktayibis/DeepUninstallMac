import Darwin
import Foundation

/// Finds and quits helpers that still run from an app that is about to be removed.
enum ProcessStopper {
    /// Processes of the current user whose executable lies inside one of `folders`.
    static func processes(under folders: [URL]) -> [pid_t] {
        let prefixes = folders.flatMap { [$0.standardizedFileURL.path + "/", $0.resolvingSymlinksInPath().path + "/"] }
        guard !prefixes.isEmpty else { return [] }
        var pids = [pid_t](repeating: 0, count: 8192)
        let bytes = proc_listpids(UInt32(PROC_UID_ONLY), getuid(), &pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard bytes > 0 else { return [] }
        return pids.prefix(Int(bytes) / MemoryLayout<pid_t>.size).filter { pid in
            guard pid > 1 else { return false }
            var buffer = [UInt8](repeating: 0, count: 4096)
            let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
            guard length > 0 else { return false }
            let path = String(decoding: buffer.prefix(Int(length)), as: UTF8.self)
            return prefixes.contains { path.hasPrefix($0) }
        }
    }

    /// Asks politely, then forces. Never touches our own process.
    static func stop(under folders: [URL]) -> Int {
        let own = getpid()
        let targets = processes(under: folders).filter { $0 != own }
        guard !targets.isEmpty else { return 0 }
        targets.forEach { kill($0, SIGTERM) }
        for _ in 0..<20 where targets.contains(where: { kill($0, 0) == 0 }) { usleep(100_000) }
        // Look again: a PID may have been reused in the meantime.
        processes(under: folders).filter { $0 != own && targets.contains($0) }.forEach { kill($0, SIGKILL) }
        return targets.count
    }
}
