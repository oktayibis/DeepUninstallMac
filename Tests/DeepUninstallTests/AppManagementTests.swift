import Foundation
import Testing
@testable import DeepUninstall

@Suite struct AppManagementTests {
    typealias Answer = AppStatusClient.Answer
    private let address = URL(string: "https://contact.example.com/api/v1/projects/deep-uninstall")!

    private func client(version: String = "0.2.0", build: String = "9", file: URL) -> AppStatusClient {
        AppStatusClient(baseURL: address, projectKey: "pk_test", version: version, build: build, file: file)
    }

    private func release(_ version: String, _ notes: [String] = ["Note"]) -> AppStatusClient.Release {
        .init(version: version, build: nil, publishedAt: "", notes: notes)
    }

    @Test func readsAnswerAndIgnoresUnknownParts() throws {
        let json = #"{"status":"soon","latest":null,"updateUrl":null,"releases":[],"features":{"maintenance":"off","rating":"preview","x":"?"},"new":1}"#
        let answer = try JSONDecoder().decode(Answer.self, from: Data(json.utf8))
        #expect(!answer.canUpdate && !answer.mustUpdate)
        #expect(!answer.isOn("maintenance"))
        #expect(answer.isOn("rating") && answer.isOn("x") && answer.isOn("unknown"))
    }

    @Test func keptRequiredEndsWithTheUpdate() {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID())/status.json")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        #expect(client(file: file).saved == nil)
        client(file: file).save(Answer(status: "required", updateUrl: nil, releases: [], features: ["rating": "off"]))
        #expect(client(file: file).saved?.mustUpdate == true)
        let updated = client(version: "0.3.0", file: file).saved
        #expect(updated?.mustUpdate == false)
        #expect(updated?.isOn("rating") == false)
    }

    @Test func requestHasKeyAndCodeInHeaders() {
        let request = client(file: address).request(language: "tr", code: "K7M4QX")
        #expect(request.url?.absoluteString.hasPrefix("https://contact.example.com/api/v1/projects/deep-uninstall/app?platform=ios") == true)
        #expect(request.url?.query()?.contains("K7M4QX") == false)
        #expect(request.value(forHTTPHeaderField: "x-project-key") == "pk_test")
        #expect(request.value(forHTTPHeaderField: "x-access-code") == "K7M4QX")
    }

    @MainActor @Test func onlyWebPagesAreOpenedForAnUpdate() {
        #expect(AppManagement.updateURL("https://example.com/a").absoluteString == "https://example.com/a")
        for bad in [nil, "", "file:///Applications", "http://example.com", "x-apple.systempreferences:a", "https:"] {
            #expect(AppManagement.updateURL(bad).host() == "github.com")
        }
    }

    @MainActor @Test func newsIsWhatCameSinceTheLastVersion() {
        let all = [release("0.10.0"), release("0.3.0"), release("0.2.1", []), release("0.2.0"), release("0.1.0")]
        #expect(AppManagement.news(in: all, after: "0.1.0", upTo: "0.3.0").map(\.version) == ["0.3.0", "0.2.0"])
        #expect(AppManagement.news(in: all, after: "0.3.0", upTo: "0.10.0").map(\.version) == ["0.10.0"])
    }

    // MARK: Feedback

    private func json(_ draft: FeedbackDraft) throws -> [String: Any] {
        let data = try JSONEncoder().encode(draft.message(id: UUID(), context: .init(appVersion: "0.2.0 (9)")))
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func feedbackWithoutAddressIsAReportWithoutPersonalData() throws {
        let draft = FeedbackDraft(topic: .problem, text: "  It stopped \n")
        #expect(draft.canSend && draft.kind == .reports)
        let sent = try json(draft)
        #expect(sent["message"] as? String == "It stopped")
        #expect(sent["category"] as? String == "problem")
        #expect(sent["email"] == nil && sent["about"] == nil && sent["details"] == nil)
    }

    @Test func addressMakesItAContactMessage() throws {
        let draft = FeedbackDraft(topic: .idea, text: "Dark icon", email: " a@example.com ")
        #expect(draft.canSend && draft.kind == .contact)
        #expect(try json(draft)["email"] as? String == "a@example.com")
        #expect(!FeedbackDraft(topic: .idea, text: "Dark icon", email: "nope").canSend)
        #expect(!FeedbackDraft(topic: .idea, text: "  ").canSend)
        #expect(!FeedbackDraft(topic: .idea, text: String(repeating: "a", count: 4001)).canSend)
    }

    @Test func ratingNeedsOnlyStarsAndNeverSendsAnAddress() throws {
        #expect(!FeedbackDraft(topic: .rating, text: "Nice").canSend)
        let draft = FeedbackDraft(topic: .rating, email: "a@example.com", stars: 4)
        #expect(draft.canSend && draft.kind == .reports)
        let sent = try json(draft)
        #expect(sent["email"] == nil)
        #expect((sent["details"] as? [String: String]) == ["stars": "4"])
        #expect((sent["about"] as? [String: String])?["id"] == "rating")
    }

    @Test func tellsRefusedFromTryLater() throws {
        #expect(try ContactClient.delivery(status: 201, body: Data()) == .received)
        let body = Data(#"{"error":{"code":"invalid_fields","message":""}}"#.utf8)
        #expect(try ContactClient.delivery(status: 422, body: body) == .refused(code: "invalid_fields"))
        for status in [0, 401, 429, 503] {
            #expect(throws: URLError.self) { try ContactClient.delivery(status: status, body: Data()) }
        }
    }
}
