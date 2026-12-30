import Foundation

/// Sends messages to App Management. Adapted from `clients/ContactClient.swift` there, without screenshots:
/// a picture of this app would show which apps and files somebody has.
struct ContactClient: Sendable {
    let baseURL: URL
    let projectKey: String

    enum Delivery: Equatable, Sendable {
        case received
        /// Will never be accepted as it is: do not send it again.
        case refused(code: String)
    }

    struct About: Codable, Equatable, Sendable {
        var type: String
        var id: String
        var title: String?
    }

    struct Context: Codable, Equatable, Sendable {
        var appVersion: String?
        var system: String?
        var locale: String?

        static var current: Context {
            let system = ProcessInfo.processInfo.operatingSystemVersion
            return Context(
                appVersion: "\(Bundle.main.appVersion) (\(Bundle.main.appBuild))",
                system: "macOS \(system.majorVersion).\(system.minorVersion).\(system.patchVersion)",
                locale: Locale.current.language.languageCode?.identifier
            )
        }
    }

    /// Keep `id` when sending again; the server then knows it is the same message.
    struct Message: Codable, Equatable, Sendable {
        var id = UUID()
        var category: String
        var message = ""
        var about: About?
        var details: [String: String]?
        var context: Context?
        /// Only for contact messages; a report with it is refused.
        var email: String?
    }

    enum Kind: String, Sendable { case reports, contact }

    /// Throws when it is worth trying again later.
    func send(_ message: Message, as kind: Kind) async throws -> Delivery {
        var request = URLRequest(url: baseURL.appending(path: kind.rawValue), timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue(projectKey, forHTTPHeaderField: "x-project-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await URLSession.shared.upload(for: request, from: JSONEncoder().encode(message))
        return try Self.delivery(status: (response as? HTTPURLResponse)?.statusCode ?? 0, body: data)
    }

    static func delivery(status: Int, body: Data) throws -> Delivery {
        switch status {
        case 200, 201: return .received
        case 400, 403, 413, 415, 422:
            struct Failure: Decodable { struct Reason: Decodable { let code: String }; let error: Reason }
            return .refused(code: (try? JSONDecoder().decode(Failure.self, from: body))?.error.code ?? "unknown")
        default: throw URLError(.badServerResponse)
        }
    }
}
