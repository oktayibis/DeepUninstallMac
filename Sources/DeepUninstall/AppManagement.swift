import AppKit
import DeepUninstallCore
import SwiftUI

/// Parts that can be switched off from App Management. Unknown keys are on.
enum Feature {
    static let orphans = "orphans"
    static let maintenance = "maintenance"
    static let feedback = "feedback"
    static let rating = "rating"
    /// e.g. `cleanup.xcode`: stops one kind of clean-up when it turns out to remove too much.
    static func cleanup(_ group: CleanupGroup) -> String { "cleanup.\(group.rawValue)" }
    static func maintenance(_ task: MaintenanceTask) -> String { "maintenance.\(task.rawValue)" }
}

/// Updates, news, switched features and feedback. The app works the same without a connection.
@MainActor
@Observable
final class AppManagement {
    static let website = URL(string: "https://github.com/oktayibis/DeepUninstallMac")!
    private static let downloads = website.appending(path: "releases/latest")

    private(set) var answer: AppStatusClient.Answer?
    private(set) var hasCode: Bool
    private var postponed: String?
    var news: [AppStatusClient.Release] = []
    var feedback: FeedbackDraft.Topic?
    var checksAutomatically: Bool { didSet { defaults.set(checksAutomatically, forKey: "checksAutomatically") } }

    private let status: AppStatusClient?
    let contact: ContactClient?
    private let defaults: UserDefaults

    init(bundle: Bundle = .main, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Without a key, e.g. in a copy built by somebody else, nothing is asked or sent.
        if let address = (bundle.infoDictionary?["AppManagementURL"] as? String).flatMap(URL.init(string:)),
           let key = bundle.infoDictionary?["AppManagementKey"] as? String, !key.isEmpty {
            status = AppStatusClient(baseURL: address, projectKey: key)
            contact = ContactClient(baseURL: address, projectKey: key)
        } else {
            status = nil
            contact = nil
        }
        answer = status?.saved
        hasCode = defaults.string(forKey: "accessCode") != nil
        postponed = defaults.string(forKey: "postponedVersion")
        checksAutomatically = defaults.object(forKey: "checksAutomatically") as? Bool ?? true
    }

    var isConnected: Bool { status != nil }
    func isOn(_ feature: String) -> Bool { answer?.isOn(feature) ?? true }
    var canGiveFeedback: Bool { contact != nil && isOn(Feature.feedback) }
    var canRate: Bool { contact != nil && isOn(Feature.rating) }

    // MARK: Updates

    var mustUpdate: Bool { answer?.mustUpdate ?? false }
    /// The newer version to offer, unless the user said "later" to it.
    var offeredVersion: String? {
        guard let answer, answer.canUpdate, let version = answer.releases.first?.version, version != postponed else { return nil }
        return version
    }

    func postpone() {
        postponed = answer?.releases.first?.version
        defaults.set(postponed, forKey: "postponedVersion")
    }

    func openUpdate() { NSWorkspace.shared.open(Self.updateURL(answer?.updateUrl)) }

    /// Only web pages are opened, whatever the server says.
    static func updateURL(_ text: String?) -> URL {
        guard let url = text.flatMap(URL.init(string:)), url.scheme == "https", url.host() != nil else { return downloads }
        return url
    }

    func checkAtLaunch() async {
        guard checksAutomatically else { return }
        if await refresh() { showNews() }
    }

    /// False when there was no answer; the last one then stays.
    @discardableResult
    func refresh() async -> Bool {
        guard let status else { return false }
        let code = defaults.string(forKey: "accessCode")
        guard let new = await status.ask(code: code) else { return false }
        if new.code == "unknown" { forgetCode() }
        status.save(new)
        answer = new
        return true
    }

    /// The menu command, which always says something.
    func checkNow() async {
        let reached = await refresh()
        if mustUpdate { return }
        let alert = NSAlert()
        if !reached {
            alert.messageText = String(localized: "Couldn't check for updates")
            alert.informativeText = String(localized: "Check your internet connection and try again.")
        } else if let answer, answer.canUpdate, let release = answer.releases.first {
            alert.messageText = String(localized: "Version \(release.version) is available")
            alert.informativeText = release.notes.map { "• \($0)" }.joined(separator: "\n")
            alert.addButton(withTitle: String(localized: "Download"))
            alert.addButton(withTitle: String(localized: "Later"))
            if alert.runModal() == .alertFirstButtonReturn { openUpdate() } else { postpone() }
            return
        } else {
            alert.messageText = String(localized: "DeepUninstall is up to date")
            alert.informativeText = String(localized: "You have version \(Bundle.main.appVersion).")
        }
        alert.runModal()
    }

    // MARK: What's new

    /// After an update, shows once what changed. Not on a first launch.
    private func showNews() {
        let current = Bundle.main.appVersion
        let seen = defaults.string(forKey: "lastSeenVersion")
        defaults.set(current, forKey: "lastSeenVersion")
        guard let seen, let answer else { return }
        news = Self.news(in: answer.releases, after: seen, upTo: current)
    }

    func showAllNews() {
        news = Self.news(in: answer?.releases ?? [], after: "0", upTo: Bundle.main.appVersion)
        if news.isEmpty { NSWorkspace.shared.open(Self.website.appending(path: "releases")) }
    }

    static func news(in releases: [AppStatusClient.Release], after seen: String, upTo current: String) -> [AppStatusClient.Release] {
        releases.filter {
            !$0.notes.isEmpty && $0.version.compare(seen, options: .numeric) == .orderedDescending
                && $0.version.compare(current, options: .numeric) != .orderedDescending
        }
    }

    // MARK: Personal code

    enum CodeResult { case accepted, unknown, tryLater }

    /// Opens parts that are only for chosen people. A wrong new code doesn't close what the kept one opened.
    func enter(code: String) async -> CodeResult {
        let typed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        // Other letters can't be sent, and no code has them.
        guard let status, !typed.isEmpty, typed.utf8.allSatisfy({ (0x20...0x7E).contains($0) }) else { return .unknown }
        guard let new = await status.ask(code: typed) else { return .tryLater }
        guard new.code == "ok" else { return .unknown }
        defaults.set(typed, forKey: "accessCode")
        hasCode = true
        status.save(new)
        answer = new
        return .accepted
    }

    func removeCode() async {
        forgetCode()
        await refresh()
    }

    private func forgetCode() {
        defaults.removeObject(forKey: "accessCode")
        hasCode = false
    }

    // MARK: Rating

    /// Asked for quietly after a removal, until the user has rated once.
    var suggestsRating: Bool { canRate && !defaults.bool(forKey: "hasRated") }
    func didRate() { defaults.set(true, forKey: "hasRated") }
}
