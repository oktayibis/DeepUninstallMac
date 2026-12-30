import Foundation

/// Verdict about one directory entry.
struct Classification: Sendable {
    var confidence: Confidence
    var kind: MatchKind
    var risk: Risk = .none
    var detail: String?
}

/// Combines the generic `Matcher` with vendor knowledge: shared components, product aliases,
/// installer codes and other installed versions of the same product.
struct ItemClassifier: Sendable {
    let identity: AppIdentity
    let others: OwnershipIndex
    let rule: VendorRule?

    private let app: AppInfo
    private let product: ProductRule?
    private let appKey: NameKey?
    /// Other installed versions of the same product (same bundle ID or same product name).
    private let siblings: [AppInfo]
    private let siblingYears: Set<String>
    private let vendorHasOtherApps: Bool

    init(app: AppInfo, installedApps: [AppInfo], rules: [VendorRule] = VendorRules.builtIn) {
        self.app = app
        identity = AppIdentity(app: app)
        others = OwnershipIndex(apps: installedApps, excluding: app)

        let rule = VendorRules.rule(forBundleID: app.bundleID, in: rules) ?? VendorRules.derived(from: app)
        let vendorWord = rule?.name.lowercased()
        let appKey = NameTokens.key(app.name, vendor: vendorWord)
        self.rule = rule
        self.appKey = appKey
        product = rule?.product(forBundleID: app.bundleID)

        let otherApps = installedApps.filter { $0.url.standardizedFileURL != app.url.standardizedFileURL }
        let vendorApps = otherApps.filter { rule?.owns(bundleID: $0.bundleID) == true }
        vendorHasOtherApps = !vendorApps.isEmpty
        siblings = otherApps.filter { other in
            if let id = app.bundleID?.lowercased(), other.bundleID?.lowercased() == id { return true }
            guard let appKey, rule?.owns(bundleID: other.bundleID) == true else { return false }
            return NameTokens.key(other.name, vendor: vendorWord)?.core == appKey.core
        }
        siblingYears = Set(siblings.compactMap { NameTokens.key($0.name, vendor: vendorWord)?.year })
    }

    /// Folder that may hold several products of the vendor, e.g. `Application Support/Adobe`.
    func shouldDescend(into name: String) -> Bool {
        let normalized = Matcher.normalize(name)
        if normalized == identity.vendor { return true }
        return rule?.isVendorFolder(name) == true && !others.names.contains(normalized)
    }

    /// - Parameter inVendorFolder: the entry lives inside a folder of this vendor, so short names
    ///   such as "CEP" or "PS" can be trusted to mean the vendor's components.
    func classify(_ name: String, crashReports: Bool = false, inVendorFolder: Bool = false) -> Classification? {
        let lower = name.lowercased()
        if identity.appGroups.contains(lower) {
            var result = finish((.high, .teamGroup), name)
            if others.appGroups.contains(lower) { result.risk = .sharedComponent }
            return result
        }
        if others.appGroups.contains(lower) { return nil }

        let base = Matcher.match(name, identity: identity, others: others, crashReports: crashReports)
        if let base, base.0 == .high { return finish(base, name) }
        if let helper = matchEmbeddedHelper(name) { return helper }
        if Matcher.isOwnedByOther(name, others: others) { return nil }

        guard let rule, inVendorFolder || isVendorNamed(name, rule) else { return base.map { finish($0, name) } }

        // Adobe/Lightroom belongs to Lightroom Classic, even when uninstalling "Lightroom".
        let mine = product.map { claims($0, name) } ?? false
        if !mine, rule.products.contains(where: { $0.bundlePrefixes != product?.bundlePrefixes && claims($0, name) }) {
            return nil
        }
        if let base, base.1 == .name { return finish(base, name) }

        if rule.isShared(name) {
            return Classification(
                confidence: .low, kind: .sharedComponent,
                risk: vendorHasOtherApps ? .sharedComponent : .none, detail: rule.name
            )
        }
        return matchInstallerCode(name) ?? matchProductName(name, claimed: mine) ?? base.map { finish($0, name) }
    }

    /// Files of helpers that ship inside the app: login items, XPC services, privileged tools.
    private func matchEmbeddedHelper(_ name: String) -> Classification? {
        var s = Matcher.stem(name.lowercased())
        if s.hasPrefix("group.") { s.removeFirst("group.".count) }
        guard let id = identity.relatedBundleIDs.first(where: { s == $0 || s.hasPrefix($0 + ".") }) else { return nil }
        // The helper is itself an installed app, e.g. a companion app.
        if others.bundleIDs.contains(where: { s == $0 || s.hasPrefix($0 + ".") }) { return nil }

        var result = finish((.medium, .relatedBundleID), name)
        if others.relatedBundleIDs.contains(id) || (vendorHasOtherApps && rule?.isShared(name) == true) {
            return Classification(confidence: .low, kind: .sharedComponent, risk: .sharedComponent, detail: rule?.name)
        }
        // Third-party code embedded in the app may serve other software as well.
        if OrphanFinder.vendorPrefix(id) != identity.bundleID.flatMap(OrphanFinder.vendorPrefix) { result.confidence = .low }
        return result
    }

    // MARK: - Vendor rules

    private func isVendorNamed(_ name: String, _ rule: VendorRule) -> Bool {
        var s = name.lowercased()
        if s.hasPrefix("group.") { s.removeFirst("group.".count) }
        return rule.bundlePrefixes.contains { s.hasPrefix($0) }
            || rule.teamIDs.contains { s.hasPrefix($0 + ".") }
            || rule.isVendorFolder(name)
            || Matcher.normalize(name).hasPrefix(Matcher.normalize(rule.name))
    }

    /// `PHSP_27_2_32.app` → Photoshop 27.2
    private func matchInstallerCode(_ name: String) -> Classification? {
        let lower = name.lowercased()
        guard let code = product?.codes.first(where: { lower.hasPrefix($0 + "_") }) else { return nil }
        let version = NameTokens.versionDigits(String(lower.dropFirst(code.count + 1)))
        if NameTokens.versionsMatch(version, NameTokens.versionDigits(app.version)) {
            return Classification(confidence: .medium, kind: .vendor, detail: app.name)
        }
        if siblings.contains(where: { NameTokens.versionsMatch(version, NameTokens.versionDigits($0.version)) }) { return nil }
        return Classification(confidence: .low, kind: .olderVersion)
    }

    private func matchProductName(_ name: String, claimed: Bool) -> Classification? {
        let key = nameKey(name)
        guard claimed || (key != nil && key?.core == appKey?.core) else { return nil }
        if let year = key?.year, year != appKey?.year {
            if siblingYears.contains(year) { return nil }
            return Classification(confidence: .low, kind: .olderVersion, detail: year)
        }
        return finish((.medium, .vendor), name)
    }

    private func claims(_ product: ProductRule, _ name: String) -> Bool {
        let wanted = productWords(Matcher.stem(name))
        return !wanted.isEmpty && product.aliases.contains { productWords($0) == wanted }
    }

    /// Name without vendor and year. Editions stay: "Lightroom CC" and "Lightroom" differ.
    private func productWords(_ name: String) -> String {
        let vendor = rule?.name.lowercased()
        return NameTokens.split(name).filter { $0 != vendor && !NameTokens.isYear($0) }.joined()
    }

    private func nameKey(_ name: String) -> NameKey? {
        NameTokens.key(Matcher.stem(name), vendor: rule?.name.lowercased())
    }

    /// Marks files that another installed app or version still needs.
    private func finish(_ match: (Confidence, MatchKind), _ name: String) -> Classification {
        var result = Classification(confidence: match.0, kind: match.1)
        let isWholeVendorFolder = rule.map { Matcher.normalize(name) == Matcher.normalize($0.name) } ?? false
        // "Adobe Photoshop 2025" is only used by the 2025 version.
        let isOwnYear = appKey?.year != nil && nameKey(name)?.year == appKey?.year
            && !siblingYears.contains(appKey?.year ?? "")
        if (isWholeVendorFolder && vendorHasOtherApps) || (!siblings.isEmpty && !isOwnYear) {
            result.risk = .sharedComponent
        }
        return result
    }
}
