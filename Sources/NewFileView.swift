import SwiftUI

struct NewFileView: View {
    let repo: GHRepo
    let branch: String
    let dir: String
    let onDone: () async -> Void

    @EnvironmentObject private var auth: AuthStore
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var content = ""
    @State private var message = ""
    @State private var busy = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("File name (e.g. notes.md)", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text(dir.isEmpty ? "Created in the repository root." : "Created in \(dir)/")
                }
                Section("Content") {
                    TextEditor(text: $content)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 180)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section("Commit message") {
                    TextField("Message", text: $message)
                }
            }
            .navigationTitle("New File")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Commit") { create() }
                        .disabled(name.trimmed.isEmpty || busy)
                }
            }
            .errorAlert($errorText)
        }
    }

    private func create() {
        guard let api = auth.api else { return }
        let path = joinPath([dir, name])
        let trimmed = message.trimmed
        let msg = trimmed.isEmpty ? "Add \(name.trimmed)" : trimmed
        let data = Data(content.utf8)
        busy = true
        Task { @MainActor in
            do {
                try await api.putFile(repo: repo, path: path, message: msg, content: data, sha: nil, branch: branch)
                await onDone()
                dismiss()
            } catch {
                errorText = error.localizedDescription
                busy = false
            }
        }
    }
}
