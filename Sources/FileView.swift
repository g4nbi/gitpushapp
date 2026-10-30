import SwiftUI

struct FileView: View {
    let repo: GHRepo
    let branch: String

    @EnvironmentObject private var auth: AuthStore
    @Environment(\.dismiss) private var dismiss

    @State private var item: GHContent
    @State private var text = ""
    @State private var original = ""
    @State private var isText = false
    @State private var image: UIImage?
    @State private var editing = false
    @State private var loading = true
    @State private var busy = false
    @State private var commitMessage = ""
    @State private var showCommit = false
    @State private var showDelete = false
    @State private var errorText: String?

    init(repo: GHRepo, branch: String, item: GHContent) {
        self.repo = repo
        self.branch = branch
        _item = State(initialValue: item)
    }

    var body: some View {
        content
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if editing {
                        Button("Cancel") {
                            text = original
                            editing = false
                        }
                        Button("Commit") {
                            commitMessage = "Update \(item.name)"
                            showCommit = true
                        }
                        .disabled(busy)
                    } else if !loading {
                        Menu {
                            if isText {
                                Button { editing = true } label: {
                                    Label("Edit", systemImage: "pencil")
                                }
                            }
                            Button(role: .destructive) { showDelete = true } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
            }
            .confirmationDialog("Delete \(item.name)?", isPresented: $showDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { delete() }
                Button("Cancel", role: .cancel) {}
            }
            .task { await load() }
            .errorAlert($errorText)
    }

    @ViewBuilder
    private var content: some View {
        Group {
            if loading {
                ProgressView()
            } else if let image = image {
                ScrollView {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .padding()
                }
            } else if isText {
                if editing {
                    TextEditor(text: $text)
                        .font(.system(.footnote, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 8)
                } else {
                    ScrollView([.vertical, .horizontal]) {
                        Text(text)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled)
                            .padding()
                    }
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "doc").font(.largeTitle).foregroundStyle(.secondary)
                    Text("No preview available").foregroundStyle(.secondary)
                    Text(ByteCountFormatter.string(fromByteCount: Int64(item.size), countStyle: .file))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .alert("Commit changes", isPresented: $showCommit) {
            TextField("Message", text: $commitMessage)
            Button("Commit") { save() }
            Button("Cancel", role: .cancel) {}
        }
    }

    @MainActor
    private func load() async {
        guard let api = auth.api else { return }
        defer { loading = false }
        if item.size > 1_000_000 { return }
        do {
            let d = try await api.rawFile(repo: repo, path: item.path, ref: branch)
            if let img = UIImage(data: d) {
                image = img
            } else if let s = String(data: d, encoding: .utf8) {
                text = s
                original = s
                isText = true
            }
        } catch {
            if !isCancellation(error) { errorText = error.localizedDescription }
        }
    }

    private func save() {
        guard let api = auth.api else { return }
        let trimmed = commitMessage.trimmed
        let msg = trimmed.isEmpty ? "Update \(item.name)" : trimmed
        let content = text
        busy = true
        Task { @MainActor in
            do {
                let newSha = try await api.putFile(
                    repo: repo, path: item.path, message: msg,
                    content: Data(content.utf8), sha: item.sha, branch: branch
                )
                item = GHContent(
                    name: item.name, path: item.path,
                    sha: newSha ?? item.sha,
                    size: content.utf8.count, type: item.type
                )
                original = content
                editing = false
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }

    private func delete() {
        guard let api = auth.api else { return }
        Task { @MainActor in
            do {
                try await api.deleteFile(
                    repo: repo, path: item.path, sha: item.sha,
                    message: "Delete \(item.name)", branch: branch
                )
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}
