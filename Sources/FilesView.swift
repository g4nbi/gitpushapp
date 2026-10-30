import SwiftUI

struct FilesView: View {
    let repo: GHRepo
    let branch: String
    let path: String

    @EnvironmentObject private var auth: AuthStore
    @State private var items: [GHContent] = []
    @State private var loading = false
    @State private var loaded = false
    @State private var showUpload = false
    @State private var showNewFile = false
    @State private var errorText: String?

    var body: some View {
        List {
            if loaded && items.isEmpty {
                Text("Empty").foregroundStyle(.secondary)
            }
            ForEach(items) { item in
                if item.isDir {
                    NavigationLink {
                        FilesView(repo: repo, branch: branch, path: item.path)
                            .navigationTitle(item.name)
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        Label(item.name, systemImage: "folder.fill")
                    }
                } else {
                    NavigationLink {
                        FileView(repo: repo, branch: branch, item: item)
                    } label: {
                        HStack {
                            Label(item.name, systemImage: "doc.text")
                            Spacer()
                            Text(ByteCountFormatter.string(fromByteCount: Int64(item.size), countStyle: .file))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if loading && !loaded { ProgressView() }
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button { showUpload = true } label: {
                        Label("Upload files or folder", systemImage: "square.and.arrow.up")
                    }
                    Button { showNewFile = true } label: {
                        Label("New file", systemImage: "doc.badge.plus")
                    }
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showUpload) {
            UploadView(repo: repo, branch: branch, targetDir: path) { await load() }
        }
        .sheet(isPresented: $showNewFile) {
            NewFileView(repo: repo, branch: branch, dir: path) { await load() }
        }
        .refreshable { await load() }
        .task(id: branch) { await load() }
        .onAppear {
            if loaded { Task { @MainActor in await load() } }
        }
        .errorAlert($errorText)
    }

    @MainActor
    private func load() async {
        guard let api = auth.api else { return }
        loading = true
        defer { loading = false }
        do {
            items = try await api.listContents(repo: repo, path: path, ref: branch)
            loaded = true
        } catch {
            if !isCancellation(error) { errorText = error.localizedDescription }
        }
    }
}
