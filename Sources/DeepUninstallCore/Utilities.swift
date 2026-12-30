import Darwin
import Foundation

/// Thread-safe fixed-size result buffer used by `Parallel.map`.
private final class ResultBox<R>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [R?]
    init(count: Int) { storage = Array(repeating: nil, count: count) }
    func set(_ index: Int, _ value: R) { lock.lock(); storage[index] = value; lock.unlock() }
    var values: [R] { storage.map { $0! } }
}

public enum Parallel {
    /// Order-preserving concurrent map for blocking file-system work.
    public static func map<T: Sendable, R>(_ input: [T], _ transform: @Sendable (T) -> R) -> [R] {
        guard !input.isEmpty else { return [] }
        let box = ResultBox<R>(count: input.count)
        DispatchQueue.concurrentPerform(iterations: input.count) { i in
            box.set(i, transform(input[i]))
        }
        return box.values
    }
}

public enum FileSize {
    /// Allocated on-disk size of a file or (recursively) a directory. Unreadable parts and files that
    /// only exist in iCloud count as 0. Stays on one volume and never follows symlinks.
    public static func of(_ url: URL) -> Int64 {
        var total: Int64 = 0
        FileTree.walk(url) { entry in
            total += entry.allocatedSize
            return .next
        }
        return total
    }
}

/// Fast directory traversal with `fts`.
enum FileTree {
    struct Entry {
        let path: String
        let name: String
        let isDirectory: Bool
        let isRegularFile: Bool
        let allocatedSize: Int64
        let modified: Date
    }
    enum Step { case next, skipChildren, stop }

    static func walk(_ url: URL, _ visit: (Entry) -> Step) {
        guard let root = strdup(url.path) else { return }
        defer { free(root) }
        var paths: [UnsafeMutablePointer<CChar>?] = [root, nil]
        guard let stream = fts_open(&paths, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return }
        defer { fts_close(stream) }

        while let node = fts_read(stream) {
            let info = Int32(node.pointee.fts_info)
            // Directories are reported twice; errors have no usable stat.
            if info == FTS_DP || info == FTS_ERR || info == FTS_NS { continue }
            guard let stat = node.pointee.fts_statp?.pointee else { continue }
            let path = String(cString: node.pointee.fts_path)
            let step = visit(Entry(
                path: path, name: (path as NSString).lastPathComponent,
                isDirectory: info == FTS_D, isRegularFile: info == FTS_F,
                allocatedSize: Int64(stat.st_blocks) * 512,
                modified: Date(timeIntervalSince1970: TimeInterval(stat.st_mtimespec.tv_sec))
            ))
            switch step {
            case .next: break
            case .skipChildren: fts_set(stream, node, FTS_SKIP)
            case .stop: return
            }
        }
    }
}

extension URL {
    var isDirectoryURL: Bool {
        (try? resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    /// `/Users/me/Library/Caches/x` → `~/Library/Caches/x`
    public var abbreviatedPath: String {
        (path as NSString).abbreviatingWithTildeInPath
    }
}
