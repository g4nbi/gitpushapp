import SwiftUI

struct BranchesView: View {
    let repo: GHRepo
    @Binding var branch: String
    let branches: [GHBranch]
    let onChanged: () async -> Void
    let onSelect: () -> Void

    @EnvironmentObject private var auth: AuthStore
    @State private var newName = ""
    @State private var showNew = false
    @State private var errorText: String?

    var body: some View {
        List {
            ForEach(branches) { b in
                Button {
                    branch = b.name
                    onSelect()
                } label: {
                    HStack {
                        Text(b.name)
                        Spacer()
                        if b.name == branch {
                            Image(systemName: "checkmark")
                        }
                    }
                }
                .foregroundStyle(.primary)
                .swipeActions {
                    if b.name != repo.defaultBranch {
                        Button(role: .destructive) { delete(b) } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    newName = ""
                    showNew = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .alert("New branch from \(branch)", isPresented: $showNew) {
            TextField("Branch name", text: $newName)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Create") { create() }
            Button("Cancel", role: .cancel) {}
        }
        .errorAlert($errorText)
    }

    private func create() {
        let name = newName.trimmed
        guard !name.isEmpty, let api = auth.api else { return }
        let from = branch
        Task { @MainActor in
            do {
                let sha = try await api.refSha(repo: repo, branch: from)
                try await api.createBranch(repo: repo, name: name, fromSha: sha)
                await onChanged()
                branch = name
            } catch {
                errorText = error.localizedDescription
            }
        }
    }

    private func delete(_ b: GHBranch) {
        guard let api = auth.api else { return }
        Task { @MainActor in
            do {
                try await api.deleteBranch(repo: repo, name: b.name)
                if branch == b.name { branch = repo.defaultBranch }
                await onChanged()
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}
