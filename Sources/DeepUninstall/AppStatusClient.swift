import Foundation

/// Asks App Management about updates and switched features. Adapted from `clients/AppStatusClient.swift` there.
///
/// Never wait for it at launch: show the app with `saved` (or the built-in defaults) and use the new answer when it comes.
struct AppStatusClient: Sendable {
    struct Release: Codable, Equatable, Sendable {
        var version: String
        var build: Int?
        var publishedAt: String
        /// In the asked language, one change each.
        var notes: [String]
    }

    struct Answer: Codable, Equatable, Sendable {
        /// `ok`, `available` or `required`. Treat anything else as `ok`.
        var status: String
        var updateUrl: String?
        /// Newest first.
        var releases: [Release]
        /// `off`, `preview` or `on` by key.
        var features: [String: String]
        /// `ok` or `unknown`, only when a personal code was sent.
        var code: String?

        var canUpdate: Bool { mustUpdate || status == "available" }
        /// This version may not be used any more.
        var mustUpdate: Bool { status == "required" }

        /// Everything is on unless the server says otherwise.
        func isOn(_ feature: String) -> Bool { features[feature] != "off" }
    }

    /// The project address, e.g. https://contact.example.com/api/v1/projects/deep-uninstall
    let baseURL: URL
    let projectKey: String
    var version = Bundle.main.appVersion
    var build = Bundle.main.appBuild
    /// Where the last answer is kept.
    var file = URL.applicationSupportDirectory.appending(path: "DeepUninstall/app-status.json")

    private struct Saved: Codable { var version, build: String; var answer: Answer }

    /// The last answer. After an update its verdict no longer counts, so nobody stays locked out.
    var saved: Answer? {
        guard let data = try? Data(contentsOf: file),
              var saved = try? JSONDecoder().decode(Saved.self, from: data) else { return nil }
        if saved.version != version || saved.build != build { saved.answer.status = "ok" }
        return saved.answer
    }

    func save(_ answer: Answer) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(Saved(version: version, build: build, answer: answer)).write(to: file, options: .atomic)
    }

    func request(language: String, code: String?) -> URLRequest {
        var url = baseURL.appending(path: "app")
        url.append(queryItems: [
            // The server knows only phones. DeepUninstall is a project of its own, whose "App Store" track is the Mac download.
            .init(name: "platform", value: "ios"), .init(name: "channel", value: "store"),
            .init(name: "version", value: version), .init(name: "build", value: build),
            .init(name: "lang", value: language),
        ])
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue(projectKey, forHTTPHeaderField: "x-project-key")
        if let code { request.setValue(code, forHTTPHeaderField: "x-access-code") }
        return request
    }

    /// Nil when there was no answer.
    func ask(language: String = Locale.preferredLanguages.first ?? "en", code: String?) async -> Answer? {
        guard let (data, response) = try? await URLSession.shared.data(for: request(language: language, code: code)),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(Answer.self, from: data)
    }
}

extension Bundle {
    var appVersion: String { infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }
    var appBuild: String { infoDictionary?["CFBundleVersion"] as? String ?? "0" }
}
