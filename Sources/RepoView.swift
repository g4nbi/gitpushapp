import SwiftUI

struct RepoView: View {
    enum RepoTab: String, CaseIterable, Identifiable {
        case files = "Files"
        case commits = "Commits"
        case branches = "Branches"
        var id: String { rawValue }
    }

    let repo: GHRepo
    let onDeleted: (GHRepo) -> Void

    @EnvironmentObject private var auth: AuthStore
    @Environment(\.dismiss) private var dismiss
    @State private var tab: RepoTab = .files
    @State private var branch: String
    @State private var branches: [GHBranch] = []
    @State private var showDelete = false
    @State private var errorText: String?

    init(repo: GHRepo, onDeleted: @escaping (GHRepo) -> Void) {
        self.repo = repo
        self.onDeleted = onDeleted
        _branch = State(initialValue: repo.defaultBranch)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Menu {
                    Picker("Branch", selection: $branch) {
                        ForEach(branches) { b in
                            Text(b.name).tag(b.name)
                        }
                    }
                } label: {
                    Label(branch, systemImage: "arrow.triangle.branch")
                        .font(.subheadline)
                }
                Spacer()
            }
            .padding(.horizontal)
            .padding(.top, 8)

            Picker("Section", selection: $tab) {
                ForEach(RepoTab.allCases) { t in
                    Text(t.rawValue).tag(t)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)

            switch tab {
            case .files:
                FilesView(repo: repo, branch: branch, path: "")
            case .commits:
                CommitsView(repo: repo, branch: branch)
            case .branches:
                BranchesView(
                    repo: repo,
                    branch: $branch,
                    branches: branches,
                    onChanged: { await loadBranches() },
                    onSelect: { tab = .files }
                )
            }
        }
        .navigationTitle(repo.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button(role: .destructive) { showDelete = true } label: {
                        Label("Delete repository", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog("Delete \(repo.fullName)?", isPresented: $showDelete, titleVisibility: .visible) {
            Button("Delete repository", role: .destructive) { deleteRepo() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
        .task { await loadBranches() }
        .errorAlert($errorText)
    }

    @MainActor
    private func loadBranches() async {
        guard let api = auth.api else { return }
        do {
            let list = try await api.listBranches(repo)
            branches = list
            if !list.isEmpty && !list.contains(where: { $0.name == branch }) {
                branch = list[0].name
            }
        } catch {
            if !isCancellation(error) { errorText = error.localizedDescription }
        }
    }

    private func deleteRepo() {
        guard let api = auth.api else { return }
        Task { @MainActor in
            do {
                try await api.deleteRepo(repo)
                onDeleted(repo)
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}
