import SwiftUI
import UniformTypeIdentifiers

struct Picked: Identifiable {
    let id = UUID()
    let url: URL
    let isFolder: Bool
    var name: String { url.lastPathComponent }
}

private let maxFileSize = 25 * 1024 * 1024

// File dari Files app disalin dulu ke folder temp supaya akses
// security-scoped tidak perlu dijaga selama proses push.
func copyPickedItem(_ source: URL, into root: URL) throws -> Picked {
    let fm = FileManager.default
    let slot = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: slot, withIntermediateDirectories: true)
    let dest = slot.appendingPathComponent(source.lastPathComponent)
    try fm.copyItem(at: source, to: dest)
    var isDir: ObjCBool = false
    _ = fm.fileExists(atPath: dest.path, isDirectory: &isDir)
    return Picked(url: dest, isFolder: isDir.boolValue)
}

func collectItems(picked: [Picked], targetDir: String, includeFolderName: Bool) -> (items: [UploadItem], skipped: [String]) {
    let fm = FileManager.default
    var items: [UploadItem] = []
    var skipped: [String] = []

    for p in picked {
        if !p.isFolder {
            let size = (try? p.url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            if size > maxFileSize {
                skipped.append(p.name)
                continue
            }
            items.append(UploadItem(repoPath: joinPath([targetDir, p.name]), fileURL: p.url))
        } else {
            let root = p.url.resolvingSymlinksInPath()
            let rootCount = root.pathComponents.count
            guard let en = fm.enumerator(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
                options: []
            ) else { continue }

            for case let u as URL in en {
                let name = u.lastPathComponent
                if name == ".git" {
                    en.skipDescendants()
                    continue
                }
                if name == ".DS_Store" { continue }
                let rv = try? u.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                if rv?.isDirectory == true { continue }

                let rel = Array(u.pathComponents.dropFirst(rootCount)).joined(separator: "/")
                if (rv?.fileSize ?? 0) > maxFileSize {
                    skipped.append(rel)
                    continue
                }
                let repoPath = joinPath([targetDir, includeFolderName ? p.name : "", rel])
                items.append(UploadItem(repoPath: repoPath, fileURL: u))
            }
        }
    }
    return (items, skipped)
}

struct UploadView: View {
    let repo: GHRepo
    let branch: String
    let onDone: () async -> Void

    @EnvironmentObject private var auth: AuthStore
    @Environment(\.dismiss) private var dismiss

    @State private var targetDir: String
    @State private var message = "Upload from GitPush"
    @State private var picked: [Picked] = []
    @State private var includeFolderName = true
    @State private var showImporter = false
    @State private var importFolder = false
    @State private var busy = false
    @State private var progressValue = 0.0
    @State private var alertInfo: AlertInfo?
    @State private var tempRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("GitPushUploads")
        .appendingPathComponent(UUID().uuidString)

    init(repo: GHRepo, branch: String, targetDir: String, onDone: @escaping () async -> Void) {
        self.repo = repo
        self.branch = branch
        self.onDone = onDone
        _targetDir = State(initialValue: targetDir)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Destination") {
                    LabeledContent("Repository", value: repo.fullName)
                    LabeledContent("Branch", value: branch)
                    TextField("Folder in repo (empty = root)", text: $targetDir)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section("Source") {
                    Button {
                        importFolder = false
                        showImporter = true
                    } label: {
                        Label("Add files", systemImage: "doc.badge.plus")
                    }
                    Button {
                        importFolder = true
                        showImporter = true
                    } label: {
                        Label("Add folder", systemImage: "folder.badge.plus")
                    }
                    ForEach(picked) { p in
                        Label(p.name, systemImage: p.isFolder ? "folder" : "doc")
                    }
                    .onDelete { picked.remove(atOffsets: $0) }
                    Toggle("Keep folder name", isOn: $includeFolderName)
                }

                Section("Commit message") {
                    TextField("Message", text: $message)
                }

                Section {
                    Button { push() } label: {
                        HStack {
                            Text("Commit and push")
                            Spacer()
                            if busy { ProgressView(value: progressValue).frame(width: 80) }
                        }
                    }
                    .disabled(picked.isEmpty || busy || message.trimmed.isEmpty)
                } footer: {
                    Text("Files larger than 25 MB are skipped.")
                }
            }
            .navigationTitle("Upload")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        try? FileManager.default.removeItem(at: tempRoot)
                        dismiss()
                    }
                    .disabled(busy)
                }
            }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: importFolder ? [UTType.folder] : [UTType.item],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    ingest(urls)
                case .failure(let error):
                    alertInfo = AlertInfo(title: "Error", message: error.localizedDescription)
                }
            }
            .alert(
                alertInfo?.title ?? "",
                isPresented: Binding(
                    get: { alertInfo != nil },
                    set: { if !$0 { alertInfo = nil } }
                ),
                presenting: alertInfo
            ) { info in
                Button("OK") {
                    if info.closesSheet { dismiss() }
                }
            } message: { info in
                Text(info.message)
            }
        }
        .interactiveDismissDisabled(busy)
    }

    private func ingest(_ urls: [URL]) {
        let root = tempRoot
        busy = true
        Task { @MainActor in
            for u in urls {
                let accessed = u.startAccessingSecurityScopedResource()
                do {
                    let p = try await Task.detached { try copyPickedItem(u, into: root) }.value
                    picked.append(p)
                } catch {
                    alertInfo = AlertInfo(title: "Error", message: error.localizedDescription)
                }
                if accessed { u.stopAccessingSecurityScopedResource() }
            }
            busy = false
        }
    }

    private func push() {
        guard let api = auth.api else { return }
        let result = collectItems(picked: picked, targetDir: targetDir, includeFolderName: includeFolderName)
        if result.items.isEmpty {
            alertInfo = AlertInfo(title: "Nothing to upload", message: "No eligible files were found.")
            return
        }
        let msg = message.trimmed
        let skipped = result.skipped
        busy = true
        progressValue = 0
        Task { @MainActor in
            do {
                try await api.pushFiles(repo: repo, branch: branch, message: msg, items: result.items) { value in
                    progressValue = value
                }
                try? FileManager.default.removeItem(at: tempRoot)
                await onDone()
                busy = false
                if skipped.isEmpty {
                    dismiss()
                } else {
                    alertInfo = AlertInfo(
                        title: "Pushed",
                        message: "\(skipped.count) file(s) over 25 MB were skipped.",
                        closesSheet: true
                    )
                }
            } catch {
                busy = false
                alertInfo = AlertInfo(title: "Push failed", message: error.localizedDescription)
            }
        }
    }
}
