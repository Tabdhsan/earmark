import SwiftUI

struct LoginView: View {
    @EnvironmentObject var session: Session
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 6) {
                        Image(systemName: "headphones").font(.system(size: 44)).foregroundStyle(Theme.accent)
                        Text("Earmark").font(.largeTitle.bold())
                        Text("Sign in to your Audiobookshelf server").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .listRowBackground(Color.clear)
                Section("Server") {
                    TextField("http://server:13378", text: $server)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                Section("Account") {
                    TextField("Username", text: $username)
                        .textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Password", text: $password).textContentType(.password)
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red).font(.footnote) }
                }
                Section {
                    Button {
                        Task { await submit() }
                    } label: {
                        HStack { Spacer(); if busy { ProgressView() } else { Text("Sign in").bold() }; Spacer() }
                    }
                    .disabled(busy || username.isEmpty)
                }
            }
            .onAppear { if server.isEmpty { server = session.serverString } }
        }
    }

    private func submit() async {
        busy = true
        error = nil
        defer { busy = false }
        do { try await session.signIn(server: server, username: username, password: password) }
        catch { self.error = error.localizedDescription }
    }
}
