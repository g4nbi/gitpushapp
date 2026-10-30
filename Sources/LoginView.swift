import SwiftUI

struct LoginView: View {
    @EnvironmentObject private var auth: AuthStore
    @Environment(\.openURL) private var openURL
    @AppStorage("clientID") private var clientID = Config.defaultClientID

    @State private var code: DeviceFlow.Code?
    @State private var pollTask: Task<Void, Never>?
    @State private var token = ""
    @State private var busy = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let code = code {
                        Text(code.userCode)
                            .font(.system(size: 32, weight: .semibold, design: .monospaced))
                            .textSelection(.enabled)
                        Button("Copy code and open GitHub") {
                            UIPasteboard.general.string = code.userCode
                            if let u = URL(string: code.verificationUri) { openURL(u) }
                        }
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Waiting for authorization").foregroundStyle(.secondary)
                        }
                        Button("Cancel", role: .destructive) { cancel() }
                    } else {
                        Button("Continue with GitHub") { startDeviceLogin() }
                            .disabled(clientID.trimmed.isEmpty || busy)
                    }
                } header: {
                    Text("Sign in")
                } footer: {
                    Text("You authorize in the browser. Your password is never entered in this app.")
                }

                Section("Personal access token") {
                    SecureField("ghp_… or github_pat_…", text: $token)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Sign in with token") { signInWithToken() }
                        .disabled(token.trimmed.isEmpty || busy)
                }

                Section {
                    TextField("Client ID", text: $clientID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("OAuth App")
                } footer: {
                    Text("Create an OAuth App at github.com/settings/developers, enable Device Flow, then paste its Client ID here.")
                }
            }
            .navigationTitle("GitPush")
            .errorAlert($errorText)
        }
    }

    private func startDeviceLogin() {
        let id = clientID.trimmed
        busy = true
        pollTask = Task { @MainActor in
            do {
                let c = try await DeviceFlow.start(clientID: id)
                code = c
                busy = false
                let t = try await DeviceFlow.waitForToken(clientID: id, code: c)
                try await auth.signIn(token: t)
                code = nil
            } catch {
                if !isCancellation(error) { errorText = error.localizedDescription }
                code = nil
                busy = false
            }
        }
    }

    private func cancel() {
        pollTask?.cancel()
        pollTask = nil
        code = nil
        busy = false
    }

    private func signInWithToken() {
        let t = token.trimmed
        busy = true
        Task { @MainActor in
            do {
                try await auth.signIn(token: t)
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }
}
