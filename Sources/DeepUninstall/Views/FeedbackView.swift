import SwiftUI

/// What the user is writing, and how it is sent.
struct FeedbackDraft: Equatable {
    enum Topic: String, Identifiable {
        case problem, idea, rating
        var id: String { rawValue }
    }

    var topic: Topic
    var text = ""
    var email = ""
    var stars = 0

    private var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedEmail: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }

    var canSend: Bool {
        guard text.utf16.count <= 4000 else { return false }
        if topic == .rating { return stars > 0 }
        return !trimmedText.isEmpty && (trimmedEmail.isEmpty || trimmedEmail.contains("@"))
    }

    /// Only somebody who wants an answer gives an address; everything else is sent without personal data.
    var kind: ContactClient.Kind { topic == .rating || trimmedEmail.isEmpty ? .reports : .contact }

    func message(id: UUID, context: ContactClient.Context) -> ContactClient.Message {
        var message = ContactClient.Message(id: id, category: topic.rawValue, message: trimmedText, context: context)
        if topic == .rating {
            message.about = .init(type: "app", id: "rating", title: "Rating")
            message.details = ["stars": String(stars)]
        } else if kind == .contact {
            message.email = trimmedEmail
        }
        return message
    }
}

struct FeedbackView: View {
    let management: AppManagement
    @State var draft: FeedbackDraft
    @State private var isSending = false
    @State private var isSent = false
    @State private var problem: LocalizedStringKey?
    /// The last try. Sending the same text again keeps its id, so it can't arrive twice.
    @State private var attempt: (draft: FeedbackDraft, id: UUID)?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if isSent { thanks } else { form }
        }
        .padding(24)
        .frame(width: 440)
    }

    @ViewBuilder private var form: some View {
        Text(draft.topic == .rating ? "Rate DeepUninstall" : "Send Feedback").font(.title2.weight(.semibold))
        Picker("Topic", selection: $draft.topic) {
            if management.canGiveFeedback {
                Text("Problem").tag(FeedbackDraft.Topic.problem)
                Text("Idea").tag(FeedbackDraft.Topic.idea)
            }
            if management.canRate { Text("Rating").tag(FeedbackDraft.Topic.rating) }
        }
        .pickerStyle(.segmented).labelsHidden()

        if draft.topic == .rating {
            StarPicker(stars: $draft.stars).frame(maxWidth: .infinity)
        }
        TextEditor(text: $draft.text)
            .font(.body).scrollContentBackground(.hidden)
            .padding(6).frame(height: 110)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityLabel(Text("Message"))
            .overlay(alignment: .topLeading) {
                if draft.text.isEmpty {
                    Text(prompt).foregroundStyle(.tertiary).padding(.horizontal, 11).padding(.vertical, 6).allowsHitTesting(false)
                }
            }
        if draft.topic != .rating {
            TextField("E-mail, only if you want an answer", text: $draft.email).textFieldStyle(.roundedBorder)
        }
        Text("Only this text, the app and macOS version and your language are sent. Never the names of your apps or files.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        if let problem { Text(problem).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
        HStack {
            Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Spacer()
            if isSending { ProgressView().controlSize(.small) }
            Button("Send", action: send).keyboardShortcut(.defaultAction).disabled(!draft.canSend || isSending)
        }
    }

    private var prompt: LocalizedStringKey {
        switch draft.topic {
        case .problem: "What went wrong?"
        case .idea: "What would you like to have?"
        case .rating: "What do you like, what is missing? (optional)"
        }
    }

    private var thanks: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundStyle(.green)
            Text("Thank you!").font(.title2.weight(.semibold))
            HStack {
                if draft.topic == .rating && draft.stars >= 4 {
                    Link("Star on GitHub", destination: AppManagement.website)
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func send() {
        guard let contact = management.contact else { return }
        let sent = draft
        let id = attempt.flatMap { $0.draft == sent ? $0.id : nil } ?? UUID()
        attempt = (sent, id)
        isSending = true
        problem = nil
        Task {
            defer { isSending = false }
            do {
                switch try await contact.send(sent.message(id: id, context: .current), as: sent.kind) {
                case .received:
                    if sent.topic == .rating { management.didRate() }
                    isSent = true
                case .refused(code: "invalid_fields"):
                    problem = "This was not accepted. Check the e-mail address and the text."
                case .refused:
                    problem = "Feedback is closed at the moment."
                }
            } catch {
                problem = "Couldn't send. Check your internet connection and try again."
            }
        }
    }
}

private struct StarPicker: View {
    @Binding var stars: Int

    var body: some View {
        HStack(spacing: 8) {
            ForEach(1...5, id: \.self) { value in
                Button { stars = value } label: {
                    Image(systemName: value <= stars ? "star.fill" : "star").font(.title).foregroundStyle(.yellow)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("\(value) of 5 stars"))
                .accessibilityAddTraits(value == stars ? .isSelected : [])
            }
        }
    }
}
