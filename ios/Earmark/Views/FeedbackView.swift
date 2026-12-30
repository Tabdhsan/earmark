import SwiftUI
import UIKit

/// Files feedback as a Linear issue that the agent dispatcher picks up.
/// The API key is injected at build time (GitHub secret LINEAR_API_KEY → build setting → Info.plist `LinearAPIKey`).
enum LinearFeedback {
    static let teamID = "5a45843c-574a-4a91-8118-f5c22553b3a0" // Platform (PLA)
    static var projectID: String? = nil
    static var labelIDs: [String] = []
    static var stateID: String? = nil

    static var apiKey: String? {
        let k = Bundle.main.object(forInfoDictionaryKey: "LinearAPIKey") as? String
        return (k?.hasPrefix("lin_") ?? false) ? k : nil
    }

    struct Failure: LocalizedError { let errorDescription: String? }

    /// Returns the new issue's identifier, e.g. "PLA-42".
    static func send(_ message: String, context: String) async throws -> String {
        guard let apiKey else { throw Failure(errorDescription: "This build has no Linear key.") }
        let firstLine = message.split(whereSeparator: \.isNewline).first.map(String.init) ?? "Feedback"
        let title = firstLine.count > 70 ? String(firstLine.prefix(67)) + "…" : firstLine
        let info = Bundle.main.infoDictionary
        let version = "\(info?["CFBundleShortVersionString"] ?? "?") (\(info?["CFBundleVersion"] ?? "?"))"
        var sys = utsname(); uname(&sys)
        let model = withUnsafeBytes(of: &sys.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let description = """
        \(message)

        ---
        Sent from the Earmark iOS app \(version) · \(model) · iOS \(UIDevice.current.systemVersion) · \(context) · \(Date.now.formatted(date: .abbreviated, time: .shortened))
        Repo: Tabdhsan/earmark (native app in `ios/`, SwiftUI + XcodeGen; CI builds it on a Mac runner).
        """
        var input: [String: Any] = ["teamId": teamID, "title": title, "description": description]
        if let projectID { input["projectId"] = projectID }
        if !labelIDs.isEmpty { input["labelIds"] = labelIDs }
        if let stateID { input["stateId"] = stateID }
        let body: [String: Any] = [
            "query": "mutation($input: IssueCreateInput!) { issueCreate(input: $input) { success issue { identifier } } }",
            "variables": ["input": input],
        ]
        var req = URLRequest(url: URL(string: "https://api.linear.app/graphql")!)
        req.httpMethod = "POST"
        req.setValue(apiKey, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, _) = try await URLSession.shared.data(for: req)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        if let errors = json?["errors"] as? [[String: Any]], let msg = errors.first?["message"] as? String {
            throw Failure(errorDescription: msg)
        }
        guard let id = (((json?["data"] as? [String: Any])?["issueCreate"] as? [String: Any])?["issue"] as? [String: Any])?["identifier"] as? String
        else { throw Failure(errorDescription: "Linear didn't create the issue.") }
        return id
    }
}

struct FeedbackSheet: View {
    let context: String
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var sending = false
    @State private var sentID: String?
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                if let sentID {
                    Spacer()
                    Label("Sent as \(sentID)", systemImage: "checkmark.circle.fill")
                        .font(.title2.bold()).foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity)
                    Text("An agent picks it up and opens a PR. You'll get a TestFlight build to try.")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    TextEditor(text: $text)
                        .focused($focused)
                        .scrollContentBackground(.hidden)
                        .padding(10)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(alignment: .topLeading) {
                            if text.isEmpty {
                                Text("What's broken or what would you change? The first line becomes the ticket title.")
                                    .foregroundStyle(.secondary).padding(16).allowsHitTesting(false)
                            }
                        }
                    if let error { Text(error).font(.footnote).foregroundStyle(.red) }
                    Text("Creates a Linear ticket for the coding agents.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(20)
            .navigationTitle("Feedback")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(sentID == nil ? "Cancel" : "Done") { dismiss() }
                }
                if sentID == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        if sending { ProgressView() } else {
                            Button("Send") { Task { await send() } }
                                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
            }
            .onAppear { focused = true }
        }
    }

    private func send() async {
        sending = true; error = nil
        do {
            sentID = try await LinearFeedback.send(text.trimmingCharacters(in: .whitespacesAndNewlines), context: context)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            self.error = error.localizedDescription
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
        sending = false
    }
}
