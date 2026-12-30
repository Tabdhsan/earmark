import SwiftUI
import UIKit

/// Sends feedback to the Earmark web server's POST /earmark/feedback, the same route the web
/// app uses. The server checks the ABS sign-in and files a Linear ticket (project Earmark,
/// agent-ready, Todo) that the dispatcher hands to a coding agent. No Linear key in the app.
enum EarmarkFeedback {
    /// The Earmark web server (Docker on jack-sparrow), not ABS itself.
    static let server = "http://100.96.209.127:13390"

    struct Failure: LocalizedError { let errorDescription: String? }

    /// Returns the new issue's identifier, e.g. "PLA-42".
    static func send(_ message: String, screen: String, token: String?) async throws -> String {
        guard let token, !token.isEmpty else { throw Failure(errorDescription: "Sign in again to send feedback.") }
        let info = Bundle.main.infoDictionary
        let version = "\(info?["CFBundleShortVersionString"] ?? "?") (build \(info?["CFBundleVersion"] ?? "?"))"
        var sys = utsname(); uname(&sys)
        let model = withUnsafeBytes(of: &sys.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let size = await MainActor.run { UIScreen.main.bounds.size }
        let body: [String: Any] = [
            "message": message,
            "context": ["version": "iOS app \(version)", "screen": screen, "viewport": "\(Int(size.width))x\(Int(size.height)) pt"],
        ]
        var req = URLRequest(url: URL(string: server + "/earmark/feedback")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // The server puts the user agent in the ticket footer: say it's the native app and which device.
        req.setValue("Earmark iOS \(version); \(model); iOS \(UIDevice.current.systemVersion)", forHTTPHeaderField: "User-Agent")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: req) }
        catch { throw Failure(errorDescription: "Couldn't reach the Earmark server. Is Tailscale on?") }
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        if let id = json?["identifier"] as? String { return id }
        if let msg = json?["error"] as? String { throw Failure(errorDescription: msg) }
        throw Failure(errorDescription: "The server didn't file the ticket (HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)).")
    }
}

struct FeedbackSheet: View {
    let screen: String
    @EnvironmentObject var session: Session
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
                    Text("A coding agent picks it up in a few minutes and opens a PR for you to review.")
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
            sentID = try await EarmarkFeedback.send(text.trimmingCharacters(in: .whitespacesAndNewlines), screen: screen, token: session.api.token)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            self.error = error.localizedDescription
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
        sending = false
    }
}
