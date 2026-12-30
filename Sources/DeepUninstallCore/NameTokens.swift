import Foundation

/// Identity of a product name with vendor words, editions and years removed.
/// "Adobe Photoshop 2025" → (core: "photoshop", year: "2025")
/// "Lightroom CC"         → (core: "lightroom", year: nil)
public struct NameKey: Hashable, Sendable {
    public let core: String
    public let year: String?
}

public enum NameTokens {
    /// Words that don't identify a product.
    static let editionWords: Set<String> = [
        "cc", "for", "mac", "macos", "osx", "desktop", "app", "the", "universal", "intel",
        "silicon", "x64", "arm64", "edition",
    ]

    /// Splits on non-alphanumerics and camelCase boundaries: "lightroomCC" → ["lightroom", "cc"].
    public static func split(_ s: String) -> [String] {
        var out: [String] = []
        var current = ""
        var previous: Character?
        for ch in s {
            guard ch.isLetter || ch.isNumber else {
                if !current.isEmpty { out.append(current); current = "" }
                previous = nil
                continue
            }
            if let p = previous, p.isLowercase || p.isNumber, ch.isUppercase {
                out.append(current)
                current = ""
            }
            current.append(ch)
            previous = ch
        }
        if !current.isEmpty { out.append(current) }
        return out.map { $0.lowercased() }
    }

    static func isYear(_ token: String) -> Bool {
        token.count == 4 && Int(token).map { (1990...2099).contains($0) } == true
    }

    /// Normalized name key, or nil when nothing identifying is left.
    public static func key(_ name: String, vendor: String?) -> NameKey? {
        let tokens = split(name)
        func build(stripVendor: Bool) -> NameKey {
            var year: String?
            var core: [String] = []
            for t in tokens {
                if isYear(t) { year = t; continue }
                if t.allSatisfy(\.isNumber) { continue }
                if t.count > 1, t.first == "v", t.dropFirst().allSatisfy(\.isNumber) { continue }
                if editionWords.contains(t) { continue }
                if stripVendor, let vendor, t == vendor { continue }
                core.append(t)
            }
            return NameKey(core: core.joined(), year: year)
        }
        var key = build(stripVendor: true)
        // "Spotify" by com.spotify.* must not become empty.
        if key.core.count < 3 { key = build(stripVendor: false) }
        return key.core.count >= 3 ? key : nil
    }

    /// Dot-separated version → integers: "26.11.2" → [26, 11, 2]
    public static func versionDigits(_ version: String?) -> [Int] {
        guard let version else { return [] }
        return version.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
    }

    /// Major.minor comparison – build numbers differ between bundle and installer codes.
    public static func versionsMatch(_ a: [Int], _ b: [Int]) -> Bool {
        let n = min(2, a.count, b.count)
        return n > 0 && Array(a.prefix(n)) == Array(b.prefix(n))
    }
}

/// `*`-wildcard, case-insensitive matching.
public enum Glob {
    public static func matches(_ pattern: String, _ text: String) -> Bool {
        let p = Array(pattern.lowercased()), t = Array(text.lowercased())
        var pi = 0, ti = 0, star = -1, mark = 0
        while ti < t.count {
            if pi < p.count, p[pi] == "*" { star = pi; mark = ti; pi += 1 }
            else if pi < p.count, p[pi] == t[ti] { pi += 1; ti += 1 }
            else if star >= 0 { pi = star + 1; mark += 1; ti = mark }
            else { return false }
        }
        while pi < p.count, p[pi] == "*" { pi += 1 }
        return pi == p.count
    }

    public static func matchesAny(_ patterns: [String], _ text: String) -> Bool {
        patterns.contains { matches($0, text) }
    }
}
